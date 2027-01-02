import XCTest
import Foundation
@testable import SafariBrowser

/// #454: `upload --js` against a page that really runs what it is sent (`FakePage`). The file used to be
/// collected in one fixed page global, so a second upload on the same page emptied it or added to it.
final class UploadBufferIsolationTests: XCTestCase, @unchecked Sendable {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("sb-454-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }
    override func tearDownWithError() throws { try FileManager.default.removeItem(at: folder) }

    /// A page with file fields `#a` and `#b`. A `File` remembers its bytes as a string of one character per byte.
    private func makePage() -> FakePage {
        let page = FakePage()
        furnish(page, at: "https://w1.example/form")
        return page
    }

    private func furnish(_ page: FakePage, at address: String) {
        _ = page.evaluate("""
            var location = { href: '\(address)' };
            var __fields = { '#a': { files: [], dispatchEvent: function () {} }, '#b': { files: [], dispatchEvent: function () {} } };
            var document = { querySelector: function (s) { return __fields[s] || null; } };
            function atob(s) {
                var t = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/', out = [], bits = 0, n = 0;
                for (var i = 0; i < s.length; i++) {
                    if (s[i] === '=') { break; }
                    bits = (bits << 6 | t.indexOf(s[i])) & 0xFFFFFF; n += 6;
                    if (n >= 8) { n -= 8; out.push(String.fromCharCode(bits >> n & 255)); }
                }
                return out.join('');
            }
            function Blob(parts) { var b = parts[0], o = []; for (var i = 0; i < b.length; i++) { o.push(String.fromCharCode(b[i])); } this.text = o.join(''); }
            function File(parts, name) { this.name = name; this.text = parts[0].text; }
            function DataTransfer() { var f = this.files = []; this.items = { add: function (x) { f.push(x); } }; }
            function Event() {}
            """)
    }

    private func upload(_ field: String, _ file: URL, _ page: FakePage) async throws {
        let command = try UploadCommand.parse(["--js", field, file.path])
        let context = DaemonRequestContext(probe: { _ in .clear }, environment: [:])
        try await DaemonRequestContext.$current.withValue(context) {
            try await DaemonRequestContext.$appleScriptRunner.withValue({ try page.respond($0) }) {
                try await command.run()
            }
        }
    }

    private func file(_ name: String, _ letter: Character, _ count: Int) throws -> URL {
        let url = folder.appendingPathComponent(name)
        try Data(String(repeating: letter, count: count).utf8).write(to: url)
        return url
    }

    /// What the field holds: the file's name, its length and the characters it is made of.
    private func held(_ field: String, _ page: FakePage) -> String? {
        page.evaluate("""
            (function () { var f = __fields['\(field)'].files[0]; if (!f) { return 'nothing'; }
            var seen = {}; for (var i = 0; i < f.text.length; i++) { seen[f.text[i]] = 1; }
            return f.name + ' ' + f.text.length + ' ' + Object.keys(seen).sort().join(''); })()
            """)
    }

    // spectra-scenario: file-upload / Two uploads on one page at the same time / Two files of 300,000 bytes
    func testAnUploadThatStartsDuringAnotherLeavesItAlone() async throws {
        let first = try file("first.txt", "A", 300_000), second = try file("second.txt", "B", 300_000)
        // The second upload's page side, recorded on a page of its own.
        let recorded = makePage()
        try await upload("#b", second, recorded)
        let script = recorded.javaScripts
        XCTAssertEqual(script.count, 4, "the start, which also reads the address, two chunks and the injection")

        // Its scripts run one by one between the first upload's.
        for start in 1...4 {
            let page = makePage()
            var calls = 0, next = 0
            page.beforeRun = { _ in
                calls += 1
                if calls > start, next < script.count { _ = page.evaluate(script[next]); next += 1 }
            }
            try await upload("#a", first, page)
            page.beforeRun = nil
            while next < script.count { _ = page.evaluate(script[next]); next += 1 }
            XCTAssertEqual(held("#a", page), "first.txt 300000 A", "second upload from call \(start)")
            XCTAssertEqual(held("#b", page), "second.txt 300000 B", "second upload from call \(start)")
            XCTAssertEqual(page.keys(withPrefix: "__sb"), [], "second upload from call \(start)")
        }
    }

    func testChunksAndNavigationSignals() throws {
        for count in [0,1,9,10,11,70] {
            let text = Data(repeating:9,count:count * 3).base64EncodedString()
            let chunks = Array(UploadChunks(text,size:4))
            XCTAssertEqual(chunks.count, count)
            XCTAssertEqual(chunks.joined(), text)
        }
        for size in [1,2,3,149999,150000,150001] {
            let encoded = Data(repeating:33,count:size).base64EncodedString()
            XCTAssertEqual(UploadChunks(encoded).joined(),encoded)
        }
        let buffer = UploadCommand.UploadBuffer()
        let page = makePage()
        XCTAssertEqual(page.evaluate(buffer.start),"https://w1.example/form")
        _ = page.evaluate("location.href += '#a'")
        for i in 0..<10 { XCTAssertEqual(page.evaluate(buffer.put("YWJj", at:i)), i == 9 ? "https://w1.example/form" : "OK") }
        _ = page.evaluate("location.href = 'https://w1.example/new'")
        XCTAssertEqual(page.evaluate(buffer.put("YWJj",at:19)), "https://w1.example/new")
    }

    /// Uploads a file whose page does `change` just before the chunk with the number `at` (from 1) is taken, or before
    /// the file is put in the field when there is none. Gives back the error and how many chunks were sent.
    private func failure(of count: Int, at: Int, _ page: FakePage, _ change: @escaping () -> Void) async throws -> (String?, Int) {
        var chunks = 0
        page.beforeRun = { script in
            if Self.isChunk(script) { chunks += 1; if chunks == at { change() } }
            else if script.contains("DataTransfer"), chunks < at { change() }
        }
        do { try await upload("#a", file("one.txt", "A", count), page) } catch { return ("\(error)", chunks) }
        return (nil, chunks)
    }

    /// The new page has no slot, so the slot cannot be what says where the page went.
    // spectra-scenario: file-upload / JS upload detects navigation / another page
    func testAPageThatWasReplacedDuringTheUploadIsNamed() async throws {
        let page = makePage()
        let (error, chunks) = try await failure(of: 1_650_000, at: 5, page) {
            page.replaceDocument()
            self.furnish(page, at: "https://w1.example/login?next=SECRET#top")
        }
        let text = try XCTUnwrap(error, "reported success")
        XCTAssertTrue(text.contains("was: https://w1.example/form, now: https://w1.example/login?…"), text)
        XCTAssertFalse(text.contains("GONE") || text.contains("SECRET"), text)
        XCTAssertEqual(chunks, 10)
        XCTAssertEqual(held("#a", page), "nothing")
    }

    // spectra-scenario: file-upload / JS upload detects navigation / the page was reloaded
    func testAPageThatWasReloadedDuringTheUploadIsSaidSo() async throws {
        let page = makePage()
        let (error, chunks) = try await failure(of: 1_650_000, at: 5, page) {
            page.replaceDocument()
            self.furnish(page, at: "https://w1.example/form")
        }
        let text = try XCTUnwrap(error, "reported success")
        XCTAssertTrue(text.contains("the data of this upload is not in the page"), text)
        XCTAssertFalse(text.contains("navigated away"), text)
        XCTAssertEqual(chunks, 10)
        XCTAssertEqual(held("#a", page), "nothing")
    }

    /// The document and the field are the same after `history.replaceState`.
    // spectra-scenario: file-upload / The page changes during an upload of fewer than ten chunks / only its address
    func testAPageThatChangesItsOwnAddressGetsASmallFile() async throws {
        for at in [2, 99] {   // while a chunk is sent, and just before the field gets the file
            let page = makePage()
            let (error, _) = try await failure(of: 300_000, at: at, page) { _ = page.evaluate("location.href = 'https://w1.example/draft/7'") }
            XCTAssertNil(error, "\(at)")
            XCTAssertEqual(held("#a", page), "one.txt 300000 A", "\(at)")
        }
    }

    // spectra-scenario: file-upload / The page changes during an upload of fewer than ten chunks / another page
    func testASmallFileIsNotGivenToAnotherPage() async throws {
        for at in [2, 99] {
            let page = makePage()
            let (error, _) = try await failure(of: 300_000, at: at, page) {
                page.replaceDocument()
                self.furnish(page, at: "https://w1.example/other")
            }
            XCTAssertTrue(error?.contains("the data of this upload is not in the page") == true, "\(at): \(error ?? "reported success")")
            XCTAssertEqual(held("#a", page), "nothing", "\(at)")
        }
    }

    func testModernAndLegacyDecodeIdentically() throws {
        let page = makePage()
        let decode = UploadChunks.decodeJS(realm: "window")
        let js = "(function(){var full = 'YWI='; " + decode + " return bytes.join(',');})()"
        _ = page.evaluate("Uint8Array.fromBase64=undefined")
        XCTAssertEqual(page.evaluate(js),"97,98")
        _ = page.evaluate("Uint8Array.fromBase64=function(x){__count();return new Uint8Array([97,98])}")
        XCTAssertEqual(page.evaluate(js),"97,98")
        XCTAssertEqual(page.executions,1)
    }

    // spectra-scenario: file-upload / A part of the file did not reach the page / the page decodes fewer bytes
    func testAFileThatIsDecodedToFewerBytesIsNotPutInTheField() async throws {
        let page = makePage()
        _ = page.evaluate("Uint8Array.fromBase64 = function () { return new Uint8Array([65, 65]); }")
        do { try await upload("#a", file("one.txt", "A", 300), page); XCTFail("reported success") }
        catch { XCTAssertTrue("\(error)".contains("Incomplete file bytes"), "\(error)") }
        XCTAssertEqual(held("#a", page), "nothing")
        XCTAssertEqual(page.keys(withPrefix: "__sb"), [])
    }

    func testAnUploadLeavesNothingInThePage() async throws {
        let page = makePage(), before = page.windowKeys()
        try await upload("#a", file("one.txt", "A", 300_000), page)
        XCTAssertEqual(page.windowKeys().subtracting(before), [])
        do {
            try await upload("#missing", file("two.txt", "B", 300_000), page)
            XCTFail("no such field")
        } catch SafariBrowserError.elementNotFound { }
        XCTAssertEqual(page.windowKeys().subtracting(before), [])
    }

    /// An upload that was killed cannot clean up; a later one removes what it left, as with every slot (#193).
    func testAnUploadRemovesABufferThatWasLeftBehind() async throws {
        // The page side of an upload that stops before its last step.
        let recorded = makePage()
        try await upload("#a", file("one.txt", "A", 300_000), recorded)
        let page = makePage()
        for script in recorded.javaScripts.dropLast() { _ = page.evaluate(script) }
        XCTAssertEqual(page.keys(withPrefix: "__sb").count, 1, "the buffer that was left")
        try await upload("#b", file("mid.txt", "C", 300_000), page)
        XCTAssertEqual(page.keys(withPrefix: "__sb").count, 1, "a buffer used less than ten minutes ago may belong to an upload that is still running")
        _ = page.evaluate("(function () { var now = Date.now; Date.now = function () { return now() + 700000; }; })()")
        try await upload("#a", file("two.txt", "B", 300_000), page)
        XCTAssertEqual(page.keys(withPrefix: "__sb"), [])
        XCTAssertEqual(held("#a", page), "two.txt 300000 B")
    }

    /// The script of a chunk, whatever the code around the data looks like.
    private static func isChunk(_ script: String) -> Bool { script.utf16.count > 50_000 }

    /// A chunk that did not reach the page (it went to another tab, say) answers nothing. The file is then not whole.
    func testAFileThatDidNotArriveWholeIsNotPutInTheField() async throws {
        let page = makePage()
        try await upload("#a", file("old.txt", "O", 10), page)
        var chunks = 0
        page.forced = { script in
            guard Self.isChunk(script) else { return nil }
            chunks += 1
            return chunks == 2 ? "" : nil
        }
        do {
            try await upload("#a", file("one.txt", "A", 300_000), page)
            XCTFail("reported success")
        } catch { XCTAssertTrue("\(error)".contains("only part of the file"), "\(error)") }
        XCTAssertEqual(held("#a", page), "old.txt 10 O", "the field keeps what it had")
        XCTAssertEqual(page.keys(withPrefix: "__sb"), [])
    }

    func testARoundTripThatFailsLeavesNoBuffer() async throws {
        let page = makePage(), file = try file("one.txt", "A", 300_000)
        let command = try UploadCommand.parse(["--js", "#a", file.path])
        let context = DaemonRequestContext(probe: { _ in .clear }, environment: [:])
        do {
            try await DaemonRequestContext.$current.withValue(context) {
                try await DaemonRequestContext.$appleScriptRunner.withValue({ script in
                    let answer = try page.respond(script)
                    if Self.isChunk(script) { throw SafariBrowserError.appleScriptFailed("lost") }
                    return answer
                }) { try await command.run() }
            }
            XCTFail("reported success")
        } catch { XCTAssertTrue("\(error)".contains("lost"), "\(error)") }
        XCTAssertEqual(page.keys(withPrefix: "__sb"), [])
    }

    /// The removal may wait in the daemon for longer than this command does. It is marked as owed to the page, so that
    /// the daemon runs it all the same; nothing else of the upload is.
    // spectra-scenario: file-upload / The upload fails after a part of the file reached the page / the removal waits in the daemon
    func testOnlyTheRemovalOfTheBufferIsOwedToThePage() async throws {
        final class Marks: @unchecked Sendable { private let lock = NSLock(); private var all: [(String, Bool)] = []
            var value: [(String, Bool)] { lock.withLock { all } }
            func add(_ script: String) { lock.withLock { all.append((script, DaemonRequestContext.isCleaningUp)) } } }
        // Then once more, with the last window closed by the time of the removal.
        for closed in [false, true] {
            let page = makePage(), file = try file("one.txt", "A", 300_000), marks = Marks()
            let command = try UploadCommand.parse(["--js", "#a", file.path])
            let context = DaemonRequestContext(probe: { _ in .clear }, environment: [:])
            do {
                try await DaemonRequestContext.$current.withValue(context) {
                    try await DaemonRequestContext.$appleScriptRunner.withValue({ script in
                        let failed = marks.value.contains { Self.isChunk($0.0) }
                        marks.add(script)
                        if closed, failed {
                            if script == SafariBridge.frontTabCountScript { return "0" }
                            throw SafariBrowserError.appleScriptFailed("Can’t get window 1. (-1719)")
                        }
                        let answer = try page.respond(script)
                        if Self.isChunk(script) { throw SafariBrowserError.appleScriptFailed("lost") }
                        return answer
                    }) { try await command.run() }
                }
                XCTFail("reported success")
            } catch { XCTAssertTrue("\(error)".contains("lost"), "\(error)") }
            XCTAssertEqual(page.keys(withPrefix: "__sb").isEmpty, !closed)
            let failed = try XCTUnwrap(marks.value.lastIndex { Self.isChunk($0.0) })
            XCTAssertEqual(marks.value[...failed].filter { $0.1 }.map(\.0), [], "the upload itself is not owed to the page")
            // Without a target the front window is asked for once, which belongs to the removal.
            let after = marks.value[(failed + 1)...]
            XCTAssertEqual(after.map(\.1), closed ? [true, true, false] : [true, true], "\(after)")
            XCTAssertEqual(after.first?.0, "tell application \"Safari\" to get id of window 1")
            XCTAssertTrue(after.dropFirst().first?.0.contains("delete window.__sbr_") == true, "\(after)")
            if closed { XCTAssertEqual(after.last?.0, SafariBridge.frontTabCountScript, "asked for the message") }
        }
    }

    /// A lookup before the removal can wait in the daemon for longer than this command does; the removal would then never
    /// be sent. It goes to the tab the upload ran in, whichever way that was named.
    // spectra-scenario: file-upload / The upload fails after a part of the file reached the page / a tab named by its address
    func testTheRemovalNeedsNoLookup() async throws {
        let file = try file("one.txt", "A", 300_000)
        let windows = FakeEnumeration.sourceForm([.titledTabs(id: 7, profile: "Work", urls: ["https://other.example/", "https://w1.example/form"], currentTab: 2)])
        for target in [["--url", "w1.example"], ["--url", "w1.example", "--first-match"], ["--url-exact", "https://w1.example/form"], ["--url-endswith", "/form"],
                       ["--url-regex", "w1.*form"], ["--url-regex", "w1.*form", "--profile", "Work"], ["--document", "2"], ["--window-id", "7"], ["--window-id", "7", "--tab-in-window", "2"]] {
            let page = makePage()
            page.url = "https://w1.example/form"
            final class Sent: @unchecked Sendable { private let lock = NSLock(); private var all: [String] = []
                var scripts: [String] { lock.withLock { all } }; func add(_ s: String) { lock.withLock { all.append(s) } } }
            let sent = Sent(), command = try UploadCommand.parse(["--js", "#a", file.path] + target)
            do {
                try await DaemonRequestContext.$current.withValue(DaemonRequestContext(probe: { _ in .clear }, environment: [:])) {
                    try await DaemonRequestContext.$appleScriptRunner.withValue({ script in
                        sent.add(script)
                        if script.contains("set windowCount to count of windows") { return windows }
                        guard script.contains("do JavaScript") else { return script.contains("id of") ? "7" : "https://w1.example/form" }
                        let answer = try page.respond(script)
                        if Self.isChunk(script) { throw SafariBrowserError.appleScriptFailed("lost") }
                        return answer
                    }) { try await command.run() }
                }
                XCTFail("reported success")
            } catch { XCTAssertTrue("\(error)".contains("lost"), "\(target): \(error)") }
            let after = sent.scripts.lastIndex(where: Self.isChunk).map { Array(sent.scripts[($0 + 1)...]) } ?? []
            XCTAssertEqual(after.count, 1, "\(target): \(after)")
            XCTAssertTrue(after.last?.contains("delete window.__sbr_") == true, "\(target)")
            let place = target == ["--window-id", "7"] ? "in document of window id 7" : "in tab 2 of window id 7"
            XCTAssertTrue(after.last?.contains(place) == true, "\(target): \(after)")
            XCTAssertEqual(page.keys(withPrefix: "__sb"), [], "\(target)")
        }
    }

    /// The tab moved to position 1 after the first script: the scripts after it found it there, and so does the removal.
    /// Then it closed: the removal finds nothing, and what is asked for the message is not owed to the page.
    // spectra-scenario: file-upload / The upload fails after a part of the file reached the page / the tab moved, or closed
    func testTheRemovalGoesToTheLastPlaceAndOnlyItIsOwed() async throws {
        final class Sent: @unchecked Sendable { private let lock = NSLock(); private var all: [(String, Bool)] = []
            var scripts: [(String, Bool)] { lock.withLock { all } }
            func add(_ s: String) { lock.withLock { all.append((s, DaemonRequestContext.isCleaningUp)) } } }
        let file = try file("one.txt", "A", 300_000), form = "https://w1.example/form", other = "https://other.example/"
        for (target, closes) in [(["--url", "w1.example"], false), (["--url", "w1.example"], true), (["--window-id", "7", "--tab-in-window", "2", "--pinned-from-window", "1"], true)] {
            let page = makePage(), sent = Sent(), command = try UploadCommand.parse(["--js", "#a", file.path] + target)
            page.url = form
            do {
                try await DaemonRequestContext.$current.withValue(DaemonRequestContext(probe: { _ in .clear }, environment: [:])) {
                    try await DaemonRequestContext.$appleScriptRunner.withValue({ script in
                        let ran = sent.scripts.filter { $0.0.contains("do JavaScript") }.count, failed = sent.scripts.filter { Self.isChunk($0.0) }.count >= 2
                        sent.add(script)
                        if script.contains("set windowCount to count of windows") {
                            return FakeEnumeration.sourceForm([.titledTabs(id: 7, profile: "Work", urls: closes && failed ? [other] : ran == 0 ? [other, form] : [form, other])])
                        }
                        guard script.contains("do JavaScript") else { return script.contains("id of") ? "7" : form }
                        if closes && failed { throw SafariBrowserError.appleScriptFailed("Can’t get tab. (-1728)") }
                        if target == ["--url", "w1.example"], ran > 0, script.contains("tab 2 of window id 7") { throw SafariBrowserError.appleScriptFailed("SB_TARGET_CHANGED") }
                        let answer = try page.respond(script)
                        if Self.isChunk(script), sent.scripts.filter({ Self.isChunk($0.0) }).count == 2 { throw SafariBrowserError.appleScriptFailed("lost") }
                        return answer
                    }) { try await command.run() }
                }
                XCTFail("reported success")
            } catch { XCTAssertTrue("\(error)".contains("lost"), "\(target): \(error)") }
            let owed = sent.scripts.filter(\.1).map(\.0)
            XCTAssertEqual(owed.count, 1, "\(target) \(closes): \(owed)")
            XCTAssertTrue(owed.allSatisfy { $0.contains("delete window.__sbr_") && $0.contains(target[0] == "--url" ? "tab 1 of window id 7" : "tab 2 of window id 7") }, "\(target): \(owed)")
            XCTAssertEqual(page.keys(withPrefix: "__sb").isEmpty, !closes)
            // The tab that closed: the windows are listed for the message, after the removal and not as something owed.
            let removal = try XCTUnwrap(sent.scripts.firstIndex { $0.1 }), after = sent.scripts[(removal + 1)...]
            XCTAssertEqual(after.filter { $0.0.contains("set windowCount to count of windows") }.map(\.1), closes ? [false] : [], "\(target) \(closes)")
        }
    }

    /// Three chunks of the same length: the first one runs twice and the second one is lost.
    // spectra-scenario: file-upload / A part of the file did not reach the page / The second chunk is lost and the first one runs twice
    func testAChunkThatRunsTwiceDoesNotStandInForAMissingOne() async throws {
        let page = makePage()
        var chunks = 0
        page.forced = { script in
            guard Self.isChunk(script) else { return nil }
            chunks += 1
            if chunks == 1 { _ = page.evaluate(script) }
            return chunks == 2 ? "" : nil
        }
        do {
            try await upload("#a", file("one.txt", "A", 450_000), page)
            XCTFail("reported success")
        } catch { XCTAssertTrue("\(error)".contains("only part of the file"), "\(error)") }
        XCTAssertEqual(held("#a", page), "nothing")
    }

    func testAPageThatWasReplacedIsSaidSo() async throws {
        let page = makePage()
        page.forced = { script in
            guard script.contains("DataTransfer") else { return nil }
            _ = page.evaluate("Object.keys(window).forEach(function (k) { if (k.indexOf('__sbr_') === 0) { delete window[k]; } }); __fields = {};")
            return nil
        }
        do {
            try await upload("#a", file("one.txt", "A", 300_000), page)
            XCTFail("reported success")
        } catch { XCTAssertTrue("\(error)".contains("is not in the page"), "\(error)") }
    }

    /// The middle one of three chunks is lost. The page has text of its length at that index of every array, and gave
    /// the array of this upload another property, so neither the length nor the number of keys tells.
    func testAnInheritedIndexDoesNotStandInForAMissingChunk() async throws {
        let page = makePage()
        _ = page.evaluate("Array.prototype[1] = Array(200001).join('B');")
        var chunks = 0
        page.forced = { script in
            guard Self.isChunk(script) else { return nil }
            chunks += 1
            if chunks == 3 { _ = page.evaluate("Object.keys(window).forEach(function (k) { if (k.indexOf('__sbr_') === 0) { window[k].chunks.more = 1; } })") }
            return chunks == 2 ? "" : nil
        }
        do {
            try await upload("#a", file("one.txt", "A", 450_000), page)
            XCTFail("reported success")
        } catch { XCTAssertTrue("\(error)".contains("only part of the file"), "\(error)") }
        XCTAssertEqual(held("#a", page), "nothing")
    }

    /// A lost chunk is what the user has to know, also when the field is gone too.
    func testALostChunkIsReportedBeforeAMissingField() async throws {
        let page = makePage()
        var chunks = 0
        page.forced = { script in
            guard Self.isChunk(script) else { return nil }
            chunks += 1
            return chunks == 1 ? "" : nil
        }
        do {
            try await upload("#missing", file("one.txt", "A", 300_000), page)
            XCTFail("reported success")
        } catch { XCTAssertTrue("\(error)".contains("only part of the file"), "\(error)") }
    }

    func testAnUploadThatDidNotStartSaysSo() async throws {
        let page = makePage()
        page.forced = { $0.contains("chunks: []") ? "" : nil }
        do {
            try await upload("#a", file("one.txt", "A", 300_000), page)
            XCTFail("reported success")
        } catch { XCTAssertTrue("\(error)".contains("did not answer when the upload started"), "\(error)") }
        XCTAssertFalse(page.javaScripts.contains(where: Self.isChunk), "nothing is sent after that")
    }

    /// A page that makes the slot permanent keeps an empty one, not the file.
    func testASlotThatCannotBeRemovedKeepsNoData() async throws {
        let page = makePage()
        page.forced = { script in
            if script.contains("DataTransfer") {
                _ = page.evaluate("Object.keys(window).forEach(function (k) { if (k.indexOf('__sbr_') === 0) { window.__kept = k; Object.defineProperty(window, k, { configurable: false }); } })")
            }
            return nil
        }
        try await upload("#a", file("one.txt", "A", 300_000), page)
        XCTAssertEqual(held("#a", page), "one.txt 300000 A")
        XCTAssertEqual(page.evaluate("'' + window[window.__kept].chunks.length"), "0")
    }
}
