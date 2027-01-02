import XCTest
import Foundation
@testable import SafariBrowser

/// #341: `save-image --with-cookies` (`SafariBridge.fetchResourceWithCookies`) against a page that really
/// runs what it is sent (`FakePage`), with `fetch` and `FileReader` shims. The transfer used to live in fixed
/// page globals (`window.__sbResource*`) that every call reset when it started, so a second call on the same
/// page could hand the first one its bytes: the #190 shape. Each interleaving test runs a second call's page
/// side (the first call's own start script, for another resource and under another slot name) in the middle
/// of the first call.
final class SaveImageCookieSlotTests: XCTestCase, @unchecked Sendable {
    private static let first = "https://cdn.example/first.png"
    private static let second = "https://cdn.example/second.png"
    /// Two chunks of data URL each, so the read is a chunked read.
    private static let firstBytes = Data(repeating: 0x41, count: 300_000)
    private static let secondBytes = Data(repeating: 0x42, count: 300_000)

    /// A page whose `fetch` answers each URL in `bodies`, and never settles for one it does not know.
    private func makePage(bodies: [String: (status: Int, bytes: Data)], contentLength: Int? = nil) -> FakePage {
        let page = FakePage()
        var table: [String: Any] = [:]
        for (url, body) in bodies {
            table[url] = ["status": body.status, "size": body.bytes.count, "b64": body.bytes.base64EncodedString()]
        }
        let json = String(decoding: try! JSONSerialization.data(withJSONObject: table), as: UTF8.self)
        _ = page.evaluate("""
            var __bodies = \(json), __fetches = [];
            function FileReader() {}
            FileReader.prototype.readAsDataURL = function (b) {
                var self = this; self.result = 'data:image/png;base64,' + b.b64;
                Promise.resolve().then(function () { self.onloadend(); });
            };
            function fetch(u, o) {
                __fetches.push(JSON.stringify({ u: u, o: o }));
                var r = __bodies[u];
                if (!r) { return new Promise(function () {}); }
                return Promise.resolve({ ok: r.status >= 200 && r.status < 300, status: r.status,
                    headers: { get: function () { return \(contentLength.map { "'\($0)'" } ?? "null"); } },
                    blob: function () { return Promise.resolve({ size: r.size, b64: r.b64 }); } });
            }
            """)
        return page
    }

    private func withPage<T: Sendable>(_ page: FakePage, _ body: @Sendable () async throws -> T) async rethrows -> T {
        let context = DaemonRequestContext(probe: { _ in .clear }, environment: [:])
        return try await DaemonRequestContext.$current.withValue(context) {
            try await DaemonRequestContext.$appleScriptRunner.withValue({ try page.respond($0) }) {
                try await body()
            }
        }
    }

    private func fetch(_ url: String, _ page: FakePage, cap: Int = 10 * 1_048_576, timeout: Double = 30) async throws -> Data {
        try await withPage(page) {
            try await SafariBridge.fetchResourceWithCookies(url: url, sizeHardCapBytes: cap, timeoutSeconds: timeout)
        }
    }

    /// What another call would run in the page to start its own download of `second`: the first call's start
    /// script with the other address and, where it names a slot, another slot.
    private func secondCallStart(_ page: FakePage) -> String {
        let start = page.javaScripts[0]
        XCTAssertTrue(start.contains("fetch("), "the first script is not the start script: \(start.prefix(120))")
        return start
            .replacingOccurrences(of: "first.png", with: "second.png")
            .replacingOccurrences(of: "__sbr_[0-9a-z]+", with: ResultSlot.make().key, options: .regularExpression)
    }

    // MARK: - each call gets its own bytes

    func testTheBytesComeBackThroughAFetchThatCarriesCredentials() async throws {
        let page = makePage(bodies: [Self.first: (status: 200, bytes: Self.firstBytes)])
        let bytes = try await fetch(Self.first, page)
        XCTAssertEqual(bytes, Self.firstBytes)
        // spectra-scenario: save-image / The scripts of a --with-cookies download
        XCTAssertEqual(page.javaScripts.count, 5, "one start, one status, two chunks and one cleanup")
        let fetches = (page.evaluate("__fetches.join('\\n')") ?? "").split(separator: "\n")
        XCTAssertEqual(fetches.count, 1)
        XCTAssertTrue(fetches[0].contains("\"credentials\":\"include\""), String(fetches[0]))
    }

    func testASecondCallStartingWhileTheFirstWaitsDoesNotChangeTheFirstCallsBytes() async throws {
        let page = makePage(bodies: [Self.first: (status: 200, bytes: Self.firstBytes), Self.second: (status: 200, bytes: Self.secondBytes)])
        var intruded = false
        page.beforeRun = { script in
            // the first call has started its fetch; before its next step, another call starts and completes its own
            if !intruded, FakePage.javaScript(in: script) != nil, page.javaScripts.count == 1 {
                intruded = true
                _ = page.evaluate(self.secondCallStart(page))
            }
        }
        let bytes = try await fetch(Self.first, page)
        XCTAssertTrue(intruded, "the second call never ran, so nothing was tested")
        XCTAssertEqual(bytes.count, Self.firstBytes.count)
        XCTAssertTrue(bytes == Self.firstBytes, "the first call came back with another call's bytes")
    }

    func testASecondCallStartingBetweenChunkReadsDoesNotChangeTheFirstCallsBytes() async throws {
        let page = makePage(bodies: [Self.first: (status: 200, bytes: Self.firstBytes), Self.second: (status: 200, bytes: Self.secondBytes)])
        var intruded = false
        page.beforeRun = { script in
            // just before the SECOND chunk of the first call is read
            if !intruded, script.contains("a = \(ResultSlot.chunkSize),") || script.contains("substring(\(ResultSlot.chunkSize),") {
                intruded = true
                _ = page.evaluate(self.secondCallStart(page))
            }
        }
        let bytes = try await fetch(Self.first, page)
        XCTAssertTrue(intruded, "the second chunk read was never reached, so nothing was tested")
        XCTAssertTrue(bytes == Self.firstBytes, "the first call came back with bytes that are not its own")
    }

    func testTheOldSharedNamesAreNeverUsed() async throws {
        let page = makePage(bodies: [Self.first: (status: 200, bytes: Self.firstBytes)])
        _ = try await fetch(Self.first, page)
        for script in page.javaScripts {
            XCTAssertFalse(script.contains("__sbResource"), "a fixed page global in: \(script.prefix(160))")
        }
    }

    // MARK: - nothing is left behind

    func testNothingIsLeftOnThePageAfterASuccess() async throws {
        let page = makePage(bodies: [Self.first: (status: 200, bytes: Self.firstBytes)])
        let before = page.windowKeys()
        _ = try await fetch(Self.first, page)
        XCTAssertEqual(page.windowKeys(), before, "any new property on window is a leftover")
    }

    func testAnHTTPErrorKeepsItsStatusAndLeavesNoSlot() async {
        let page = makePage(bodies: [Self.first: (status: 404, bytes: Data("nope".utf8))])
        do {
            _ = try await fetch(Self.first, page)
            XCTFail("a 404 must fail")
        } catch SafariBrowserError.downloadFailed(_, let status, let reason) {
            XCTAssertEqual(status, 404)
            XCTAssertEqual(reason, "HTTP:404")
        } catch { XCTFail("\(error)") }
        XCTAssertEqual(page.keys(withPrefix: "__sbr_"), [])
    }

    // spectra-scenario: save-image / the address of a resource in an error / the page repeats the address in its error
    func testAnErrorOfThePageThatRepeatsTheAddressIsShortenedToo() async {
        let address = "https://cdn.example/x.jpg?sig=MARKER"
        let page = makePage(bodies: [:])
        page.evaluate("window.fetch = function(u){ throw new Error('cannot load ' + u); }")
        do {
            _ = try await fetch(address, page)
            XCTFail("the fetch throws")
        } catch {
            XCTAssertFalse("\(error) \(error.localizedDescription)".contains("MARKER"), "\(error)")
            XCTAssertTrue("\(error)".contains("cannot load https://cdn.example/x.jpg"), "\(error)")
        }
    }

    // spectra-scenario: save-image / the address of a resource in an error / Safari does not answer in time
    func testAScriptThatRunsOutOfTimeDoesNotBringTheAddressIntoTheError() async {
        let address = "https://cdn.example/x.jpg?sig=MARKER"
        let context = DaemonRequestContext(probe: { _ in .clear }, environment: [:])
        do {
            _ = try await DaemonRequestContext.$current.withValue(context) {
                try await DaemonRequestContext.$appleScriptRunner.withValue({ script in
                    guard script.contains("MARKER") else { return "1" }   // the id of the window
                    throw SafariBrowserError.processTimedOut(command: "osascript -e \(script)", seconds: 30)
                }) { try await SafariBridge.fetchResourceWithCookies(url: address) }
            }
            XCTFail("it runs out of time")
        } catch {
            XCTAssertFalse("\(error) \(error.localizedDescription)".contains("MARKER"), "\(error)")
            XCTAssertTrue(error.localizedDescription.contains("within 30 seconds") && error.localizedDescription.contains("x.jpg?…"), "\(error)")
        }
    }

    func testOverTheCapFailsClosedWithTheSizeThePageReported() async {
        let page = makePage(bodies: [Self.first: (status: 200, bytes: Data(repeating: 0x43, count: 100))])
        do {
            _ = try await fetch(Self.first, page, cap: 10)
            XCTFail("over the cap must fail")
        } catch SafariBrowserError.downloadSizeCapExceeded(_, let cap, let actual) {
            XCTAssertEqual(cap, 10)
            XCTAssertEqual(actual, 100)
        } catch { XCTFail("\(error)") }
        XCTAssertEqual(page.keys(withPrefix: "__sbr_"), [])
    }

    /// A page that did not answer in time is not asked again, whoever says that the time was over; any other failure
    /// still removes the transfer.
    // spectra-scenario: save-image / A --with-cookies transfer whose page does not answer in time / a daemon and none
    func testAPageThatDidNotAnswerInTimeIsNotAskedToRemoveTheTransfer() async {
        let late = DaemonClient.Error.requestOutcomeUnknown(DaemonClient.Error.ioError(DaemonClient.Error.timedOut).description)
        for (failure, left) in [(late, 1), (SafariBrowserError.processTimedOut(command: "x", seconds: 1), 1),
                                (SafariBrowserError.appleScriptFailed("x"), 0)] as [(Error, Int)] {
            let page = makePage(bodies: [Self.first: (status: 200, bytes: Self.firstBytes)])
            let context = DaemonRequestContext(probe: { _ in .clear }, environment: [:])
            do {
                _ = try await DaemonRequestContext.$current.withValue(context) {
                    try await DaemonRequestContext.$appleScriptRunner.withValue({ script in
                        let reply = try page.respond(script)
                        if page.javaScripts.count == 2 { throw failure }
                        return reply
                    }) { try await SafariBridge.fetchResourceWithCookies(url: Self.first, sizeHardCapBytes: 10 * 1_048_576, timeoutSeconds: 30) }
                }
                XCTFail("\(failure)")
            } catch SafariBrowserError.downloadFailed(_, nil, let reason) where left == 1 {   // #229: worded as a download that failed
                XCTAssertTrue(reason.contains(failure is DaemonClient.Error ? "did not answer in time through the daemon" : "did not answer within 1 seconds"), reason)
            } catch {
                XCTAssertEqual(left, 0, "a timeout is a failed download: \(error)")
                XCTAssertEqual("\(error)", "\(failure)")
            }
            XCTAssertEqual(page.javaScripts.count, left == 1 ? 2 : 3, "\(failure): the scripts that were sent")
            XCTAssertEqual(page.keys(withPrefix: "__sbr_").count, left, "\(failure)")
        }
    }

    func testAPageReplacedBeforeTheFetchCompletesFailsAtOnce() async {
        // `fetch` never settles for this address, so only the replacement can end the call before the timeout.
        let page = makePage(bodies: [:])
        var replaced = false
        page.beforeRun = { script in
            if !replaced, FakePage.javaScript(in: script) != nil, page.javaScripts.count == 1 {
                replaced = true
                page.replaceDocument()
            }
        }
        do {
            _ = try await fetch(Self.first, page, timeout: 1)
            XCTFail("a replaced page must fail")
        } catch SafariBrowserError.downloadFailed(_, _, let reason) {
            XCTAssertTrue(replaced)
            XCTAssertTrue(reason.contains("replaced"), reason)
        } catch { XCTFail("\(error)") }
    }
}
