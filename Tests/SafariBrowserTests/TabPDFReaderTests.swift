import ArgumentParser
import Foundation
import XCTest
@testable import SafariBrowser

/// `save-pdf` (#338). The page script really runs, in `FakePage`; `document`, `navigator`, `location`, `fetch`
/// and `FileReader` are shims that record what the script asked for. What these shims cannot show (that
/// `only-if-cached` stays off the network on a real Safari) is the job of `Tests/e2e-save-pdf.sh`.
enum TabPDFFixture {
    static let signedURL = "https://cdn.example.org/1-s2.0/main.pdf?X-Amz-Signature=SECRET#page=2"

    /// A real PDF CoreGraphics can read, padded with an unused stream to reach `padding` bytes.
    static func pdf(padding: Int = 0) -> Data {
        let objects: [Data] = [
            Data("<< /Type /Catalog /Pages 2 0 R >>".utf8),
            Data("<< /Type /Pages /Kids [3 0 R] /Count 1 >>".utf8),
            Data("<< /Type /Page /Parent 2 0 R /MediaBox [0 0 200 200] >>".utf8),
            Data("<< /Length \(padding) >>\nstream\n".utf8) + Data(repeating: 0x41, count: padding) + Data("\nendstream".utf8),
        ]
        var out = Data("%PDF-1.4\n".utf8)
        var offsets: [Int] = []
        for (i, object) in objects.enumerated() {
            offsets.append(out.count)
            out += Data("\(i + 1) 0 obj\n".utf8) + object + Data("\nendobj\n".utf8)
        }
        let xref = out.count
        var table = "xref\n0 \(objects.count + 1)\n0000000000 65535 f \n"
        for offset in offsets { table += String(format: "%010d 00000 n \n", offset) }
        table += "trailer\n<< /Size \(objects.count + 1) /Root 1 0 R >>\nstartxref\n\(xref)\n%%EOF\n"
        return out + Data(table.utf8)
    }

    /// One `PerformanceResourceTiming` entry as the shim's `performance.getEntriesByType('resource')` returns it.
    /// The shim's `performance.now()` answers `now` (100 by default), so the default `startTime` is after the read's start.
    struct Entry {
        var name: String = "https://cdn.example.org/1-s2.0/main.pdf?X-Amz-Signature=SECRET"
        var initiatorType = "fetch"
        var startTime: Double = 150
        var workerStart: Double = 0

        var js: String { "{ name: '\(name)', initiatorType: '\(initiatorType)', startTime: \(startTime), workerStart: \(workerStart) }" }
    }

    /// A page displaying `bytes`, with shims around what the script may touch. `__timing` counts the calls to
    /// `performance`; `timingThrows` makes both of its functions throw.
    static func page(
        bytes: Data = pdf(), contentType: String = "application/pdf", status: Int = 200,
        reject: Bool = false, serviceWorker: Bool = false, reportedSize: Int? = nil, neverSettles: Bool = false,
        url: String = signedURL, entries: [Entry] = [], now: Double = 100, timingThrows: Bool = false
    ) -> FakePage {
        let page = FakePage()
        install(on: page, bytes: bytes, contentType: contentType, status: status, reject: reject,
                serviceWorker: serviceWorker, reportedSize: reportedSize, neverSettles: neverSettles, url: url,
                entries: entries, now: now, timingThrows: timingThrows)
        return page
    }

    static func install(
        on page: FakePage, bytes: Data = pdf(), contentType: String = "application/pdf", status: Int = 200,
        reject: Bool = false, serviceWorker: Bool = false, reportedSize: Int? = nil, neverSettles: Bool = false,
        url: String = signedURL, entries: [Entry] = [], now: Double = 100, timingThrows: Bool = false
    ) {
        let parts = URLComponents(string: url)
        let thrower = timingThrows ? "throw new Error('timing');" : ""
        _ = page.evaluate("""
            var __fetches = [], __readers = 0, __timing = 0;
            var document = { contentType: '\(contentType)' };
            var location = { href: '\(url)', protocol: '\(parts?.scheme ?? "https"):', host: '\(parts?.host ?? "")', pathname: '\(parts?.percentEncodedPath ?? "")' };
            var navigator = { serviceWorker: { controller: \(serviceWorker ? "{}" : "null") } };
            var performance = {
                now: function () { __timing++; \(thrower) return \(now); },
                getEntriesByType: function (t) { __timing++; \(thrower) return t === 'resource' ? [\(entries.map(\.js).joined(separator: ", "))] : []; }
            };
            function FileReader() { __readers++; }
            FileReader.prototype.readAsDataURL = function (b) {
                var self = this; self.result = 'data:application/pdf;base64,' + b.b64;
                Promise.resolve().then(function () { self.onload(); });
            };
            function fetch(u, o) {
                __fetches.push(JSON.stringify({ u: u, o: o }));
                \(neverSettles ? "return new Promise(function () {});" : "")
                \(reject ? "return Promise.reject(new TypeError('Load failed'));" : "")
                return Promise.resolve({ ok: \(status) >= 200 && \(status) < 300, status: \(status),
                    blob: function () { return Promise.resolve({ size: \(reportedSize ?? bytes.count), b64: '\(bytes.base64EncodedString())' }); } });
            }
            """)
    }

    static func fetches(_ page: FakePage) -> [String] {
        (page.evaluate("__fetches.join('\\n')") ?? "").split(separator: "\n").map(String.init)
    }
}

final class TabPDFReaderScriptTests: XCTestCase {
    private func run(_ page: FakePage, _ slot: ResultSlot = .make(), allow: Bool = false) throws -> String {
        XCTAssertEqual(page.evaluate(TabPDFReader.startScript(slot: slot, allowServiceWorker: allow)), "started")
        return page.evaluate(TabPDFReader.statusScript(slot: slot)) ?? ""
    }

    /// `ok:<bytes>:<len>` of the default fixture PDF, without the verdict.
    private var okPrefix: String {
        let bytes = TabPDFFixture.pdf()
        return "ok:\(bytes.count):\(bytes.base64EncodedString().count)"
    }

    func testThePageParksBase64InTheCallsOwnSlotAndFetchesOnceFromTheCacheOnly() throws {
        let bytes = TabPDFFixture.pdf()
        let page = TabPDFFixture.page(bytes: bytes)
        let slot = ResultSlot.make()
        let status = try run(page, slot)
        XCTAssertEqual(status, "ok:\(bytes.count):\(bytes.base64EncodedString().count):none")
        XCTAssertEqual(page.evaluate("window.\(slot.key).text"), bytes.base64EncodedString())
        let fetches = TabPDFFixture.fetches(page)
        XCTAssertEqual(fetches.count, 1)
        XCTAssertTrue(fetches[0].contains("\"cache\":\"only-if-cached\""), fetches[0])
        XCTAssertTrue(fetches[0].contains("\"mode\":\"same-origin\""), fetches[0])
        XCTAssertTrue(fetches[0].contains("\"u\":\"\(TabPDFFixture.signedURL)\""), fetches[0])
    }

    func testADocumentThatIsNotAPDFIsNotFetched() throws {
        let page = TabPDFFixture.page(contentType: "text/html")
        XCTAssertEqual(try run(page), "fail:not-pdf:text/html")
        XCTAssertEqual(TabPDFFixture.fetches(page), [])
    }

    func testBothPDFTypesWebKitDisplaysAreRead() throws {
        XCTAssertTrue(try run(TabPDFFixture.page(contentType: "text/pdf")).hasPrefix("ok:"))
    }

    /// What the page answers for each row of "verdicts and the flag"; the command-level test carries the marker.
    /// A controlled tab without the flag is refused before the fetch (#390, comment 7201248012).
    func testVerdictsAndTheFlagInThePage() throws {
        let ok = okPrefix
        let rows: [(label: String, controlled: Bool, workerStarts: [Double], allow: Bool, expected: String)] = [
            ("not controlled (entries present but not read)", false, [12], false, ok + ":none"),
            ("not controlled, flag", false, [12], true, ok + ":none"),
            ("controlled, no flag", true, [0], false, "fail:service-worker:"),
            ("controlled, 0, flag", true, [0], true, ok + ":not-seen"),
            ("controlled, 0 and 12, flag", true, [0, 12], true, ok + ":seen"),
            ("controlled, no entry, flag", true, [], true, ok + ":unconfirmed"),
        ]
        for row in rows {
            let page = TabPDFFixture.page(serviceWorker: row.controlled,
                                          entries: row.workerStarts.map { TabPDFFixture.Entry(workerStart: $0) })
            XCTAssertEqual(try run(page, allow: row.allow), row.expected, row.label)
            let refused = row.expected.hasPrefix("fail:")
            XCTAssertEqual(TabPDFFixture.fetches(page).count, refused ? 0 : 1, "\(row.label): fetches")
            if refused {
                XCTAssertEqual(page.evaluate("'' + __readers"), "0", "\(row.label): nothing is encoded")
            }
            if !row.controlled || refused {
                XCTAssertEqual(page.evaluate("'' + __timing"), "0", "\(row.label): performance is not called")
            }
        }
    }

    /// spec-example: save-pdf / which entries count for the read
    func testWhichEntriesCountForTheRead() throws {
        let tab = "https://x/doc.pdf#page=2"
        let rows: [(label: String, entry: TabPDFFixture.Entry, counts: Bool)] = [
            ("same name without the fragment", .init(name: "https://x/doc.pdf", workerStart: 1), true),
            ("a navigation entry", .init(name: "https://x/doc.pdf", initiatorType: "navigation", workerStart: 1), false),
            ("started before the read", .init(name: "https://x/doc.pdf", startTime: 50, workerStart: 1), false),
            ("another URL", .init(name: "https://x/doc.pdf?v=2", workerStart: 1), false),
        ]
        for row in rows {
            let page = TabPDFFixture.page(serviceWorker: true, url: tab, entries: [row.entry])
            XCTAssertEqual(try run(page, allow: true), okPrefix + (row.counts ? ":seen" : ":unconfirmed"), row.label)
        }
        // The address the read fetched is the one compared, not the one the tab shows after the body arrives.
        let moved = TabPDFFixture.page(serviceWorker: true, url: tab, entries: [.init(name: "https://x/doc.pdf", workerStart: 1)])
        _ = moved.evaluate("var __fetch = fetch; fetch = function (u, o) { location.href = 'https://x/other.pdf'; return __fetch(u, o); };")
        XCTAssertEqual(try run(moved, allow: true), okPrefix + ":seen", "the address changed while the read ran")
        XCTAssertTrue(TabPDFFixture.fetches(moved).first?.contains("\"u\":\"\(tab)\"") ?? false, TabPDFFixture.fetches(moved).joined())
    }

    /// The page side of "an uncontrolled tab never reads resource timing"; the Example itself runs through the
    /// command in `SavePDFCommandTests`.
    func testAnUncontrolledTabNeverReadsResourceTiming() throws {
        let page = TabPDFFixture.page(entries: [.init(workerStart: 12)], timingThrows: true)
        XCTAssertEqual(try run(page), okPrefix + ":none")
        XCTAssertEqual(page.evaluate("'' + __timing"), "0")
    }

    /// A page that broke `performance` cannot be confirmed: with the flag that is the verdict, not a read failure.
    /// Without the flag the tab is refused before `performance` is touched.
    func testAControlledTabWhoseTimingThrowsOrIsMissingIsUnconfirmed() throws {
        let throwing = TabPDFFixture.page(serviceWorker: true, entries: [.init()], timingThrows: true)
        XCTAssertEqual(try run(throwing, allow: true), okPrefix + ":unconfirmed")
        let missing = TabPDFFixture.page(serviceWorker: true, entries: [.init()])
        _ = missing.evaluate("performance = undefined;")
        XCTAssertEqual(try run(missing, allow: true), okPrefix + ":unconfirmed")
        let noLookup = TabPDFFixture.page(serviceWorker: true, entries: [.init()])
        _ = noLookup.evaluate("performance = { now: function () { return 100; } };")
        XCTAssertEqual(try run(noLookup, allow: true), okPrefix + ":unconfirmed")
        let refused = TabPDFFixture.page(serviceWorker: true, entries: [.init()], timingThrows: true)
        XCTAssertEqual(try run(refused), "fail:service-worker:")
        XCTAssertEqual(refused.evaluate("'' + __timing"), "0")
    }

    /// An entry for the read whose `workerStart` is missing or not a number tells nothing, so with the flag the
    /// verdict is `unconfirmed` (and the PDF is kept); without the flag the tab is refused before any entry is read.
    func testAnEntryWithoutANumericWorkerStartIsUnconfirmed() throws {
        let name = TabPDFFixture.Entry().name
        for workerStart in ["", ", workerStart: undefined", ", workerStart: NaN", ", workerStart: '0'"] {
            let page = TabPDFFixture.page(serviceWorker: true)
            _ = page.evaluate("performance.getEntriesByType = function () { return [{ name: '\(name)', initiatorType: 'fetch', startTime: 150\(workerStart) }]; };")
            XCTAssertEqual(try run(page, allow: true), okPrefix + ":unconfirmed", "workerStart: '\(workerStart)'")
        }
        let refused = TabPDFFixture.page(serviceWorker: true)
        _ = refused.evaluate("performance.getEntriesByType = function () { __timing += 1; return []; };")
        XCTAssertEqual(try run(refused), "fail:service-worker:", "without the flag")
        XCTAssertEqual(refused.evaluate("'' + __timing"), "0", "without the flag no entry is read")
    }

    /// A read the service worker handled is `seen` even when another entry for it tells nothing (#390 fix0). The
    /// page side; the Example "an entry above 0 outweighs one without a number" runs through the command in
    /// `SavePDFCommandTests`.
    func testAnEntryAbove0OutweighsOneWithoutANumber() throws {
        let name = TabPDFFixture.Entry().name
        for (workerStarts, expected) in [(["NaN", "12"], okPrefix + ":seen"), (["NaN", "0"], okPrefix + ":unconfirmed")] {
            let page = TabPDFFixture.page(serviceWorker: true)
            let entries = workerStarts.map { "{ name: '\(name)', initiatorType: 'fetch', startTime: 150, workerStart: \($0) }" }
            _ = page.evaluate("performance.getEntriesByType = function () { return [\(entries.joined(separator: ", "))]; };")
            XCTAssertEqual(try run(page, allow: true), expected, workerStarts.joined(separator: " and "))
        }
    }

    /// The flag is a literal in the script. It decides whether a controlled tab is read at all, and changes
    /// nothing about the fetch itself or about a tab no service worker controls.
    func testTheFlagDecidesOnlyWhetherAControlledTabIsRead() throws {
        var uncontrolled: [String] = []
        for allow in [false, true] {
            let page = TabPDFFixture.page(entries: [.init(workerStart: 12)])
            _ = try run(page, allow: allow)
            uncontrolled.append(contentsOf: TabPDFFixture.fetches(page))
        }
        XCTAssertEqual(uncontrolled.count, 2)
        XCTAssertEqual(uncontrolled.first, uncontrolled.last, "the same fetch with or without the flag")
        let refused = TabPDFFixture.page(serviceWorker: true, entries: [.init(workerStart: 12)])
        _ = try run(refused)
        XCTAssertEqual(TabPDFFixture.fetches(refused), [], "a controlled tab is not read without the flag")
        let read = TabPDFFixture.page(serviceWorker: true, entries: [.init(workerStart: 12)])
        _ = try run(read, allow: true)
        XCTAssertEqual(TabPDFFixture.fetches(read), [uncontrolled[0]], "with the flag, the same fetch")
        let slot = ResultSlot.make()
        XCTAssertNotEqual(TabPDFReader.startScript(slot: slot, allowServiceWorker: false),
                          TabPDFReader.startScript(slot: slot, allowServiceWorker: true))
    }

    func testANavigatorWithoutServiceWorkerIsNotAnError() throws {
        let page = TabPDFFixture.page()
        _ = page.evaluate("navigator = {};")
        XCTAssertTrue(try run(page).hasPrefix("ok:"))
    }

    func testARejectedFetchIsReportedAsNotHeldByNameOnly() throws {
        let page = TabPDFFixture.page()
        _ = page.evaluate("fetch = function () { return Promise.reject(new TypeError('Load failed for https://x/?SECRET')); };")
        XCTAssertEqual(try run(page), "fail:not-held:TypeError")
    }

    /// The signed query never crosses into a script (which the log of a daemon shows) and
    /// only the protocol, host and path come back.
    func testTheAddressStaysInThePage() throws {
        let slot = ResultSlot.make()
        let page = TabPDFFixture.page()
        let script = TabPDFReader.startScript(slot: slot)
        XCTAssertFalse(script.contains("SECRET"))
        XCTAssertFalse(script.contains("cdn.example.org"))
        _ = try run(page, slot)
        XCTAssertEqual(page.evaluate("window.\(slot.key).shown"), "https://cdn.example.org/1-s2.0/main.pdf")
    }

    func testAnErrorStatusIsReported() throws {
        XCTAssertEqual(try run(TabPDFFixture.page(status: 504)), "fail:status:504")
    }

    func testAStatusOtherThan200IsNotRead() throws {
        let page = TabPDFFixture.page(status: 206)
        XCTAssertEqual(try run(page), "fail:status:206")
        XCTAssertEqual(page.evaluate("'' + __readers"), "0")
    }

    func testAFailureAfterTheFetchAnsweredIsNotCalledNotHeld() throws {
        let body = TabPDFFixture.page()
        _ = body.evaluate("fetch = function () { return Promise.resolve({ status: 200, blob: function () { return Promise.reject(new RangeError('x')); } }); };")
        XCTAssertEqual(try run(body), "fail:read-failed:RangeError")

        let reader = TabPDFFixture.page()
        _ = reader.evaluate("FileReader.prototype.readAsDataURL = function () { var self = this; self.error = new Error('x'); self.error.name = 'NotReadableError'; Promise.resolve().then(function () { self.onerror(); }); };")
        XCTAssertEqual(try run(reader), "fail:read-failed:NotReadableError")
    }

    func testAContentTypeWithACommaStillGivesTheBase64() throws {
        let bytes = TabPDFFixture.pdf()
        let page = TabPDFFixture.page(bytes: bytes)
        _ = page.evaluate("FileReader.prototype.readAsDataURL = function (b) { var self = this; self.result = 'data:application/pdf; name=\"a, b.pdf\";base64,' + b.b64; Promise.resolve().then(function () { self.onload(); }); };")
        let slot = ResultSlot.make()
        XCTAssertTrue(try run(page, slot).hasPrefix("ok:"))
        XCTAssertEqual(page.evaluate("window.\(slot.key).text"), bytes.base64EncodedString())
    }

    func testADataURLWithNoCommaIsEmptyNotItsOwnPrefix() throws {
        let page = TabPDFFixture.page(bytes: Data())
        _ = page.evaluate("FileReader.prototype.readAsDataURL = function () { var self = this; self.result = 'data:'; Promise.resolve().then(function () { self.onload(); }); };")
        XCTAssertEqual(try run(page), "ok:0:0:none")
    }

    func testAResultOverTheLimitIsNotEncoded() throws {
        let page = TabPDFFixture.page(reportedSize: TabPDFReader.maxBytes + 1)
        XCTAssertEqual(try run(page), "fail:too-large:\(TabPDFReader.maxBytes + 1)")
        XCTAssertEqual(page.evaluate("'' + __readers"), "0")
    }

    func testAScriptThatFailsOutrightStillFinishes() throws {
        let page = TabPDFFixture.page()
        _ = page.evaluate("fetch = function () { throw new Error('boom'); };")
        XCTAssertEqual(try run(page), "fail:read-failed:Error")
    }

    func testTheScriptNamesNoOtherWayToTheNetwork() {
        let script = TabPDFReader.startScript(slot: .make())
        XCTAssertEqual(script.components(separatedBy: "fetch(").count - 1, 1)
        XCTAssertTrue(script.contains("cache: 'only-if-cached'"))
        for token in ["XMLHttpRequest", "sendBeacon", "WebSocket", "EventSource", "importScripts", "force-cache", "no-store",
                      "'reload'", "no-cache", "location.reload", "location.assign", "window.open", "createElement"] {
            XCTAssertFalse(script.contains(token), token)
        }
    }

    func testTheScriptDeclaresNoGlobal() throws {
        let page = TabPDFFixture.page()
        let before = page.windowKeys()
        let slot = ResultSlot.make()
        _ = try run(page, slot)
        XCTAssertEqual(page.windowKeys().subtracting(before), [slot.key])
    }
}

final class TabPDFReaderStatusTests: XCTestCase {
    func testTheFourAnswers() {
        XCTAssertEqual(TabPDFReader.parseStatus("gone"), .gone)
        XCTAssertEqual(TabPDFReader.parseStatus("wait"), .wait)
        XCTAssertEqual(TabPDFReader.parseStatus("ok:12:16:none"), .ok(bytes: 12, length: 16, serviceWorker: .none))
        XCTAssertEqual(TabPDFReader.parseStatus("fail:not-held:a:b"), .failed(.notHeld(detail: "a:b")))
        XCTAssertEqual(TabPDFReader.parseStatus("fail:not-pdf:text/html"), .failed(.notPDF(contentType: "text/html")))
        XCTAssertEqual(TabPDFReader.parseStatus("fail:status:504"), .failed(.badStatus(code: 504)))
        XCTAssertEqual(TabPDFReader.parseStatus("fail:too-large:9"), .failed(.tooLarge(bytes: 9)))
        XCTAssertEqual(TabPDFReader.parseStatus("fail:read-failed:Error"), .failed(.readFailed(detail: "Error")))
        XCTAssertEqual(TabPDFReader.parseStatus("fail:service-worker:"), .failed(.serviceWorker))
    }

    /// spec-example: save-pdf / the closed status format
    func testTheClosedStatusFormat() {
        let rows: [(String, TabPDFReader.Status?)] = [
            ("ok:3:4:none", .ok(bytes: 3, length: 4, serviceWorker: .none)),
            ("ok:3:4:not-seen", .ok(bytes: 3, length: 4, serviceWorker: .notSeen)),
            ("ok:3:4:unconfirmed", .ok(bytes: 3, length: 4, serviceWorker: .unconfirmed)),
            ("ok:3:4", nil),
            ("ok:3:4:maybe", nil),
            ("fail:service-worker:", .failed(.serviceWorker)),
            ("fail:service-worker:x", nil),
            ("fail:status:abc", nil),
            ("fail:sw-seen:", nil),
            ("fail:sw-unconfirmed:", nil),
            ("fail:not-held:AbortError", .failed(.notHeld(detail: "AbortError"))),
            ("fail:read-failed:", .failed(.readFailed(detail: ""))),
        ]
        for (raw, expected) in rows {
            let got = TabPDFReader.parseStatus(raw)
            if let expected {
                XCTAssertEqual(got, expected, raw)
            } else if case .damaged = got {
            } else {
                XCTFail("'\(raw)' was read as \(got), not as a damaged reply")
            }
        }
        XCTAssertEqual(TabPDFReader.parseStatus("ok:3:4:seen"), .ok(bytes: 3, length: 4, serviceWorker: .seen))
    }

    func testADetailStartingWithACombiningMarkKeepsItsCode() {
        XCTAssertEqual(TabPDFReader.parseStatus("fail:not-held:\u{0301}Load failed"), .failed(.notHeld(detail: "\u{0301}Load failed")))
    }

    func testAnythingElseIsADamagedReply() {
        for raw in ["", "missing value", "ok", "ok:1", "ok:1:2", "ok:a:b:none", "ok:1:2:3", "ok:-1:2:none", "ok:1:2:none:x",
                    "ok:1:2:None", "fail", "fail:", "fail:unknown:x",
                    "fail:status:abc", "fail:too-large:x", "waiting"] {
            guard case .damaged = TabPDFReader.parseStatus(raw) else { return XCTFail("'\(raw)' was accepted") }
        }
    }
}

final class TabPDFReaderFlowTests: XCTestCase, @unchecked Sendable {
    private let target = SafariBridge.TargetDocument.resolvedTab(windowID: 7, tabInWindow: 1, rematch: nil, profile: nil)

    private func read(_ page: FakePage, deadline: Double = 5, allow: Bool = false) async throws -> TabPDFReader.Read {
        let context = DaemonRequestContext(probe: { _ in .clear }, environment: [:])
        return try await DaemonRequestContext.$current.withValue(context) {
            try await WindowDialogObservation.$provider.withValue({ WindowDialogObservation.unavailable(reason: "test") }) {
                try await DaemonRequestContext.$appleScriptRunner.withValue({ try page.respond($0) }) {
                    try await TabPDFReader.read(target: self.target, deadlineSeconds: deadline, allowServiceWorker: allow)
                }
            }
        }
    }

    private func failure(_ page: FakePage, deadline: Double = 5, allow: Bool = false) async -> SavePDFFailure? {
        do { _ = try await read(page, deadline: deadline, allow: allow); return nil }
        catch SafariBrowserError.savePDF(let failure) { return failure }
        catch { XCTFail("\(error)"); return nil }
    }

    func testBytesAcrossSeveralChunksComeBackExactlyAndTheSlotIsRemoved() async throws {
        let bytes = TabPDFFixture.pdf(padding: 800_000)
        let page = TabPDFFixture.page(bytes: bytes)
        let result = try await read(page)
        XCTAssertEqual(result.bytes, bytes)
        XCTAssertEqual(result.url, "https://cdn.example.org/1-s2.0/main.pdf")
        XCTAssertFalse(page.javaScripts.contains { $0.contains("return s && s.shown") })
        XCTAssertFalse(page.sent.contains { $0.contains("SECRET") }, "the signed query must not be in any script")
        XCTAssertEqual(page.keys(withPrefix: ResultSlot.keyPrefix), [])
        XCTAssertGreaterThan(page.javaScripts.filter { $0.contains("substring(") }.count, 1)
    }

    /// A controlled tab without the flag is not read: no fetch, no chunk, and the slot is removed.
    func testAControlledTabWithoutTheFlagTransfersNothingAndTheFlagKeepsTheBytes() async throws {
        let bytes = TabPDFFixture.pdf(padding: 800_000)
        let page = TabPDFFixture.page(bytes: bytes, serviceWorker: true, entries: [.init(workerStart: 12)])
        let got = await failure(page)
        XCTAssertEqual(got, .serviceWorker)
        XCTAssertEqual(TabPDFFixture.fetches(page), [], "no fetch")
        XCTAssertFalse(page.javaScripts.contains { $0.contains("substring(") }, "no chunk was read")
        XCTAssertEqual(page.keys(withPrefix: ResultSlot.keyPrefix), [])
        let kept = TabPDFFixture.page(bytes: bytes, serviceWorker: true, entries: [.init(workerStart: 12)])
        let result = try await read(kept, allow: true)
        XCTAssertEqual(result.bytes, bytes)
        XCTAssertEqual(result.serviceWorker, .seen)
        let plain = try await read(TabPDFFixture.page(bytes: bytes))
        XCTAssertEqual(plain.serviceWorker, .none)
    }

    func testThePageBeingReplacedBeforeAChunkIsAFailure() async {
        let page = TabPDFFixture.page(bytes: TabPDFFixture.pdf(padding: 800_000))
        var chunks = 0
        page.beforeRun = { script in
            guard script.contains("substring(") else { return }
            chunks += 1
            if chunks == 2 { page.replaceDocument() }
        }
        let got = await failure(page)
        XCTAssertEqual(got, .pageReplaced)
    }

    func testThePageBeingReplacedBeforeTheStatusIsAFailure() async {
        let page = TabPDFFixture.page()
        page.beforeRun = { script in if script.contains("'wait'") { page.replaceDocument() } }
        let got = await failure(page)
        XCTAssertEqual(got, .pageReplaced)
    }

    func testAPageThatNeverFinishesTimesOutAndTheSlotIsRemoved() async {
        let page = TabPDFFixture.page(neverSettles: true)
        let got = await failure(page, deadline: 0.2)
        XCTAssertEqual(got, .timedOut(seconds: 0.2))
        XCTAssertEqual(page.keys(withPrefix: ResultSlot.keyPrefix), [])
    }

    /// WebKit refuses to run anything in a PDF that is still loading, and `do JavaScript` then answers nothing.
    func testATabThatRunsNoScriptsIsSaidToBeThatNotDamaged() async {
        let page = TabPDFFixture.page()
        page.forced = { $0.contains("only-if-cached") ? "" : nil }
        let got = await failure(page)
        XCTAssertEqual(got, .notScriptable)
    }

    func testTheDeadlineCountsFromTheStartAndALateAnswerIsNotTaken() async {
        let page = TabPDFFixture.page()
        let got = await failure(page, deadline: 0)
        XCTAssertEqual(got, .timedOut(seconds: 0))
    }

    func testNumbersThePageCouldNotHaveAreADamagedReplyAndNothingIsRead() async {
        let tooMany = "ok:\(TabPDFReader.maxBytes + 1):\((TabPDFReader.maxBytes + 3) / 3 * 4):none"
        for reply in [tooMany, "ok:3:400000000:none"] {
            let page = TabPDFFixture.page()
            page.forced = { $0.contains("'wait'") ? reply : nil }
            guard case .damagedReply? = await failure(page) else { return XCTFail("accepted \(reply)") }
            XCTAssertFalse(page.javaScripts.contains { $0.contains("substring(") }, reply)
        }
    }

    /// Without the flag the page answers success only for a tab no service worker controls, so a verdict
    /// other than `none` is a reply that call could not produce (#390 verify r1 row 6).
    /// spec-example: save-pdf / a verdict the call could not produce
    func testAVerdictTheCallCouldNotProduceIsADamagedReplyAndNothingIsRead() async throws {
        let bytes = TabPDFFixture.pdf()
        let reply = "ok:\(bytes.count):\(bytes.base64EncodedString().count):not-seen"
        let page = TabPDFFixture.page(bytes: bytes)
        page.forced = { $0.contains("'wait'") ? reply : nil }
        guard case .damagedReply? = await failure(page) else { return XCTFail("accepted \(reply) without the flag") }
        XCTAssertFalse(page.javaScripts.contains { $0.contains("substring(") }, "no chunk was read")
        let allowed = TabPDFFixture.page(bytes: bytes)
        allowed.forced = { $0.contains("'wait'") ? reply : nil }
        let result = try await read(allowed, allow: true)
        XCTAssertEqual(result.bytes, bytes)
        XCTAssertEqual(result.serviceWorker, .notSeen)
        // The page script refuses only a call made without the flag, so a call made with it cannot get the refusal.
        let refusing = TabPDFFixture.page(bytes: bytes, serviceWorker: true)
        refusing.forced = { $0.contains("'wait'") ? "fail:service-worker:" : nil }
        guard case .damagedReply? = await failure(refusing, allow: true) else { return XCTFail("accepted the refusal for a call made with the flag") }
    }

    func testAByteCountThatDoesNotMatchIsADamagedReply() async {
        let page = TabPDFFixture.page(reportedSize: 1)
        guard case .damagedReply? = await failure(page) else { return XCTFail("accepted") }
    }

    func testBase64ThatDoesNotDecodeIsADamagedReply() async {
        let page = TabPDFFixture.page()
        _ = page.evaluate("FileReader.prototype.readAsDataURL = function (b) { var self = this; self.result = 'data:x;base64,' + new Array(Math.ceil(b.size / 3) * 4 + 1).join('!'); Promise.resolve().then(function () { self.onload(); }); };")
        guard case .damagedReply? = await failure(page) else { return XCTFail("accepted") }
    }

    func testAReplyOutsideTheFormatIsADamagedReply() async {
        let page = TabPDFFixture.page()
        page.forced = { $0.contains("'wait'") ? "surprise" : nil }
        guard case .damagedReply? = await failure(page) else { return XCTFail("accepted") }
    }

    func testAFailureRemovesTheSlot() async {
        let page = TabPDFFixture.page(reject: true)
        let got = await failure(page)
        XCTAssertEqual(got, .notHeld(detail: "TypeError"))
        XCTAssertEqual(page.keys(withPrefix: ResultSlot.keyPrefix), [])
    }

    func testTwoCallsOnOnePageEachGetTheWholeDocument() async throws {
        let bytes = TabPDFFixture.pdf(padding: 600_000)
        let page = TabPDFFixture.page(bytes: bytes)
        async let first = read(page)
        async let second = read(page)
        let (a, b) = try await (first, second)
        XCTAssertEqual(a.bytes, bytes)
        XCTAssertEqual(b.bytes, bytes)
    }
}

final class SavePDFFailureTests: XCTestCase {
    func testEveryMessageSaysNothingWasRequestedWhereItMatters() {
        XCTAssertTrue(SavePDFFailure.notHeld(detail: "Load failed").message.contains("No request for the document was sent"))
        XCTAssertTrue(SavePDFFailure.notPDF(contentType: "text/html").message.contains("text/html"))
        XCTAssertTrue(SavePDFFailure.tooLarge(bytes: 9).message.contains("\(TabPDFReader.maxBytes)"))
        for failure: SavePDFFailure in [.readFailed(detail: "Error"), .bytesNotPDF(), .badStatus(code: 206)] {
            XCTAssertTrue(failure.message.contains("No request was sent"), failure.message)
        }
        XCTAssertTrue(SavePDFFailure.notScriptable.message.contains("no request was sent"))
    }

    /// Only a read made with the flag can reach a service worker (#390 comment 7201248012), so only such a read
    /// names one; a read made without it says plainly that no request was sent (#390 fix2). With the flag the
    /// sentence reports what the timing entries for the address show, never more (#390 fix3, fix4).
    func testFailuresAfterTheFetchNameTheServiceWorkerOnlyWhenItCanHold() {
        let kinds: [(SavePDFFailure.ServiceWorkerPart) -> SavePDFFailure] = [
            { .notHeld(detail: "TypeError", serviceWorker: $0) }, { .badStatus(code: 404, serviceWorker: $0) },
            { .readFailed(detail: "Error", serviceWorker: $0) }, { .bytesNotPDF(serviceWorker: $0) },
            { .tooLarge(bytes: 9, serviceWorker: $0) },
        ]
        let parts: [(SavePDFFailure.ServiceWorkerPart, [String])] = [
            (.unknown, ["may have gone to a service worker", "--allow-service-worker"]),
            (.verdict(.seen), ["service worker: seen", "timing entries for this address show", "handled a fetch of it"]),
            (.verdict(.notSeen), ["service worker: not-seen", "timing entries for this address show no fetch"]),
            (.verdict(.unconfirmed), ["service worker: unconfirmed", "No timing entry for this address", "shows whether"]),
        ]
        for kind in kinds {
            for (part, phrases) in parts {
                let message = kind(part).message
                for phrase in phrases { XCTAssertTrue(message.contains(phrase), "\(part): \(message)") }
                for claim in ["did not handle this read", "handled it (", "it did not handle"] {
                    XCTAssertFalse(message.contains(claim), "\(part) states the observation as a fact: \(message)")
                }
            }
            for part: SavePDFFailure.ServiceWorkerPart in [.none, .verdict(.none)] {
                XCTAssertFalse(kind(part).message.contains("service worker"), kind(part).message)
            }
        }
    }

    /// A read WebKit refused got no answer, so its sentence does not speak of one; the failures after an answer still
    /// say the answer can come from the network (#390 verify r5 row 7).
    func testARefusedReadSpeaksOfNoAnswer() {
        for part: SavePDFFailure.ServiceWorkerPart in [.unknown, .verdict(.seen), .verdict(.unconfirmed), .verdict(.notSeen)] {
            let refused = SavePDFFailure.notHeld(detail: "TypeError", serviceWorker: part).message
            XCTAssertFalse(refused.contains("answer"), "\(part): \(refused)")
        }
        for part: SavePDFFailure.ServiceWorkerPart in [.unknown, .verdict(.seen), .verdict(.unconfirmed)] {
            let answered: [SavePDFFailure] = [.badStatus(code: 404, serviceWorker: part), .readFailed(detail: "Error", serviceWorker: part),
                                              .tooLarge(bytes: 9, serviceWorker: part), .bytesNotPDF(serviceWorker: part)]
            for failure in answered { XCTAssertTrue(failure.message.contains("from the network"), "\(part): \(failure.message)") }
        }
    }

    /// A downstream skill sorts save-pdf errors by their opening (#390 verify r4 row 2), so the openings stay as they
    /// were before #390; only bytes the service worker may have answered are called what the read returned.
    func testTheOpeningsStayAsTheyWere() {
        let all: [SavePDFFailure.ServiceWorkerPart] = [.none, .verdict(.none), .verdict(.notSeen), .verdict(.seen), .verdict(.unconfirmed), .unknown]
        for part in all {
            XCTAssertTrue(SavePDFFailure.notHeld(detail: "TypeError", serviceWorker: part).message.hasPrefix("Could not read the PDF from the tab (TypeError)"))
            XCTAssertTrue(SavePDFFailure.badStatus(code: 404, serviceWorker: part).message.hasPrefix("The tab answered with HTTP 404, so nothing was saved."))
            XCTAssertTrue(SavePDFFailure.readFailed(detail: "Error", serviceWorker: part).message.hasPrefix("WebKit answered, but the tab could not prepare the document"))
            XCTAssertTrue(SavePDFFailure.tooLarge(bytes: 9, serviceWorker: part).message.hasPrefix("The PDF is 9 bytes, over the"))
        }
        for part: SavePDFFailure.ServiceWorkerPart in [.none, .verdict(.none), .verdict(.notSeen)] {
            XCTAssertTrue(SavePDFFailure.bytesNotPDF(serviceWorker: part).message.hasPrefix("What the tab holds does not start with %PDF-, so nothing was saved."), "\(part)")
        }
        for part: SavePDFFailure.ServiceWorkerPart in [.verdict(.seen), .verdict(.unconfirmed), .unknown] {
            XCTAssertTrue(SavePDFFailure.bytesNotPDF(serviceWorker: part).message.hasPrefix("What the read returned does not start with %PDF-, so nothing was saved."), "\(part)")
        }
        for part: SavePDFFailure.ServiceWorkerPart in [.none, .unknown, .verdict(.seen)] {
            XCTAssertEqual(SavePDFFailure.bytesNotPDF().withServiceWorker(part), .bytesNotPDF())
        }
    }

    /// The page's record for a failed read made with the flag is read strictly: anything but a known shape is unknown.
    func testTheControlRecordIsReadStrictly() {
        XCTAssertEqual(TabPDFReader.serviceWorkerPart(record: "no:none"), SavePDFFailure.ServiceWorkerPart.none)
        XCTAssertEqual(TabPDFReader.serviceWorkerPart(record: "yes:seen"), .verdict(.seen))
        XCTAssertEqual(TabPDFReader.serviceWorkerPart(record: " yes:not-seen\n"), .verdict(.notSeen))
        // The page writes `no` and `none` together, so any other `no:` record is not one it wrote (#390 verify r5 row 14).
        for record in ["", ":", "yes:none", "yes:maybe", "yes:", "maybe:seen", "no", "yes", "yes:seen:x", "no:", "no:seen", "no:unconfirmed", "no:x"] {
            XCTAssertEqual(TabPDFReader.serviceWorkerPart(record: record), .unknown, record)
        }
    }

    /// The refusal keeps the opening callers already match on, says nothing was read or requested, and names the flag.
    func testTheServiceWorkerMessageNamesTheFlag() {
        let message = SavePDFFailure.serviceWorker.message
        XCTAssertTrue(message.hasPrefix("A service worker controls this tab"), message)
        XCTAssertTrue(message.contains("--allow-service-worker"), message)
        XCTAssertTrue(message.contains("nothing was read"), message)
        XCTAssertTrue(message.contains("no request was sent"), message)
    }

    func testAHostileDetailStaysOnOneLine() {
        let message = SavePDFFailure.notHeld(detail: "a\u{1B}[31m\nb").message
        XCTAssertFalse(message.contains("\u{1B}"))
    }
}

final class SavePDFOutputTests: XCTestCase {
    /// spec-example: save-pdf / the verdict in the text and JSON output
    func testTheVerdictInTheTextAndJSONOutput() throws {
        let result = PDFCacheOutput.Result(path: "/tmp/out.pdf", size: 9, pages: 1)
        let rows: [(TabPDFReader.ServiceWorkerVerdict, String, String)] = [
            (.none, "from tab https://x/doc.pdf", "none"),
            (.notSeen, "from tab https://x/doc.pdf  service worker: not-seen", "not-seen"),
            (.seen, "from tab https://x/doc.pdf  service worker: seen", "seen"),
            (.unconfirmed, "from tab https://x/doc.pdf  service worker: unconfirmed", "unconfirmed"),
        ]
        for (verdict, ending, json) in rows {
            let line = PDFCacheFormat.tabSavedRow(result, url: "https://x/doc.pdf", serviceWorker: verdict)
            XCTAssertTrue(line.hasSuffix(ending), line)
            XCTAssertEqual(line.components(separatedBy: "service worker").count - 1, verdict == .none ? 0 : 1, line)
            let object = try JSONSerialization.jsonObject(
                with: PDFCacheFormat.tabSavedJSON(result, url: "https://x/doc.pdf", serviceWorker: verdict)) as? [String: Any]
            XCTAssertEqual(object?["service_worker"] as? String, json)
            XCTAssertEqual(object?["source"] as? String, "tab")
        }
    }
}

final class SavePDFPublishTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("save-pdf-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: folder) }

    private func names() throws -> [String] { try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted() }

    private func publish(
        _ bytes: Data, to name: String = "out.pdf", force: Bool = false, protectedFolder: URL? = nil
    ) throws -> PDFCacheOutput.Result {
        try TabPDFReader.publish(.init(bytes: bytes, url: TabPDFFixture.signedURL),
                                        to: folder.appendingPathComponent(name).path, force: force,
                                        protectedFolder: protectedFolder ?? folder.appendingPathComponent("no-such-folder"))
    }

    private func makeFolder(_ name: String, mode: Int16) throws -> URL {
        let made = folder.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: made, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: made.path)
        addTeardownBlock { try? FileManager.default.setAttributes([.posixPermissions: Int16(0o700)], ofItemAtPath: made.path) }
        return made
    }

    private func canonical(_ url: URL) -> URL {
        let resolved = realpath(url.path, nil)
        defer { free(resolved) }
        return URL(fileURLWithPath: String(cString: resolved!))
    }

    /// A process without Full Disk Access must not touch Safari's container, not even to be refused: the first
    /// version failed there after the whole transfer, and opening it can raise a dialog. A symlink to the
    /// destination's own folder shows the path is compared as given: opening or resolving it would refuse this.
    func testTheCacheFolderIsComparedByItsPathAndNeverFollowed() throws {
        let link = folder.appendingPathComponent("cache-link")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: folder)
        XCTAssertEqual(try publish(TabPDFFixture.pdf(), protectedFolder: link).pages, 1)
    }

    func testADestinationInsideTheCacheFolderIsRefused() throws {
        let sub = try makeFolder("cache/sub", mode: 0o700)
        let cache = canonical(folder.appendingPathComponent("cache"))
        XCTAssertThrowsError(try publish(TabPDFFixture.pdf(), to: "cache/sub/out.pdf", protectedFolder: cache)) { error in
            guard case SafariBrowserError.pdfCache(.destinationWriteFailed(_, let detail)) = error else { return XCTFail("\(error)") }
            XCTAssertEqual(detail, "it is inside Safari's own cache folder")
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: sub.appendingPathComponent("out.pdf").path))
    }

    func testAFolderWhoseNameStartsWithACombiningMarkIsStillInside() throws {
        _ = try makeFolder("cache/\u{0301}x", mode: 0o700)
        let cache = canonical(folder.appendingPathComponent("cache"))
        XCTAssertThrowsError(try publish(TabPDFFixture.pdf(), to: "cache/\u{0301}x/out.pdf", protectedFolder: cache)) { error in
            guard case SafariBrowserError.pdfCache(.destinationWriteFailed) = error else { return XCTFail("\(error)") }
        }
    }

    func testTheDefaultCacheFolderIsSafarisWithTheContainersFolderResolved() {
        let containers = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Containers")
        XCTAssertEqual(TabPDFReader.cacheFolderPath.path,
                       canonical(containers).path + "/com.apple.Safari/Data/Library/Caches/com.apple.Safari/WebKitCache")
    }

    /// The destination's folder can hand down an inheritable ACL; the mode bits alone would not keep other users out.
    func testTheStagedFileDropsAnInheritedACL() throws {
        func lines(_ path: String) throws -> String {
            let ls = Process()
            ls.executableURL = URL(fileURLWithPath: "/bin/ls")
            ls.arguments = ["-le", path]
            let out = Pipe()
            ls.standardOutput = out
            try ls.run()
            ls.waitUntilExit()
            return String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        }
        let inheriting = try makeFolder("inheriting", mode: 0o700)
        let acl = Process()
        acl.executableURL = URL(fileURLWithPath: "/bin/chmod")
        acl.arguments = ["+a", "everyone allow read,file_inherit,directory_inherit", inheriting.path]
        try acl.run()
        acl.waitUntilExit()
        XCTAssertEqual(acl.terminationStatus, 0)
        let control = inheriting.appendingPathComponent("control")
        try Data("x".utf8).write(to: control)
        XCTAssertTrue(try lines(control.path).contains("group:everyone"), "the fixture hands down no ACL")
        let staged = inheriting.appendingPathComponent("out.pdf")
        _ = try PDFCacheOutput.writeVerified(TabPDFFixture.pdf(), to: staged.path, force: false, protectedFolders: [])
        XCTAssertFalse(try lines(staged.path).contains("group:everyone"))
    }

    func testPDFCacheStillDoesNotPassAFolderItCannotOpen() throws {
        let closed = try makeFolder("closed", mode: 0o000)
        let source = folder.appendingPathComponent("source.pdf")
        try TabPDFFixture.pdf().write(to: source)
        XCTAssertThrowsError(try PDFCacheOutput.copyVerified(
            from: source, to: folder.appendingPathComponent("out.pdf").path, force: false, protectedFolders: [closed])) { error in
            guard case SafariBrowserError.pdfCache(.destinationWriteFailed(_, let detail)) = error else { return XCTFail("\(error)") }
            XCTAssertTrue(detail.contains("could not be checked"), detail)
        }
    }

    func testAReadablePDFIsPublishedOwnerOnlyAndNoTemporaryFileIsLeft() throws {
        let bytes = TabPDFFixture.pdf()
        let result = try publish(bytes)
        XCTAssertEqual(result.pages, 1)
        XCTAssertEqual(try Data(contentsOf: folder.appendingPathComponent("out.pdf")), bytes)
        let mode = try FileManager.default.attributesOfItem(atPath: folder.appendingPathComponent("out.pdf").path)[.posixPermissions] as? Int
        XCTAssertEqual(mode, 0o600)
        XCTAssertEqual(try names(), ["out.pdf"])
    }

    func testStageInUnicodeDestinationOnly() throws {
        let root = try makeFolder("檔案", mode: 0o700)
        let bytes = TabPDFFixture.pdf()
        let result = try TabPDFReader.publish(.init(bytes: bytes, url: TabPDFFixture.signedURL),
            to: root.appendingPathComponent("out.pdf").path, force: false,
            protectedFolder: folder.appendingPathComponent("no-such-folder"))
        XCTAssertEqual(result.pages, 1)
        XCTAssertEqual(try Data(contentsOf: root.appendingPathComponent("out.pdf")), bytes)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: root.path), ["out.pdf"])
    }

    func testMissingDestinationLeavesNothing() {
        let missing = folder.appendingPathComponent("no-such-root")
        XCTAssertThrowsError(try TabPDFReader.publish(
            .init(bytes: TabPDFFixture.pdf(), url: TabPDFFixture.signedURL),
            to: missing.appendingPathComponent("out.pdf").path, force: false,
            protectedFolder: folder.appendingPathComponent("no-such-folder"))) { error in
            guard case SafariBrowserError.pdfCache(.destinationDirectoryMissing) = error else { return XCTFail("\(error)") }
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: missing.path))
    }

    func testMemoryAndFileSourcesProduceIdenticalFiles() throws {
        let benchmark = ProcessInfo.processInfo.environment["SAVE_PDF_WEBKIT"] == "1"
        for size in benchmark ? [1,10,50] : [1] {
            let bytes = TabPDFFixture.pdf(padding: size * 1_048_576)
            let first = folder.appendingPathComponent("memory.pdf")
            let second = folder.appendingPathComponent("file.pdf")
            let source = folder.appendingPathComponent("in.pdf")
            let t = ProcessInfo.processInfo.systemUptime
            try bytes.write(to: source)
            let a = try PDFCacheOutput.copyVerified(from: source, to: second.path, force: true)
            let split = ProcessInfo.processInfo.systemUptime
            let b = try PDFCacheOutput.writeVerified(bytes, to: first.path, force:true, protectedFolders:[])
            let end = ProcessInfo.processInfo.systemUptime
            if benchmark { print("PDF-PUBLISH", size, split - t, end - split) }
            XCTAssertEqual(a.pages, b.pages)
            XCTAssertEqual(a.size, b.size)
            XCTAssertEqual(try Data(contentsOf:first), bytes)
            XCTAssertEqual(try Data(contentsOf:second), bytes)
        }
    }

    // spectra-scenario: save-pdf / the file before it has its name / an existing destination
    func testTheBytesWaitInAnOwnerOnlyFileBesideTheDestination() throws {
        let destination = folder.appendingPathComponent("out.pdf"), bytes = TabPDFFixture.pdf()
        try Data("old".utf8).write(to: destination)
        var seen = 0
        _ = try PDFCacheOutput.writeVerified(bytes, to: destination.path, force: true, protectedFolders: [], beforePublish: { name in
            seen += 1
            let waiting = self.folder.appendingPathComponent(name)
            XCTAssertEqual(try? Data(contentsOf: waiting), bytes)
            XCTAssertEqual((try? FileManager.default.attributesOfItem(atPath: waiting.path))?[.posixPermissions] as? Int, 0o600)
            XCTAssertEqual(try? Data(contentsOf: destination), Data("old".utf8))
            XCTAssertEqual(try? self.names(), [name, "out.pdf"])
        })
        XCTAssertEqual(seen, 1)
        XCTAssertEqual(try Data(contentsOf: destination), bytes)
        XCTAssertEqual(try names(), ["out.pdf"])
    }

    // spectra-scenario: save-pdf / an existing destination / --force and a PDF that cannot be read
    func testMemoryPublicationKeepsAnExistingFileOnFailure() throws {
        let destination = folder.appendingPathComponent("old.pdf")
        try Data("old".utf8).write(to: destination)
        XCTAssertThrowsError(try PDFCacheOutput.writeVerified(Data("%PDF-broken".utf8),
            to: destination.path, force:true, protectedFolders:[]))
        XCTAssertEqual(try Data(contentsOf: destination), Data("old".utf8))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath:folder.path), ["old.pdf"])
    }

    func testBytesThatAreNotAPDFLeaveNothing() throws {
        XCTAssertThrowsError(try publish(Data("<html>".utf8))) { error in
            guard case SafariBrowserError.savePDF(.bytesNotPDF) = error else { return XCTFail("\(error)") }
            XCTAssertFalse(error.localizedDescription.contains("tab-document"), error.localizedDescription)
        }
        XCTAssertEqual(try names(), [])
    }

    func testAnExistingDestinationIsRefusedUnlessForced() throws {
        let existing = folder.appendingPathComponent("out.pdf")
        try Data("old".utf8).write(to: existing)
        XCTAssertThrowsError(try PDFCacheOutput.refuseExistingDestination(existing.path, force: false)) { error in
            guard case SafariBrowserError.pdfCache(.destinationExists) = error else { return XCTFail("\(error)") }
        }
        XCTAssertNoThrow(try PDFCacheOutput.refuseExistingDestination(existing.path, force: true))
        XCTAssertEqual(try Data(contentsOf: existing), Data("old".utf8))
        _ = try publish(TabPDFFixture.pdf(), force: true)
        XCTAssertEqual(try Data(contentsOf: existing), TabPDFFixture.pdf())
    }

    func testAMissingFolderAndAFolderDestinationAreRefusedEarly() throws {
        XCTAssertThrowsError(try PDFCacheOutput.refuseExistingDestination(folder.appendingPathComponent("no/out.pdf").path, force: false)) { error in
            guard case SafariBrowserError.pdfCache(.destinationDirectoryMissing) = error else { return XCTFail("\(error)") }
        }
        XCTAssertThrowsError(try PDFCacheOutput.refuseExistingDestination(folder.path, force: true)) { error in
            guard case SafariBrowserError.pdfCache(.destinationWriteFailed) = error else { return XCTFail("\(error)") }
        }
    }

    func testAFileWhereTheFolderShouldBeIsRefusedEarly() throws {
        let file = folder.appendingPathComponent("notes.txt")
        try Data("x".utf8).write(to: file)
        XCTAssertThrowsError(try PDFCacheOutput.refuseExistingDestination(file.appendingPathComponent("out.pdf").path, force: false)) { error in
            guard case SafariBrowserError.pdfCache(.destinationDirectoryMissing) = error else { return XCTFail("\(error)") }
        }
    }
}

final class SavePDFCommandTests: XCTestCase, @unchecked Sendable {
    private let target = ["--window", "1", "--tab-in-window", "53"]
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("save-pdf-cmd-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: folder) }

    private func run(
        _ args: [String], page: FakePage, fake: JSCommandRoundTripTests.FakeSafari = .init(), vanishOn: String? = nil
    ) async throws -> String {
        let context = DaemonRequestContext(probe: { _ in .clear }, environment: [:])
        let command = try SavePDFCommand.parse(args)
        let out = JSCommandRoundTripTests.FDCapture(STDOUT_FILENO)
        out.start()
        do {
            try await DaemonRequestContext.$current.withValue(context) {
                try await WindowDialogObservation.$provider.withValue({ WindowDialogObservation.unavailable(reason: "test") }) {
                    try await DaemonRequestContext.$appleScriptRunner.withValue({ script in
                        if let vanishOn, script.contains(vanishOn) { return try fake.respond(script) }
                        return script.contains("do JavaScript") ? try page.respond(script) : try fake.respond(script)
                    }) { try await command.run() }
                }
            }
        } catch { _ = out.stop(); throw error }
        return out.stop()
    }

    func testNoTargetIsAUsageErrorBeforeAnythingRuns() {
        for args in [["out.pdf"], ["out.pdf", "--first-match"], ["out.pdf", "--force", "--json"]] {
            XCTAssertThrowsError(try SavePDFCommand.parse(args), "\(args)") { error in
                XCTAssertEqual(SafariBrowser.exitCode(for: error).rawValue, 64)
                XCTAssertTrue(SafariBrowser.message(for: error).contains("--url"), SafariBrowser.message(for: error))
            }
        }
    }

    /// Were `profile:` dropped from the resolution, the read would go to another profile's tab.
    func testAProfileWithNoSuchTabStopsTheCommand() async throws {
        let path = folder.appendingPathComponent("out.pdf").path
        let page = TabPDFFixture.page()
        do {
            _ = try await run([path, "--url", "w1.example/1", "--profile", "其他"], page: page)
            XCTFail("accepted")
        } catch SafariBrowserError.documentNotFound {}
        XCTAssertEqual(page.sent, [])
    }

    func testProfileIsAccepted() throws {
        XCTAssertNoThrow(try SavePDFCommand.parse(["out.pdf", "--url", "x", "--profile", "個人"]))
        XCTAssertTrue(TargetOptions.honoredProfileCommandsHelp.contains("save-pdf"))
    }

    func testTheOutputLineHasNoQuery() async throws {
        let path = folder.appendingPathComponent("out.pdf").path
        let page = TabPDFFixture.page()
        let line = try await run([path] + target, page: page)
        XCTAssertFalse(line.contains("SECRET"), line)
        XCTAssertTrue(line.contains("from tab https://cdn.example.org/1-s2.0/main.pdf"), line)
        XCTAssertTrue(line.contains("1 page(s)"), line)
        XCTAssertEqual(try Data(contentsOf: URL(fileURLWithPath: path)), TabPDFFixture.pdf())
    }

    /// Each row runs the command: a controlled tab without the flag is refused before the fetch and writes no
    /// file; every other row writes the file and the line names the verdict when it is not `none`.
    /// spec-example: save-pdf / verdicts and the flag
    func testVerdictsAndTheFlag() async throws {
        let rows: [(label: String, controlled: Bool, workerStarts: [Double], allow: Bool, verdict: String?)] = [
            ("not controlled", false, [12], false, "none"),
            ("not controlled, flag", false, [12], true, "none"),
            ("controlled, no flag", true, [0], false, nil),
            ("controlled, 0, flag", true, [0], true, "not-seen"),
            ("controlled, 0 and 12, flag", true, [0, 12], true, "seen"),
            ("controlled, no entry, flag", true, [], true, "unconfirmed"),
        ]
        for (i, row) in rows.enumerated() {
            let path = folder.appendingPathComponent("row-\(i).pdf").path
            let page = TabPDFFixture.page(serviceWorker: row.controlled, entries: row.workerStarts.map { .init(workerStart: $0) })
            let args = [path] + (row.allow ? ["--allow-service-worker"] : []) + target
            guard let verdict = row.verdict else {
                do {
                    _ = try await run(args, page: page)
                    XCTFail("\(row.label): saved")
                } catch SafariBrowserError.savePDF(.serviceWorker) {}
                XCTAssertFalse(FileManager.default.fileExists(atPath: path), "\(row.label): no file")
                XCTAssertEqual(TabPDFFixture.fetches(page), [], "\(row.label): fetch not called")
                continue
            }
            let line = try await run(args, page: page)
            XCTAssertEqual(try Data(contentsOf: URL(fileURLWithPath: path)), TabPDFFixture.pdf(), row.label)
            if verdict == "none" {
                XCTAssertFalse(line.contains("service worker"), "\(row.label): \(line)")
            } else {
                XCTAssertTrue(line.hasSuffix("service worker: \(verdict)\n") || line.hasSuffix("service worker: \(verdict)"), "\(row.label): \(line)")
            }
        }
        XCTAssertFalse(try SavePDFCommand.parse(["out.pdf", "--url", "x"]).allowServiceWorker)
    }

    /// Without the flag no read can reach a service worker, so the message says plainly that no request was sent.
    /// With it, on a tab the page recorded as controlled, the page works out the read's verdict when the read fails, and
    /// the message reports what the timing entries show; on a tab the page recorded as uncontrolled it names no service
    /// worker and the page never touched resource timing; a record that cannot be read back gets the conditional
    /// sentence (#390 fix2, fix3, fix4). Each row checks the failure and the phrases its Example row requires.
    /// spec-example: save-pdf / the exception in the error messages
    func testTheExceptionInTheErrorMessages() async throws {
        let html = Data("<html>not a pdf</html>".utf8)
        let unreadable = TabPDFFixture.page(reject: true, serviceWorker: true)
        unreadable.forced = { $0.contains(".ctl") && !$0.contains("fetch(") ? "" : nil }
        let over = TabPDFReader.maxBytes + 1
        typealias Row = (label: String, allow: Bool, page: FakePage, expected: SavePDFFailure, says: [String], never: [String])
        let quiet = ["service worker"]
        let rows: [Row] = [
            ("not given, not held", false, TabPDFFixture.page(reject: true), .notHeld(detail: "TypeError"), ["No request for the document was sent."], quiet),
            ("given, controlled, not held, no entry", true, TabPDFFixture.page(reject: true, serviceWorker: true), .notHeld(detail: "TypeError", serviceWorker: .verdict(.unconfirmed)), ["service worker: unconfirmed", "No timing entry for this address", "shows whether"], ["service worker handled the read", "did not handle the read"]),
            ("given, controlled, not held, entry above 0", true, TabPDFFixture.page(reject: true, serviceWorker: true, entries: [.init(workerStart: 12)]), .notHeld(detail: "TypeError", serviceWorker: .verdict(.seen)), ["service worker: seen", "handled a fetch of it"], ["answer"]),
            ("given, uncontrolled, not held", true, TabPDFFixture.page(reject: true), .notHeld(detail: "TypeError"), ["No request for the document was sent."], quiet),
            ("given, record of control unreadable, not held", true, unreadable, .notHeld(detail: "TypeError", serviceWorker: .unknown), ["may have gone to a service worker"], ["answer"]),
            ("not given, 404", false, TabPDFFixture.page(status: 404), .badStatus(code: 404), ["No request was sent."], quiet),
            ("given, controlled, 404, no entry", true, TabPDFFixture.page(status: 404, serviceWorker: true), .badStatus(code: 404, serviceWorker: .verdict(.unconfirmed)), ["^The tab answered with HTTP 404", "service worker: unconfirmed", "No timing entry for this address"], ["service worker: seen"]),
            ("given, controlled, 404, entry above 0", true, TabPDFFixture.page(status: 404, serviceWorker: true, entries: [.init(workerStart: 12)]), .badStatus(code: 404, serviceWorker: .verdict(.seen)), ["^The tab answered with HTTP 404", "service worker: seen"], []),
            ("given, controlled, too large, entry above 0", true, TabPDFFixture.page(serviceWorker: true, reportedSize: over, entries: [.init(workerStart: 12)]), .tooLarge(bytes: over, serviceWorker: .verdict(.seen)), ["over the", "service worker: seen"], []),
            ("given, seen, not a PDF", true, TabPDFFixture.page(bytes: html, serviceWorker: true, entries: [.init(workerStart: 12)]), .bytesNotPDF(serviceWorker: .verdict(.seen)), ["^What the read returned", "service worker: seen"], []),
            ("given, seen, starts with %PDF- but unreadable", true, TabPDFFixture.page(bytes: Data("%PDF-1.4\nnot a document\n".utf8), serviceWorker: true, entries: [.init(workerStart: 12)]), .unreadablePDF(detail: "CoreGraphics could not open it", serviceWorker: .verdict(.seen)), ["^The copy starts with %PDF- but is not a readable PDF", "service worker: seen"], []),
            ("given, not-seen, not a PDF", true, TabPDFFixture.page(bytes: html, serviceWorker: true, entries: [.init(workerStart: 0)]), .bytesNotPDF(serviceWorker: .verdict(.notSeen)), ["^What the tab holds", "service worker: not-seen", "show no fetch"], []),
            ("not given, not a PDF", false, TabPDFFixture.page(bytes: html), .bytesNotPDF(), ["^What the tab holds", "No request was sent."], quiet),
            ("given, uncontrolled, not a PDF", true, TabPDFFixture.page(bytes: html), .bytesNotPDF(), ["^What the tab holds"], quiet),
        ]
        for (i, row) in rows.enumerated() {
            let path = folder.appendingPathComponent("exception-\(i).pdf").path
            do {
                _ = try await run([path] + (row.allow ? ["--allow-service-worker"] : []) + target, page: row.page)
                XCTFail("\(row.label): saved")
            } catch SafariBrowserError.savePDF(let failure) {
                XCTAssertEqual(failure, row.expected, "\(row.label): \(failure.message)")
                // A phrase starting with ^ is the message's opening, as the Example's "opens" cells say.
                for phrase in row.says {
                    let found = phrase.hasPrefix("^") ? failure.message.hasPrefix(String(phrase.dropFirst())) : failure.message.contains(phrase)
                    XCTAssertTrue(found, "\(row.label) lacks '\(phrase)': \(failure.message)")
                }
                for phrase in row.never { XCTAssertFalse(failure.message.contains(phrase), "\(row.label) has '\(phrase)': \(failure.message)") }
            }
            XCTAssertFalse(FileManager.default.fileExists(atPath: path), "\(row.label): no file")
            if row.label.hasPrefix("not given") || row.label.contains("uncontrolled") {
                XCTAssertEqual(row.page.evaluate("__timing"), "0", "\(row.label): resource timing was read")
            }
        }
    }

    /// The record of control is read back only for the failures that use it (#390 verify r4 row 11).
    func testAFailureThatDoesNotUseTheRecordDoesNotReadIt() async throws {
        let page = TabPDFFixture.page(contentType: "text/html", serviceWorker: true)
        let path = folder.appendingPathComponent("not-pdf.pdf").path
        do {
            _ = try await run([path, "--allow-service-worker"] + target, page: page)
            XCTFail("saved")
        } catch SafariBrowserError.savePDF(let failure) {
            guard case .notPDF = failure else { return XCTFail("\(failure)") }
        }
        XCTAssertFalse(page.javaScripts.contains { $0.contains(".ctl") && !$0.contains("fetch(") }, "the record was read")
    }

    /// spec-example: save-pdf / an uncontrolled tab never reads resource timing
    func testAnUncontrolledTabNeverReadsResourceTimingAndTheFileIsWritten() async throws {
        let path = folder.appendingPathComponent("uncontrolled.pdf").path
        let page = TabPDFFixture.page(entries: [.init(workerStart: 12)], timingThrows: true)
        let line = try await run([path] + target, page: page)
        XCTAssertEqual(try Data(contentsOf: URL(fileURLWithPath: path)), TabPDFFixture.pdf())
        XCTAssertFalse(line.contains("service worker"), line)
        XCTAssertEqual(page.evaluate("'' + __timing"), "0")
    }

    /// spec-example: save-pdf / an entry above 0 outweighs one without a number
    func testAnEntryAbove0OutweighsOneWithoutANumberAndTheFileIsWritten() async throws {
        let name = TabPDFFixture.Entry().name
        for (i, (workerStarts, verdict)) in [(["NaN", "12"], "seen"), (["NaN", "0"], "unconfirmed")].enumerated() {
            let path = folder.appendingPathComponent("outweighs-\(i).pdf").path
            let page = TabPDFFixture.page(serviceWorker: true)
            let entries = workerStarts.map { "{ name: '\(name)', initiatorType: 'fetch', startTime: 150, workerStart: \($0) }" }
            _ = page.evaluate("performance.getEntriesByType = function () { return [\(entries.joined(separator: ", "))]; };")
            let line = try await run([path, "--allow-service-worker"] + target, page: page)
            XCTAssertEqual(try Data(contentsOf: URL(fileURLWithPath: path)), TabPDFFixture.pdf(), verdict)
            XCTAssertTrue(line.trimmingCharacters(in: .newlines).hasSuffix("service worker: \(verdict)"), "\(verdict): \(line)")
        }
    }

    func testThePathParametersAndCredentialsAreNotPrinted() async throws {
        let path = folder.appendingPathComponent("out.pdf").path
        let page = TabPDFFixture.page(url: "https://cdn.example.org/x;jsessionid=SECRET/main.pdf")
        let line = try await run([path, "--json"] + target, page: page)
        XCTAssertFalse(line.contains("SECRET"), line)
    }

    /// A tab that vanishes names the target. The untranslated error lists every profile's tabs, and this
    /// Mac has other people's profiles in Safari.
    func testAVanishedTabDoesNotListOtherTabs() async throws {
        for args in [target, ["--window", "1"]] {
            let path = folder.appendingPathComponent("gone-\(args.count).pdf").path
            let fake = JSCommandRoundTripTests.FakeSafari(failJSContaining: "only-if-cached")
            do {
                _ = try await run([path] + args, page: TabPDFFixture.page(), fake: fake, vanishOn: "only-if-cached")
                XCTFail("accepted")
            } catch let error as SafariBrowserError {
                guard case .anchoredTargetChanged = error else { return XCTFail("\(args): \(error)") }
                XCTAssertFalse(error.localizedDescription.contains("w2.example"), error.localizedDescription)
            }
            XCTAssertFalse(FileManager.default.fileExists(atPath: path))
        }
    }

    func testJSONHasTheSixFieldsAndNoQuery() async throws {
        let path = folder.appendingPathComponent("out.pdf").path
        let output = try await run([path, "--json"] + target, page: TabPDFFixture.page())
        XCTAssertFalse(output.contains("SECRET"), output)
        let object = try JSONSerialization.jsonObject(with: Data(output.utf8)) as? [String: Any]
        XCTAssertEqual(Set(object?.keys ?? [:].keys), ["path", "size", "pages", "source", "url", "service_worker"])
        XCTAssertEqual(object?["service_worker"] as? String, "none")
        XCTAssertEqual(object?["source"] as? String, "tab")
        XCTAssertEqual(object?["pages"] as? Int, 1)
        XCTAssertEqual(object?["size"] as? Int, TabPDFFixture.pdf().count)
    }

    func testAnExistingDestinationStopsBeforeAnyScriptRuns() async throws {
        let path = folder.appendingPathComponent("out.pdf").path
        try Data("old".utf8).write(to: URL(fileURLWithPath: path))
        let page = TabPDFFixture.page()
        let fake = JSCommandRoundTripTests.FakeSafari()
        do { _ = try await run([path] + target, page: page, fake: fake); XCTFail("accepted") }
        catch SafariBrowserError.pdfCache(.destinationExists) {}
        XCTAssertEqual(page.sent, [])
        XCTAssertEqual(try Data(contentsOf: URL(fileURLWithPath: path)), Data("old".utf8))
    }

    func testAFailureLeavesNoFileAndNoSecretInTheMessage() async throws {
        let path = folder.appendingPathComponent("out.pdf").path
        do { _ = try await run([path] + target, page: TabPDFFixture.page(reject: true)); XCTFail("accepted") }
        catch { XCTAssertFalse("\(error)".contains("SECRET")); XCTAssertFalse(error.localizedDescription.contains("SECRET")) }
        XCTAssertFalse(FileManager.default.fileExists(atPath: path))
    }
}

final class PDFCacheNamesSavePDFTests: XCTestCase {
    func testATabMissNamesSavePDFAndAKeyMissDoesNot() {
        XCTAssertThrowsError(try PDFCacheSelection.select(tabURL: "https://e.org/a.pdf?SECRET", from: [])) { error in
            let text = (error as? SafariBrowserError)?.errorDescription ?? ""
            XCTAssertTrue(text.contains("safari-browser save-pdf"), text)
            XCTAssertFalse(text.contains("SECRET"), text)
            // #390 fix2: the hint keeps the exception a read made with the flag has.
            XCTAssertTrue(text.contains("--allow-service-worker") && text.contains("its service worker may receive the read"), text)
        }
        XCTAssertFalse(PDFCacheFailure.noMatch(subject: "key x").message.contains("save-pdf"))
    }
}

/// Reading back the page's record of control after a failed read made with the flag (#390 verify r5 row 9).
final class TabPDFRecordReadTests: XCTestCase {
    private final class Scripts { var all: [String] = [] }

    func testTheRecordIsNotReadPastTheDeadline() async {
        let scripts = Scripts()
        do {
            _ = try await TabPDFReader.awaitCompletion(
                slot: ResultSlot.make(), deadline: ContinuousClock.now - .seconds(1), deadlineSeconds: 60, allowServiceWorker: true
            ) { script in
                scripts.all.append(script)
                return script.contains(".ctl") ? "yes:seen" : "fail:not-held:TypeError"
            }
            XCTFail("returned")
        } catch SafariBrowserError.savePDF(let failure) {
            XCTAssertEqual(failure, .notHeld(detail: "TypeError", serviceWorker: .unknown))
        } catch { XCTFail("\(error)") }
        XCTAssertFalse(scripts.all.contains { $0.contains(".ctl") }, "the record was read past the deadline")
    }

    func testACancelledRecordReadStaysACancellation() async {
        do {
            _ = try await TabPDFReader.awaitCompletion(
                slot: ResultSlot.make(), deadline: ContinuousClock.now + .seconds(60), deadlineSeconds: 60, allowServiceWorker: true
            ) { script in
                if script.contains(".ctl") { throw CancellationError() }
                return "fail:not-held:TypeError"
            }
            XCTFail("returned")
        } catch is CancellationError {
        } catch { XCTFail("not a cancellation: \(error)") }
    }

    func testACancellationDuringTheRecordReadIsNotLost() async {
        let task = Task { () async throws -> String in
            do {
                _ = try await TabPDFReader.awaitCompletion(
                    slot: ResultSlot.make(), deadline: ContinuousClock.now + .seconds(60), deadlineSeconds: 60, allowServiceWorker: true
                ) { script in
                    if script.contains(".ctl") { withUnsafeCurrentTask { $0?.cancel() }; return "yes:seen" }
                    return "fail:not-held:TypeError"
                }
                return "returned"
            } catch SafariBrowserError.savePDF(let failure) { return "\(failure)" }
        }
        do {
            let outcome = try await task.value
            XCTFail("not a cancellation: \(outcome)")
        } catch is CancellationError {
        } catch { XCTFail("not a cancellation: \(error)") }
    }
}
