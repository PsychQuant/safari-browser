import ArgumentParser
import Foundation
import XCTest
@testable import SafariBrowser

/// #233: what a command does after its target was resolved. The fake Safari (`ExecSharedTargetTests.Fake`)
/// has two windows of three tabs, `https://w1.example/1…3` (window id 101) and `https://w2.example/1…3` (102).
/// `afterEnumeration` runs once, right after the first listing was answered: the point between the resolution
/// and the read.
final class ResolvedReadGuardTests: XCTestCase, @unchecked Sendable {
    typealias FakeSafari = ExecSharedTargetTests.Fake

    private final class Once: @unchecked Sendable {
        private let lock = NSLock(); private var done = false
        func run(_ body: () -> Void) { if lock.withLock({ defer { done = true }; return !done }) { body() } }
    }

    private func drive<T>(_ fake: FakeSafari, afterEnumeration: @escaping @Sendable (FakeSafari) -> Void = { _ in },
                          _ body: () async throws -> T) async rethrows -> T {
        let once = Once()
        let context = DaemonRequestContext(probe: { _ in .clear }, environment: [:])
        return try await DaemonRequestContext.$current.withValue(context) {
            try await WindowDialogObservation.$provider.withValue({ WindowDialogObservation.unavailable(reason: "test") }) {
                try await DaemonRequestContext.$appleScriptRunner.withValue({ script in
                    let reply = try fake.respond(script)
                    if script.contains("set windowCount to count of windows") { once.run { afterEnumeration(fake) } }
                    if script.contains("return ' SB1:OK:'") { return " SB1:OK:2:ok\u{1e}" }
                    if script.contains("kind: 'inline_svg'") { return #"{"kind":"inline_svg","data":"<svg></svg>"}"# }
                    return reply
                }) { try await body() }
            }
        }
    }

    private func captured(_ stream: Int32, _ body: () async -> Void) async throws -> String {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("captured-\(UUID().uuidString)")
        let fd = open(url.path, O_CREAT | O_RDWR, S_IRUSR | S_IWUSR)
        guard fd >= 0 else { throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) }
        defer { close(fd); try? FileManager.default.removeItem(at: url) }
        fflush(nil)
        let saved = dup(stream)
        guard saved >= 0 else { throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) }
        defer { close(saved) }
        guard dup2(fd, stream) >= 0 else { throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) }
        await body()
        fflush(nil)
        guard dup2(saved, stream) >= 0 else { throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) }
        return try String(contentsOf: url, encoding: .utf8)
    }

    private func capturedStderr(_ body: () async -> Void) async throws -> String { try await captured(STDERR_FILENO, body) }

    /// The reads of page content the fake was asked for (not the listing, not a lone URL read).
    private func reads(_ fake: FakeSafari) -> [String] {
        fake.scripts.filter { $0.contains("text of ") || $0.contains("do JavaScript") }
    }

    // MARK: - get text without a selector

    // spectra-scenario: document-targeting / A resolved tab that navigates before get text reads it / each URL flag
    func testGetTextDoesNotReadAPageTheTabNavigatedTo() async throws {
        for flag in [["--url", "w1.example/2"], ["--url-exact", "https://w1.example/2"],
                     ["--url-endswith", "w1.example/2"], ["--url-regex", "w1\\.example/2$"]] {
            let fake = FakeSafari()
            let command = try GetText.parse(flag)
            let stdout = try await captured(STDOUT_FILENO) {
                do {
                    try await self.drive(fake, afterEnumeration: { $0.navigate(window: 1, tab: 2, to: "https://elsewhere.example/") }) {
                        try await command.run()
                    }
                    XCTFail("\(flag): the text of another page was read:\n\(fake.scripts.joined(separator: "\n---\n"))")
                } catch SafariBrowserError.targetTabChanged {
                } catch { XCTFail("\(flag): expected targetTabChanged, got \(error)") }
            }
            XCTAssertEqual(stdout, "", "\(flag): nothing is printed")
        }
    }

    func testGetTextFollowsTheTabWithinItsWindow() async throws {
        let fake = FakeSafari()
        let command = try GetText.parse(["--url", "w1.example/2"])
        try await drive(fake, afterEnumeration: { $0.close(window: 1, tab: 1) }) { try await command.run() }
        XCTAssertTrue(try XCTUnwrap(reads(fake).last).contains("tab 1 of window id 101"), "\(reads(fake))")
    }

    func testTheGuardAndTheTextReadAreOneScriptAndOtherTargetsAreUnchanged() async throws {
        let guarded = FakeSafari()
        _ = try await drive(guarded) { try await GetText.parse(["--url", "w1.example/2"]).run() }
        XCTAssertEqual(reads(guarded).count, 1, "no extra round trip:\n\(guarded.scripts.joined(separator: "\n---\n"))")
        let script = try XCTUnwrap(reads(guarded).first)
        let guardAt = try XCTUnwrap(script.range(of: "SB_TARGET_CHANGED")), readAt = try XCTUnwrap(script.range(of: "text of _t"))
        XCTAssertLessThan(guardAt.lowerBound, readAt.lowerBound)
        XCTAssertEqual(SafariBridge.propertyReadScript("text", docRef: "document of window id 101", checking: .windowID(101, tabInWindow: nil), visibility: false), """
            tell application "Safari"
                get text of document of window id 101
            end tell
            """)
    }

    // MARK: - --first-match on the retry

    // spectra-scenario: document-targeting / The first match navigates away before the read / each command
    func testTheRetryHonoursFirstMatchAndNamesTheTabItRead() async throws {
        let save = FileManager.default.temporaryDirectory.appendingPathComponent("guard-\(UUID().uuidString)").path
        defer { try? FileManager.default.removeItem(atPath: save) }
        let ambiguous = ["--url", "w1.example", "--first-match"]
        try await checkRetry([
            ("get text", true, { try await GetText.parse(ambiguous).run() }),
            ("get text SEL", true, { try await GetText.parse(["#sel"] + ambiguous).run() }),
            ("get html", true, { try await GetHTML.parse(["#sel"] + ambiguous).run() }),
            ("save-image", true, { try await SaveImageCommand.parse([save, "--element", "svg"] + ambiguous).run() }),
        ])
        XCTAssertEqual(try String(contentsOfFile: save, encoding: .utf8), "<svg></svg>")
    }

    // spectra-scenario: document-targeting / The cookie download does not follow the first match / several other matches
    func testTheCookieDownloadDoesNotFollowTheFirstMatch() async throws {
        try await checkRetry([("save-image --with-cookies", false, {
            try await SaveImageCommand.parse(["/nonexistent/x", "--element", "img", "--with-cookies", "--url", "w1.example", "--first-match"]).run()
        })])
    }

    /// Tab 1 navigates elsewhere between the lookup and the read. A command that `follows` succeeds in tab 2.
    private func checkRetry(_ commands: [(String, Bool, () async throws -> Void)]) async throws {
        for (label, follows, run) in commands {
            let fake = FakeSafari()
            let stderr = try await capturedStderr {
                do {
                    try await self.drive(fake, afterEnumeration: { $0.navigate(window: 1, tab: 1, to: "https://elsewhere.example/") }, run)
                    if !follows { XCTFail("\(label): must fail") }
                } catch SafariBrowserError.ambiguousWindowMatch {
                    if follows { XCTFail("\(label): the retry dropped --first-match") }
                } catch { XCTFail("\(label): \(error)") }
            }
            XCTAssertEqual(reads(fake).last?.contains("tab 2 of window id 101") ?? false, follows,
                           "\(label):\n\(fake.scripts.joined(separator: "\n---\n"))")
            // The second warning is printed once the read in tab 2 was answered.
            let first = stderr.range(of: "window 1 tab 1 (of 3 matches)"), second = stderr.range(of: "window 1 tab 2 (of 2 matches)")
            XCTAssertNotNil(first, "\(label): \(stderr)")
            XCTAssertEqual(second != nil, follows, "\(label): \(stderr)")
            if let first, let second { XCTAssertLessThan(first.lowerBound, second.lowerBound, label) }
        }
    }

    /// The tab the second lookup picked navigates as well, before it is read: the command fails, and no
    /// warning names a tab that was not read.
    // spectra-scenario: document-targeting / The second choice navigates away too / get text and get value
    func testNoSecondWarningWhenTheSecondReadFails() async throws {
        for run in [{ try await GetText.parse(["--url", "w1.example", "--first-match"]).run() },
                    { try await GetValue.parse(["#f", "--url", "w1.example", "--first-match"]).run() }] as [@Sendable () async throws -> Void] {
            let fake = FakeSafari()
            let context = DaemonRequestContext(probe: { _ in .clear }, environment: [:])
            let stderr = try await capturedStderr {
                do {
                    try await DaemonRequestContext.$current.withValue(context) {
                        try await WindowDialogObservation.$provider.withValue({ WindowDialogObservation.unavailable(reason: "test") }) {
                            try await DaemonRequestContext.$appleScriptRunner.withValue({ script in
                                let reply = try fake.respond(script)
                                if script.contains("set windowCount to count of windows") {
                                    fake.navigate(window: 1, tab: fake.enumerations, to: "https://elsewhere.example/")
                                }
                                return reply
                            }) { try await run() }
                        }
                    }
                    XCTFail("must fail")
                } catch SafariBrowserError.targetTabChanged {} catch { XCTFail("\(error)") }
            }
            XCTAssertEqual(fake.enumerations, 2)
            XCTAssertEqual(stderr.components(separatedBy: "--first-match resolved").count - 1, 1, stderr)
        }
    }

    /// Every command that passes the flag to the JavaScript reads prints the second warning, not only the three above.
    // spectra-scenario: document-targeting / The first match navigates away before the read / get value
    func testGetValueNamesTheTabItReadOnTheRetry() async throws {
        let fake = FakeSafari()
        let stderr = try await capturedStderr {
            do {
                try await self.drive(fake, afterEnumeration: { $0.navigate(window: 1, tab: 1, to: "https://elsewhere.example/") }) {
                    try await GetValue.parse(["#f", "--url", "w1.example", "--first-match"]).run()
                }
            } catch { XCTFail("\(error)") }
        }
        let first = try XCTUnwrap(stderr.range(of: "window 1 tab 1 (of 3 matches)"), stderr)
        let second = try XCTUnwrap(stderr.range(of: "window 1 tab 2 (of 2 matches)"), stderr)
        XCTAssertLessThan(first.lowerBound, second.lowerBound)
        XCTAssertTrue(try XCTUnwrap(reads(fake).last).contains("tab 2 of window id 101"))
    }

    /// An empty text of the second tab is a dialog's doing: the command fails, so no warning says that tab was read.
    func testNoSecondWarningWhenADialogHoldsTheSecondTab() async throws {
        final class Held: @unchecked Sendable { var tab2 = false }
        let fake = FakeSafari(), held = Held()
        let dialog = BlockingDialogState.present(.init(message: "Leave?", buttons: ["Stay"]))
        let context = DaemonRequestContext(probe: { _ in held.tab2 ? dialog : .clear }, environment: [:])
        let stderr = try await capturedStderr {
            do {
                try await DaemonRequestContext.$current.withValue(context) {
                    try await WindowDialogObservation.$provider.withValue({ WindowDialogObservation.unavailable(reason: "test") }) {
                        try await DaemonRequestContext.$appleScriptRunner.withValue({ script in
                            let reply = try fake.respond(script)
                            if fake.enumerations == 1 { fake.navigate(window: 1, tab: 1, to: "https://elsewhere.example/") }
                            if script.contains("text of"), script.contains("tab 2 of window id 101") { held.tab2 = true; return "" }
                            return reply
                        }) { try await GetText.parse(["--url", "w1.example", "--first-match"]).run() }
                    }
                }
                XCTFail("must fail")
            } catch { XCTAssertTrue(held.tab2, "\(error)") }
        }
        XCTAssertEqual(stderr.components(separatedBy: "--first-match resolved").count - 1, 1, stderr)
    }

    /// The Referer and the User-Agent come with the element, from the page it was found in: asking for them
    /// afterwards could reach another tab, or none.
    // spectra-scenario: save-image / The tab is known before the element is read / --first-match
    func testTheDownloadIsMadeForThePageTheElementWasReadFrom() async throws {
        let fake = FakeSafari()
        let context = DaemonRequestContext(probe: { _ in .clear }, environment: [:])
        do {
            try await DaemonRequestContext.$current.withValue(context) {
                try await DaemonRequestContext.$appleScriptRunner.withValue({ script in
                    let reply = try fake.respond(script)
                    if fake.enumerations == 1 { fake.navigate(window: 1, tab: 1, to: "https://elsewhere.example/") }
                    if script.contains("kind: 'url'") { return #"{"kind":"url","src":"http://127.0.0.1:1/x.png","page":"https://w1.example/2","agent":"UA"}"# }
                    return reply
                }) { try await SaveImageCommand.parse(["/nonexistent/x", "--element", "img", "--url", "w1.example", "--first-match"]).run() }
            }
            XCTFail("nothing listens there")
        } catch {}
        XCTAssertEqual(fake.enumerations, 2, "initial resolution and one real retry only")
        XCTAssertTrue(try XCTUnwrap(fake.scripts.last).contains("kind: 'url'"), "the page is not asked again:\n\(fake.scripts.last ?? "")")
    }

    /// `--show-url` in the command itself: the whole address after a download that failed, and nothing about the
    /// address when the download worked and the file cannot be written (#229).
    func testShowURLIsAboutTheDownloadOnly() async throws {
        let server = try OneRequestServer()
        for (port, flag, said) in [(1, true, true), (1, false, false), (Int(server.port), true, false)] {
            let address = "http://127.0.0.1:\(port)/x.png?sig=MARKER", fake = FakeSafari()
            var failure: Error?
            async let request = port == 1 ? "" : server.request()
            let stderr = try await capturedStderr {
                do {
                    try await DaemonRequestContext.$current.withValue(DaemonRequestContext(probe: { _ in .clear }, environment: [:])) {
                        try await DaemonRequestContext.$appleScriptRunner.withValue({ script in
                            script.contains("kind: 'url'") ? "{\"kind\":\"url\",\"src\":\"\(address)\",\"page\":\"\",\"agent\":\"\"}" : try fake.respond(script)
                        }) { try await SaveImageCommand.parse(["/nonexistent/x", "--element", "img", "--window-id", "101"] + (flag ? ["--show-url"] : [])).run() }
                    }
                } catch { failure = error }
            }
            XCTAssertEqual(stderr.contains("the address that failed: \(address)\n"), said, stderr)
            XCTAssertEqual(stderr.contains("MARKER"), said, stderr)
            XCTAssertFalse("\(try XCTUnwrap(failure))".contains("MARKER"), "\(failure!)")
            if port == 1 { guard case SafariBrowserError.downloadFailed? = failure else { return XCTFail("\(failure!)") } } else {
                XCTAssertEqual((failure! as NSError).domain, NSCocoaErrorDomain, "the file, not the download: \(failure!)")
            }
            _ = await request
        }
    }

    /// The headers a server gets, from a page whose own script says which page it is.
    func testTheCommandSendsTheRefererAndTheAgentOfThePage() async throws {
        let server = try OneRequestServer(), page = FakePage(), fake = FakeSafari()
        _ = page.evaluate("""
            var document = { URL: 'http://shop.example/p?q=1#x', querySelectorAll: function() { return [{ tagName: 'IMG', src: 'http://127.0.0.1:\(server.port)/x.png', currentSrc: '', getAttribute: function(n) { return n === 'src' ? 'x.png' : null; } }]; } };
            var navigator = { userAgent: 'Page UA/1' };
            """)
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("image-\(UUID().uuidString)").path
        defer { try? FileManager.default.removeItem(atPath: file) }
        async let request = server.request()
        try await DaemonRequestContext.$current.withValue(DaemonRequestContext(probe: { _ in .clear }, environment: [:])) {
            try await DaemonRequestContext.$appleScriptRunner.withValue({ try $0.contains("do JavaScript") ? page.respond($0) : fake.respond($0) }) {
                try await SaveImageCommand.parse([file, "--element", "img", "--window-id", "101"]).run()
            }
        }
        let lines = await request.components(separatedBy: "\r\n")
        XCTAssertTrue(lines.contains("Referer: http://shop.example/"), "\(lines)")
        XCTAssertTrue(lines.contains("User-Agent: Page UA/1"), "\(lines)")
        XCTAssertEqual(try String(contentsOfFile: file, encoding: .utf8), "png")
    }

    /// Answers one request on this machine with the three bytes `png`, and keeps what was asked.
    private final class OneRequestServer: Sendable {
        let port: UInt16
        private let socket: Int32
        init() throws {
            let socket = Darwin.socket(AF_INET, SOCK_STREAM, 0)
            self.socket = socket
            var address = sockaddr_in()
            address.sin_family = sa_family_t(AF_INET)
            address.sin_addr.s_addr = inet_addr("127.0.0.1")
            var size = socklen_t(MemoryLayout<sockaddr_in>.size)
            let bound = withUnsafeMutablePointer(to: &address) { pointer in
                pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.bind(socket, $0, size) == 0 && listen(socket, 1) == 0 && getsockname(socket, $0, &size) == 0 }
            }
            guard bound else { throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) }
            port = UInt16(bigEndian: address.sin_port)
        }
        deinit { close(socket) }
        func request() async -> String {
            await withCheckedContinuation { done in
                Thread.detachNewThread { [self] in
                    // Nobody asks: the test fails instead of waiting.
                    var waiting = pollfd(fd: socket, events: Int16(POLLIN), revents: 0)
                    guard poll(&waiting, 1, 30_000) > 0 else { return done.resume(returning: "") }
                    let client = accept(socket, nil, nil)
                    var asked = Data(), buffer = [UInt8](repeating: 0, count: 4096)
                    while asked.range(of: Data("\r\n\r\n".utf8)) == nil {
                        let count = read(client, &buffer, buffer.count)
                        guard count > 0 else { break }
                        asked.append(contentsOf: buffer[..<count])
                    }
                    let answer = "HTTP/1.1 200 OK\r\nContent-Type: image/png\r\nContent-Length: 3\r\nConnection: close\r\n\r\npng"
                    _ = answer.withCString { write(client, $0, strlen($0)) }
                    close(client)
                    done.resume(returning: String(decoding: asked, as: UTF8.self))
                }
            }
        }
    }

    /// Tab 1 leaves the pattern before the read `leaves` accepts; tabs 2 and 3 still match. Tab 2 holds a text that
    /// a plain read answers with nothing, as an over-long one does. What was printed, the warnings, and the scripts.
    private func readInParts(_ run: @escaping () async throws -> Void, leaves: @escaping @Sendable (String) -> Bool) async throws -> (stdout: String, stderr: String, fake: FakeSafari) {
        let fake = FakeSafari(), page = FakePage(), left = Once()
        page.maxAnswerUnits = 262_144 + 200 // one chunk and what is said about it
        page.setDocument(innerText: Self.long)
        _ = page.evaluate("document.querySelector = function() { return { textContent: document.body.innerText, innerHTML: document.body.innerText, value: document.body.innerText }; }")
        let context = DaemonRequestContext(probe: { _ in .clear }, environment: [:])
        var stdout = ""
        let stderr = try await capturedStderr {
            do {
                stdout = try await self.captured(STDOUT_FILENO) {
                    do {
                        try await DaemonRequestContext.$current.withValue(context) {
                            try await WindowDialogObservation.$provider.withValue({ WindowDialogObservation.unavailable(reason: "test") }) {
                                try await DaemonRequestContext.$appleScriptRunner.withValue({ script in
                                    if leaves(script) { left.run { fake.navigate(window: 1, tab: 1, to: "https://elsewhere.example/") } }
                                    let reply = try fake.respond(script)
                                    if script.contains("get text of") { return "" }
                                    guard script.contains("do JavaScript") else { return reply }
                                    return try script.contains("tab 2 of window id 101") ? page.respond(script) : ""
                                }) { try await run() }
                            }
                        }
                    } catch { XCTFail("\(error)") }
                }
            } catch { XCTFail("\(error)") }
        }
        return (stdout, stderr, fake)
    }
    private static let long = String(repeating: "0123456789", count: 30_000)

    /// The tab changes at the first read, or only when the text is read in parts: every later read goes to the tab
    /// that answered, and it is named once.
    // spectra-scenario: document-targeting / The first match navigates away before the read / a long text
    func testATextReadInPartsNamesTheOtherTabOnce() async throws {
        let target = ["--url", "w1.example", "--first-match"]
        let any: @Sendable (String) -> Bool = { $0.contains("get text of") || $0.contains("do JavaScript") }
        let parts: @Sendable (String) -> Bool = { $0.contains("do JavaScript") }
        for (label, leaves, run) in [("get text", any, { try await GetText.parse(target).run() }), ("get text, later", parts, { try await GetText.parse(target).run() }),
                                     ("get text SEL", any, { try await GetText.parse(["#big"] + target).run() }),
                                     ("get html", any, { try await GetHTML.parse(["#big"] + target).run() }),
                                     ("get value", any, { try await GetValue.parse(["#big"] + target).run() }),
                                     ("js --large", parts, { try await JSCommand.parse(["--large", "document.body.innerText"] + target).run() })]
            as [(String, @Sendable (String) -> Bool, () async throws -> Void)] {
            let got = try await readInParts(run, leaves: leaves)
            XCTAssertTrue(got.stdout == Self.long + "\n", "\(label): \(got.stdout.count) characters printed")
            XCTAssertEqual(got.stderr.components(separatedBy: "--first-match resolved").count - 1, 2, "\(label): \(got.stderr)")
            XCTAssertNotNil(got.stderr.range(of: "window 1 tab 2 (of 2 matches)"), "\(label): \(got.stderr)")
            XCTAssertEqual(got.fake.enumerations, 2, "\(label): looked up once more, not for every part")
        }
    }

    /// Tab 1 leaves before the slot is made, so the code runs in tab 2 and reloads it: the same address before and
    /// after. The address tab 1 went to is not one the code navigated to.
    func testAReloadOfTheOtherTabIsNotReportedAsANavigation() async throws {
        let fake = FakeSafari(), page = FakePage(), left = Once()
        let context = DaemonRequestContext(probe: { _ in .clear }, environment: [:])
        let stderr = try await capturedStderr {
            do {
                try await DaemonRequestContext.$current.withValue(context) {
                    try await DaemonRequestContext.$appleScriptRunner.withValue({ script in
                        if script.contains("do JavaScript") { left.run { fake.navigate(window: 1, tab: 1, to: "https://elsewhere.example/") } }
                        let reply = try fake.respond(script)
                        return try script.contains("do JavaScript") ? page.respond(script) : reply
                    }) { try await JSCommand.parse(["--large", "__reload()", "--url", "w1.example", "--first-match"]).run() }
                }
                XCTFail("the page was replaced, and its address did not change")
            } catch SafariBrowserError.appleScriptFailed(let message) {
                XCTAssertTrue(message.contains("the page was replaced while the command ran"), message)
            } catch { XCTFail("\(error)") }
        }
        XCTAssertFalse(stderr.contains("the code navigated the page"), stderr)
    }

    /// Two tabs that match, each a page of its own that runs what it is sent. Tab 1 leaves the pattern just before
    /// JavaScript number `leaves` is sent (0: it stays).
    private func inTwoPages(_ args: [String], leaves: Int, _ first: FakePage, _ second: FakePage) async throws -> (error: Error?, stderr: String, fake: FakeSafari) {
        final class Sent: @unchecked Sendable { var count = 0; var error: Error? }
        let fake = FakeSafari(), sent = Sent()
        first.url = "https://w1.example/1"; second.url = "https://w1.example/2"
        let context = DaemonRequestContext(probe: { _ in .clear }, environment: [:])
        let stderr = try await capturedStderr {
            do {
                try await DaemonRequestContext.$current.withValue(context) {
                    try await WindowDialogObservation.$provider.withValue({ WindowDialogObservation.unavailable(reason: "test") }) {
                        try await DaemonRequestContext.$appleScriptRunner.withValue({ script in
                            guard script.contains("do JavaScript") else { return try fake.respond(script) }
                            sent.count += 1
                            if sent.count == leaves { fake.navigate(window: 1, tab: 1, to: "https://elsewhere.example/") }
                            _ = try fake.respond(script)
                            return try (script.contains("tab 2 of window id 101") ? second : first).respond(script)
                        }) {
                            let target = ["--url", "w1.example", "--first-match"]
                            switch args[0] {
                            case "js": try await JSCommand.parse(Array(args.dropFirst()) + target).run()
                            case "text": try await GetText.parse(Array(args.dropFirst()) + target).run()
                            case "html": try await GetHTML.parse(Array(args.dropFirst()) + target).run()
                            case "find": try await FindCommand.parse(Array(args.dropFirst()) + target).run()
                            default: try await SnapshotCommand.parse(Array(args.dropFirst()) + target).run()
                            }
                        }
                    }
                }
            } catch { sent.error = error }
        }
        return (sent.error, stderr, fake)
    }

    private func assertNamedOnce(_ got: (error: Error?, stderr: String, fake: FakeSafari), _ label: String, line: UInt = #line) {
        XCTAssertEqual(got.fake.enumerations, 2, "\(label): looked up once more", line: line)
        XCTAssertEqual(got.stderr.components(separatedBy: "--first-match resolved").count - 1, 2, "\(label): \(got.stderr)", line: line)
    }

    /// Tab 1 leaves before the length is asked for, and tab 2, where the read goes on, has no such element.
    func testALongElementThatTheOtherTabDoesNotHaveIsNotAnEmptyOne() async throws {
        for command in ["text", "html"] {
            for leaves in [2, 3] {
                let first = FakePage(), second = FakePage()
                first.maxAnswerUnits = 262_144 + 200
                first.setDocument(innerText: Self.long)
                _ = first.evaluate("document.querySelector = function() { return { textContent: document.body.innerText, innerHTML: document.body.innerText }; }")
                second.setDocument(innerText: "")
                _ = second.evaluate("document.querySelector = function() { return null; }")
                var got: (error: Error?, stderr: String, fake: FakeSafari)?
                let stdout = try await captured(STDOUT_FILENO) { got = try? await self.inTwoPages([command, "#big"], leaves: leaves, first, second) }
                guard case .elementNotFound("#big")? = try XCTUnwrap(got).error as? SafariBrowserError else { XCTFail("\(command) \(leaves): \(String(describing: got?.error))"); continue }
                XCTAssertEqual(stdout, "", "\(command) \(leaves)")
            }
        }
    }

    /// The first answer, too long to come at once, was tab 1's. Tab 1 leaves before its length is asked for, or before
    /// the text is stored to be read in parts; tabs 2 and 3 still match, so without the flag the command would fail.
    func testTheLaterReadsOfALongElementHonourFirstMatch() async throws {
        for command in ["text", "html"] {
            for leaves in [2, 3] {
                func page(_ text: String) -> FakePage {
                    let page = FakePage()
                    page.maxAnswerUnits = 262_144 + 200
                    page.setDocument(innerText: text)
                    _ = page.evaluate("document.querySelector = function() { return { textContent: document.body.innerText, innerHTML: document.body.innerText }; }")
                    return page
                }
                let first = page(String(repeating: "a", count: 300_000)), second = page(Self.long)
                var got: (error: Error?, stderr: String, fake: FakeSafari)?
                let stdout = try await captured(STDOUT_FILENO) { got = try? await self.inTwoPages([command, "#big"], leaves: leaves, first, second) }
                let result = try XCTUnwrap(got)
                XCTAssertNil(result.error, "\(command) \(leaves)")
                XCTAssertTrue(stdout == Self.long + "\n", "\(command) \(leaves): \(stdout.count) characters printed")
                assertNamedOnce(result, "\(command) \(leaves)")
            }
        }
    }

    /// The slot was made in tab 1, and tab 1 leaves before the code is sent: the code and all that is read about it
    /// are tab 2's, and the address of tab 1 says nothing about a navigation of tab 2.
    // spectra-scenario: document-targeting / The first match navigates away before the read / js --large, before the code is sent
    func testWhatJSReadsAfterTheCodeIsInTheTabItRanIn() async throws {
        for (code, message) in [("''", nil), ("'abc'", nil), ("(function(){ throw new Error('boom') })()", "boom"),
                                ("__reload()", "the page was replaced while the command ran")] as [(String, String?)] {
            let got = try await inTwoPages(["js", "--large", code], leaves: 2, FakePage(), FakePage())
            XCTAssertEqual(got.error == nil, message == nil, "\(code): \(String(describing: got.error))")
            if let message { XCTAssertTrue("\(String(describing: got.error))".contains(message), "\(code): \(String(describing: got.error))") }
            XCTAssertFalse(got.stderr.contains("the code navigated the page"), "\(code): \(got.stderr)")
            assertNamedOnce(got, code)
        }
        // Without --large, nothing ran in either tab.
        let plain = try await inTwoPages(["js", "var ("], leaves: 1, FakePage(), FakePage())
        XCTAssertTrue("\(String(describing: plain.error))".contains("syntax error"), "\(String(describing: plain.error))")
        XCTAssertFalse(plain.stderr.contains("the code navigated the page"), plain.stderr)
        assertNamedOnce(plain, "js")
        // The first form went to tab 1 and the second to tab 2, whose address is not the one that was read.
        let between = try await inTwoPages(["js", "var ("], leaves: 2, FakePage(), FakePage())
        XCTAssertTrue("\(String(describing: between.error))".contains("syntax error"), "\(String(describing: between.error))")
        XCTAssertFalse(between.stderr.contains("the code navigated the page"), between.stderr)
    }

    /// Every step of an upload looks the tab up again when it left the pattern; what is found is named once.
    func testAnUploadNamesTheOtherTabOnce() async throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try Data(repeating: 7, count: 500_000).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        final class Sent: @unchecked Sendable { var count = 0 }
        let fake = FakeSafari(), page = FakePage(), sent = Sent()
        page.url = "https://w1.example/2"
        _ = page.evaluate("window.location = { href: 'https://w1.example/2' }")
        page.beforeRun = { _ in fake.navigate(window: 1, tab: 1, to: "https://elsewhere.example/") }   // after the first step
        let stderr = try await capturedStderr {
            let context = DaemonRequestContext(probe: { _ in .clear }, environment: [:])
            await DaemonRequestContext.$current.withValue(context) {
                await DaemonRequestContext.$appleScriptRunner.withValue({ script in
                    let answer = try fake.respond(script)
                    guard script.contains("do JavaScript") else { return answer }
                    sent.count += 1
                    return try page.respond(script)
                }) { try? await UploadCommand.parse(["--js", "input", file.path, "--url", "w1.example", "--first-match"]).run() }
            }
        }
        XCTAssertGreaterThan(sent.count, 3)
        XCTAssertEqual(stderr.components(separatedBy: "to window 1 tab 2 (of").count - 1, 1, stderr)
    }

    /// The code itself takes tab 1 out of the pattern, while tab 2 still matches (or none does). It ran, so that is a
    /// navigation, and tab 2, where nothing ran, is not named.
    // spectra-scenario: document-targeting / The code of js navigates its own tab / with and without another match
    func testACodeThatNavigatesItsTabIsNotTakenForOneThatMayNotHaveRun() async throws {
        final class Tabs: @unchecked Sendable { var gone = false }
        for (args, others) in [(["--large"], true), (["--large"], false), ([], true), ([], false)] {
            let fake = FakeSafari(), first = FakePage(), second = FakePage(), tabs = Tabs()
            if !others { [2, 3].forEach { fake.navigate(window: 1, tab: $0, to: "https://other.example/") } }
            let context = DaemonRequestContext(probe: { _ in .clear }, environment: [:])
            let stderr = try await capturedStderr {
                do {
                    try await DaemonRequestContext.$current.withValue(context) {
                        try await DaemonRequestContext.$appleScriptRunner.withValue({ script in
                            _ = try fake.respond(script)
                            guard script.contains("do JavaScript") else { return try fake.respond(script) }
                            let reply = try (script.contains("tab 1 of window id 101") ? first : second).respond(script)
                            if script.contains("__goAway"), !tabs.gone {
                                tabs.gone = true
                                first.replaceDocument()
                                fake.navigate(window: 1, tab: 1, to: "https://elsewhere.example/home")
                                // The address was read before the code ran; the answer of the code is lost.
                                return script.contains("(character id 29) & _r") ? "https://w1.example/1\u{1D}" : ""
                            }
                            return reply
                        }) { try await JSCommand.parse(args + ["(window.__goAway = 1)", "--url", "w1.example", "--first-match"]).run() }
                    }
                } catch { XCTFail("\(args) \(others): \(error)") }
            }
            XCTAssertTrue(tabs.gone)
            XCTAssertTrue(stderr.contains("the code navigated the page (now at https://elsewhere.example/home)"), "\(args) \(others): \(stderr)")
            XCTAssertFalse(stderr.contains("window 1 tab 2 (of"), "\(args) \(others): \(stderr)")
        }
    }

    /// As above, but two tabs that match were opened meanwhile, so that the second lookup is ambiguous.
    // spectra-scenario: document-targeting / The code of js navigates its own tab / two more tabs that match
    // spectra-scenario: document-targeting / The code of js navigates its own tab / two more tabs that match, without --large
    func testANavigationIsReportedAlsoWhenTheSecondLookupIsAmbiguous() async throws {
        final class Tab: @unchecked Sendable { var gone = false }
        for args in [["--large"], []] {
            let fake = FakeSafari(), page = FakePage(), tab = Tab(), context = DaemonRequestContext(probe: { _ in .clear }, environment: [:])
            page.url = "https://w1.example/1"
            [2, 3].forEach { fake.navigate(window: 1, tab: $0, to: "https://other.example/") }
            var failure: Error?
            let stderr = try await capturedStderr {
                do {
                    try await DaemonRequestContext.$current.withValue(context) {
                        try await DaemonRequestContext.$appleScriptRunner.withValue({ script in
                            let answer = try fake.respond(script)
                            guard script.contains("do JavaScript") else { return answer }
                            let reply = try page.respond(script)
                            if script.contains("__goAway"), !tab.gone {
                                tab.gone = true
                                page.replaceDocument()
                                fake.navigate(window: 1, tab: 1, to: "https://elsewhere.example/home")
                                [8, 9].forEach { fake.openTab(window: 1, "https://w1.example/\($0)") }
                            }
                            return reply
                        }) { try await JSCommand.parse(args + ["(window.__goAway = 1, 'x'.repeat(300000))", "--url", "w1.example"]).run() }
                    }
                } catch { failure = error }
            }
            XCTAssertTrue(tab.gone)
            XCTAssertNil(failure, "\(args)")
            XCTAssertTrue(stderr.contains("the code navigated the page (now at https://elsewhere.example/home)"), "\(args): \(stderr)")
        }
    }

    /// Tab 1 leaves before `tab unmark` reaches it: tab 2 loses its marker if it has one, and never gets another title.
    // spectra-scenario: document-targeting / The first match navigates away before the read / tab unmark
    func testUnmarkNeverGivesATabTheTitleOfAnother() async throws {
        for (leaves, title, left) in [(true, "second", "second"), (true, "\\u200bsecond\\u200b", "second"), (false, "\\u200bsecond\\u200b", "\u{200B}second\u{200B}")] {
            final class Sent: @unchecked Sendable { var count = 0 }
            let fake = FakeSafari(), first = FakePage(), second = FakePage(), sent = Sent()
            _ = first.evaluate("var document = { title: '\\u200bfirst\\u200b' }"); _ = second.evaluate("var document = { title: '\(title)' }")
            let context = DaemonRequestContext(probe: { _ in .clear }, environment: [:])
            let stderr = try await capturedStderr {
                do { try await DaemonRequestContext.$current.withValue(context) {
                    try await DaemonRequestContext.$appleScriptRunner.withValue({ script in
                        guard script.contains("do JavaScript") else { return try fake.respond(script) }
                        sent.count += 1
                        if sent.count == 1, leaves { fake.navigate(window: 1, tab: 1, to: "https://elsewhere.example/") }
                        _ = try fake.respond(script)
                        return try (script.contains("tab 2 of window id 101") ? second : first).respond(script)
                    }) { try await TabUnmarkCommand.parse(["--url", "w1.example", "--first-match"]).run() }
                } } catch { XCTFail("\(error)") }
            }
            XCTAssertEqual(sent.count, leaves ? 2 : 1, "the title is read and written in one step")
            XCTAssertEqual(second.evaluate("document.title"), left)
            XCTAssertEqual(first.evaluate("document.title"), leaves ? "\u{200B}first\u{200B}" : "first")
            XCTAssertEqual(stderr.contains("window 1 tab 2 (of 2 matches)"), leaves, stderr)
        }
    }

    /// A title that has only one of the two marks, or is one mark, is not a marked one.
    func testUnmarkLeavesATitleThatIsNotMarked() async throws {
        for title in ["", "\\u200b", "\\u200bx", "x\\u200b", "x"] {
            let fake = FakeSafari(), page = FakePage()
            _ = page.evaluate("var writes = 0, now = '\(title)', document = { get title() { return now; }, set title(t) { writes++; now = t; } }")
            try await drive(fake) {
                try await DaemonRequestContext.$appleScriptRunner.withValue({ try $0.contains("do JavaScript") ? page.respond($0) : fake.respond($0) }) {
                    try await TabUnmarkCommand.parse(["--url", "w1.example/2"]).run()
                }
            }
            XCTAssertEqual(page.evaluate("'' + writes"), "0", title)
        }
    }

    /// A script that goes through `osascript` arrives with its characters decomposed; the title in the page is composed
    /// when a daemon wrote the marker.
    // spectra-scenario: document-targeting / The first match navigates away before the read / tab unmark, composed characters
    func testUnmarkFindsATitleWhoseCharactersAreComposed() async throws {
        let fake = FakeSafari(), page = FakePage()
        let title = "\u{304c}\u{e9}"   // composed; two code points
        _ = page.evaluate("var document = { title: '\\u200b\\u304c\\u00e9\\u200b' }")
        try await DaemonRequestContext.$current.withValue(DaemonRequestContext(probe: { _ in .clear }, environment: [:])) {
            try await DaemonRequestContext.$appleScriptRunner.withValue({ script in
                guard script.contains("do JavaScript") else { return try fake.respond(script) }
                return try page.respond(script.decomposedStringWithCanonicalMapping)
            }) { try await TabUnmarkCommand.parse(["--url", "w1.example/2"]).run() }
        }
        let left = try XCTUnwrap(page.evaluate("document.title"))
        XCTAssertFalse(MarkerConstants.hasMarker(title: left), left.debugDescription)
        XCTAssertEqual(left, title)   // Swift compares composed and decomposed text as equal
    }

    /// The code ran in tab 2, and the page of tab 2 is replaced after the length was read. That tab 1 left, before the
    /// code was sent, is no navigation of the code.
    func testATransferThatBreaksInTheOtherTabIsNoNavigationOfTheFirst() async throws {
        final class Replaced: @unchecked Sendable { var done = false }
        let second = FakePage(), replaced = Replaced()
        second.beforeRun = { script in
            guard script.contains("t.substring(a, e)"), !replaced.done else { return }
            replaced.done = true; second.replaceDocument()
        }
        let got = try await inTwoPages(["js", "--large", "'x'.repeat(300000)"], leaves: 2, FakePage(), second)
        XCTAssertTrue(replaced.done)
        XCTAssertNotNil(got.error)
        XCTAssertFalse(got.stderr.contains("the code navigated the page"), got.stderr)
    }

    /// The page is left before the result is recorded, or between its length and its first part. A tab that was opened
    /// meanwhile, by the code for one, does not matter; when another tab went somewhere too, this one cannot be told
    /// from it any more.
    // spectra-scenario: js-execution / The page was left / other tabs, between the length and the first part
    // spectra-scenario: js-execution / The page is replaced by a navigation / other tabs, before the code has answered
    func testANavigationIsReportedAsLongAsTheOtherTabsAreStillThere() async throws {
        final class Left: @unchecked Sendable { var gone = false }
        for (point, lost) in [("__goAway", true), ("t.substring(a, e)", false)] {
            for opened in [true, false] {
                let fake = FakeSafari(), page = FakePage(), left = Left(), context = DaemonRequestContext(probe: { _ in .clear }, environment: [:])
                var failure: Error?
                let stderr = try await capturedStderr {
                    do {
                        try await DaemonRequestContext.$current.withValue(context) {
                            try await DaemonRequestContext.$appleScriptRunner.withValue({ script in
                                let answer = try fake.respond(script)
                                guard script.contains("do JavaScript") else { return answer }
                                guard script.contains(point), !left.gone else { return try page.respond(script) }
                                left.gone = true
                                if lost { _ = try page.respond(script) }
                                page.replaceDocument()
                                fake.navigate(window: 1, tab: 1, to: "https://elsewhere.example/home")
                                if opened { fake.openTab(window: 1, "https://opened.example/") }
                                else { fake.navigate(window: 1, tab: 3, to: "https://other.example/") }
                                return lost ? "" : try page.respond(script)
                            }) { try await JSCommand.parse(["--large", "(window.__goAway = 1, 'x'.repeat(300000))", "--window", "1", "--tab-in-window", "1"]).run() }
                        }
                    } catch { failure = error }
                }
                let label = "\(point), a tab \(opened ? "opened" : "navigated"): \(String(describing: failure)) \(stderr)"
                XCTAssertTrue(left.gone, label)
                XCTAssertEqual(failure == nil, opened, label)
                XCTAssertEqual(stderr.contains("the code navigated the page (now at https://elsewhere.example/home)"), opened, label)
            }
        }
    }

    /// The tab is closed, or moved, while the result is read: another tab is in its place then, and what that one shows
    /// is no navigation of the code. That holds whether the other one matches or not.
    // spectra-scenario: document-targeting / The tab of js --large goes away while its result is read / closed and moved
    func testATabThatIsClosedWhileItsResultIsReadIsNoNavigation() async throws {
        for (moved, others) in [(false, true), (false, false), (true, true), (true, false)] {
            let fake = FakeSafari(), first = FakePage(), second = FakePage()
            if !others { [2, 3].forEach { fake.navigate(window: 1, tab: $0, to: "https://other.example/\($0)") } }
            final class State: @unchecked Sendable { var gone = false }
            let state = State(), context = DaemonRequestContext(probe: { _ in .clear }, environment: [:])
            var failure: Error?
            let stderr = try await capturedStderr {
                do {
                    try await DaemonRequestContext.$current.withValue(context) {
                        try await DaemonRequestContext.$appleScriptRunner.withValue({ script in
                            let answer = try fake.respond(script)
                            guard script.contains("do JavaScript") else { return answer }
                            // Once it is gone, the tab is at the end or nowhere.
                            let place = state.gone ? (moved ? "tab 3 of" : "nowhere") : "tab 1 of"
                            let reply = try (script.contains(place) ? first : second).respond(script)
                            if script.contains("__stored"), !state.gone {
                                state.gone = true
                                fake.close(window: 1, tab: 1)
                                if moved { fake.openTab(window: 1, "https://w1.example/1") }
                            }
                            return reply
                        }) { try await JSCommand.parse(["--large", "(window.__stored = 1, 'x'.repeat(300000))", "--url", "w1.example", "--first-match"]).run() }
                    }
                } catch { failure = error }
            }
            // A tab that moved is found again when it is the only one that matches.
            XCTAssertEqual(failure == nil, moved && !others, "moved: \(moved), others: \(others): \(String(describing: failure))")
            XCTAssertFalse(stderr.contains("the code navigated the page"), "moved: \(moved), others: \(others): \(stderr)")
        }
    }

    /// What the addresses of a window's tabs tell about one of them, for the target of a command without a targeting
    /// flag and for one found by `--url`.
    // spectra-scenario: document-targeting / The tab of js --large goes away while its result is read / what the tabs show
    func testOnlyATabWhoseNeighboursStayedIsSaidToHaveNavigated() async throws {
        let new = "https://new.example/"
        func open(_ fake: FakeSafari) -> (String) -> Void { { fake.openTab(window: 1, $0) } }
        let cases: [(name: String, tab: Int, change: (FakeSafari) -> Void, to: String?)] = [
            ("nothing changed", 2, { _ in }, nil),
            ("it navigated", 2, { $0.navigate(window: 1, tab: 2, to: new) }, new),
            ("closed", 2, { $0.close(window: 1, tab: 2) }, nil),
            ("closed, and a new tab at the end", 2, { $0.close(window: 1, tab: 2); $0.openTab(window: 1, new) }, nil),
            ("closed, a new tab, and the next one navigated", 2, { $0.close(window: 1, tab: 2); $0.navigate(window: 1, tab: 2, to: new); $0.openTab(window: 1, new) }, nil),
            ("moved to the end", 2, { $0.close(window: 1, tab: 2); $0.openTab(window: 1, "https://w1.example/2") }, nil),
            ("the window is gone", 2, { $0.closeWindow(id: 101) }, nil),
            ("it navigated, and its code opened a tab at the end", 2, { $0.navigate(window: 1, tab: 2, to: new); $0.openTab(window: 1, "https://opened.example/") }, new),
            ("it navigated, and its code opened a tab next to it", 2, {
                $0.navigate(window: 1, tab: 2, to: new)
                $0.close(window: 1, tab: 3); $0.openTab(window: 1, "https://opened.example/"); $0.openTab(window: 1, "https://w1.example/3")
            }, new),
            ("it navigated, and another tab too", 2, { $0.navigate(window: 1, tab: 2, to: new); $0.navigate(window: 1, tab: 3, to: "https://other.example/") }, nil),
            ("it navigated, and the tab before it too", 2, { $0.navigate(window: 1, tab: 2, to: new); $0.navigate(window: 1, tab: 1, to: "https://other.example/") }, nil),
            ("it navigated, and another tab was closed", 2, { $0.navigate(window: 1, tab: 2, to: new); $0.close(window: 1, tab: 3) }, nil),
            ("a new tab in front of it", 2, {
                $0.close(window: 1, tab: 2); $0.close(window: 1, tab: 2)
                [new, "https://w1.example/2", "https://w1.example/3"].forEach(open($0))
            }, nil),
            ("closed, and a new tab with the next one's address", 2, { $0.close(window: 1, tab: 2); $0.openTab(window: 1, "https://w1.example/3") }, nil),
            // This one did navigate. It looks like the case above.
            ("it navigated to the next one's address", 2, { $0.navigate(window: 1, tab: 2, to: "https://w1.example/3") }, nil),
            // Safari has no id for a tab: this one cannot be told from a navigation.
            ("the last one closed, and a new tab in its place", 3, { $0.close(window: 1, tab: 3); $0.openTab(window: 1, new) }, new),
        ]
        for c in cases {
            for target in [SafariBridge.TargetDocument.anchoredCurrentTab(windowID: 101, tabInWindow: c.tab, profile: nil),
                           .resolvedTab(windowID: 101, tabInWindow: c.tab, rematch: nil, profile: nil)] {
                let fake = FakeSafari()
                let to = await drive(fake) {
                    let before = await JSCommand.TabBefore.read(target, firstMatch: false, profile: nil)
                    c.change(fake)
                    return await XCTUnwrapAsync(before)?.navigatedTo()
                }
                XCTAssertEqual(to, c.to, "\(c.name), \(target)")
            }
        }
    }

    /// `js --large` on the front window, whose id cannot be read: there is only the position to look at. Something else
    /// is at that position after the code ran, or nothing changed.
    // spectra-scenario: document-targeting / The code of js navigates its own tab / a window without an id
    func testAWindowWithoutAnIDIsJudgedByThePositionAlone() async throws {
        final class Front: @unchecked Sendable { var url = "https://w1.example/1", asked = 0 }
        for navigates in [true, false] {
            let front = Front(), page = FakePage()
            let stderr = try await capturedStderr {
                do { try await DaemonRequestContext.$current.withValue(DaemonRequestContext(probe: { _ in .clear }, environment: [:])) {
                    try await DaemonRequestContext.$appleScriptRunner.withValue({ script in
                        if script.contains("set _id to id of window 1") {
                            front.asked += 1
                            throw SafariBrowserError.processTimedOut(command: "osascript", seconds: 2)
                        }
                        XCTAssertFalse(script.contains("window id"), script)
                        guard script.contains("do JavaScript") else { return script.contains("URL of") ? front.url : "ok" }
                        let reply = try page.respond(script)
                        guard navigates, script.contains("__goAway") else { return reply }
                        front.url = "https://new.example/"; page.replaceDocument()
                        return ""
                    }) { try await JSCommand.parse(["--large", "(window.__goAway = 1, 'done')"]).run() }
                } } catch { XCTFail("\(error)") }
            }
            XCTAssertEqual(front.asked, 1)
            XCTAssertEqual(stderr.contains("the code navigated the page (now at https://new.example/)"), navigates, stderr)
        }
    }

    /// `js` with `code`, on tab 1 of window 1, whose page goes to `address` by itself after the `leaves`th script, counted from the
    /// first one, or from the first that runs in the page.
    private func leavingByItself(_ args: [String], _ code: String, leaves: Int, inThePage: Bool = false, to address: String) async throws -> (error: Error?, stderr: String, left: Bool) {
        final class Sent: @unchecked Sendable { var count = 0 }
        let fake = FakeSafari(), page = FakePage(), sent = Sent()
        page.url = "https://w1.example/1"
        [2, 3].forEach { fake.navigate(window: 1, tab: $0, to: "https://other.example/\($0)") }
        var failure: Error?
        let stderr = try await capturedStderr {
            do {
                try await DaemonRequestContext.$current.withValue(DaemonRequestContext(probe: { _ in .clear }, environment: [:])) {
                    try await DaemonRequestContext.$appleScriptRunner.withValue({ script in
                        // A target without a URL flag is guarded by the current tab, which this stand-in does not know.
                        let inPage = script.contains("do JavaScript")
                        let answer: String
                        if script.contains("index of current tab of window id _id") { answer = "101\u{1D}1" }  // the window in front
                        else { answer = !inPage && script.contains("index of current tab of _w") ? page.url : try fake.respond(script) }
                        if inThePage, !inPage, sent.count == 0 { return answer }
                        let reply = inPage ? try page.respond(script) : answer
                        sent.count += 1
                        if sent.count == leaves { page.replaceDocument(); page.url = address; fake.navigate(window: 1, tab: 1, to: address) }
                        return reply
                    }) { try await JSCommand.parse(args + [code]).run() }
                }
            } catch { failure = error }
        }
        return (failure, stderr, sent.count >= leaves)
    }

    /// Nothing of `var (` ever runs, so whenever the page leaves, and wherever it goes, the code did not do it.
    // spectra-scenario: document-targeting / Code that is not known to run / at any moment, for any target
    func testAPageThatLeavesIsNeverANavigationOfCodeThatCannotRun() async throws {
        for large in [[], ["--large"]] as [[String]] {
            for target in [[], ["--window", "1"], ["--url", "w1.example"], ["--url", "w1.example/1"]] as [[String]] {
                var moments = 0, ended = false
                while !ended {
                    let leaves = moments + 1
                    let got = try await leavingByItself(large + target, "var (", leaves: leaves, to: "https://w1.example/new")
                    let at = "\(large + target), after script \(leaves): \(String(describing: got.error))"
                    XCTAssertNotNil(got.error, at)
                    XCTAssertFalse(got.stderr.contains("the code navigated the page"), at)
                    if got.left { moments = leaves } else { ended = true }   // every script of the command was tried
                }
                XCTAssertGreaterThanOrEqual(moments, large.isEmpty ? 5 : 9, "\(large + target)")
            }
        }
    }

    /// Code too long to be checked is not known to run either, until a part of its result is there.
    // spectra-scenario: document-targeting / Code that is not known to run / code that is too long to be checked
    func testLongCodeIsKnownToRunOnceItsResultIsThere() async throws {
        // An empty result and one newline have a length too: once it was read, the code is known to have run.
        for (args, sent, result, value) in [([], 0, 1, "'x'.repeat(300000)"), (["--large"], 3, 4, "'x'.repeat(300000)"),
                                            (["--large"], 3, 4, "''"), (["--large"], 3, 4, "'\\n'")] as [([String], Int, Int, String)] {
            let code = value + " /*" + String(repeating: "-", count: JSSyntaxHint.maxHintedLength) + "*/"
            let target = args + ["--url", "w1.example/1"]
            if sent > 0 {
                let early = try await leavingByItself(target, code, leaves: sent, inThePage: true, to: "https://elsewhere.example/home")
                XCTAssertNotNil(early.error)
                XCTAssertFalse(early.stderr.contains("the code navigated the page"), early.stderr)
                let near = try await leavingByItself(target, code, leaves: sent, inThePage: true, to: "https://w1.example/1/new")
                XCTAssertTrue("\(near.error.map(String.init(describing:)) ?? "none")".contains("too long to be checked"), "\(value): \(String(describing: near.error))")
            }
            for address in ["https://elsewhere.example/home", "https://w1.example/1/new"] {
                let late = try await leavingByItself(target, code, leaves: result, inThePage: true, to: address)
                XCTAssertNil(late.error, "\(args) \(value) \(address)")
                XCTAssertTrue(late.stderr.contains("the code navigated the page (now at \(address))"), late.stderr)
            }
        }
    }
    private func XCTUnwrapAsync<T>(_ value: T?) async -> T? { XCTAssertNotNil(value); return value }

    /// A page with one element, `clicks` and `el.value` counting what was done to it. `found` is what an earlier
    /// `find` left there.
    private func pageWithAnElement(found: Bool = false) -> FakePage {
        let page = FakePage()
        _ = page.evaluate("""
            var clicks = 0, el = { tagName: 'BUTTON', isConnected: true, offsetParent: {}, value: '', click: function() { clicks++; },
                scrollIntoView: function() {}, dispatchEvent: function() {}, getBoundingClientRect: function() { return { left: 0, top: 0, width: 9, height: 9 }; } };
            var Event = function() {}, getComputedStyle = function() { return {}; };
            el.children = []; el.textContent = 'x'; el.getAttribute = function() { return 'x'; };
            var label = { textContent: 'x', getAttribute: function() { return null; }, querySelector: function() { return el; } };
            var document = { querySelector: function() { return el; }, querySelectorAll: function(s) { return s === 'label' ? [label] : [el]; }, elementFromPoint: function() { return null; } };
            \(found ? "window.__sbFound = el; window.__sbFoundBy = 'an-earlier-find';" : "")
            """)
        return page
    }

    /// `find` leaves the element in the page of one tab. When that tab goes away in the middle, the command fails and
    /// nothing is done in the other one, not to an element that an earlier `find` left there either.
    // spectra-scenario: document-targeting / The tab goes away between two steps of find / click and fill
    func testFindActsOnlyOnTheElementItFound() async throws {
        for (args, steps) in [(["find", "role", "x", "click"], 2), (["find", "role", "x", "fill", "hello"], 1)] {
            func done(_ page: FakePage) -> String? { page.evaluate("clicks + el.value") }
            let result = args.contains("click") ? "1" : "0hello"
            for step in 2..<(steps + 1) {
                for stale in [false, true] {
                    let first = pageWithAnElement(), second = pageWithAnElement(found: stale)
                    let got = try await inTwoPages(args, leaves: step, first, second)
                    guard case SafariBrowserError.foundNothing? = got.error else { XCTFail("\(args) \(step): \(String(describing: got.error))"); continue }
                    XCTAssertEqual([done(first), done(second)], ["0", "0"], "\(args) \(step)")
                    assertNamedOnce(got, "\(args) \(step)")
                }
            }
            // It stays, or it leaves before the element is looked for: all of it is in one tab.
            let first = pageWithAnElement(), second = pageWithAnElement()
            let stayed = try await inTwoPages(args, leaves: 0, first, second)
            XCTAssertNil(stayed.error)
            XCTAssertEqual([done(first), done(second)], [result, "0"])
            let other = pageWithAnElement()
            let left = try await inTwoPages(args, leaves: 1, pageWithAnElement(), other)
            XCTAssertNil(left.error)
            XCTAssertEqual(done(other), result)
            assertNamedOnce(left, "\(args)")
            // The page took the element out in the meantime.
            let gone = pageWithAnElement()
            _ = gone.evaluate("var asked = 0; Object.defineProperty(el, 'isConnected', { get: function() { return ++asked < \(steps); } })")
            let failed = try await inTwoPages(args, leaves: 0, gone, FakePage())
            guard case SafariBrowserError.foundNothing? = failed.error else { XCTFail("\(args): \(String(describing: failed.error))"); continue }
            XCTAssertEqual(done(gone), "0")
        }
    }

    /// Every way to look for an element marks it as this command's own.
    func testEveryLocatorOfFindClicksWhatItFound() async throws {
        for locator in ["text", "role", "label", "placeholder"] {
            let page = pageWithAnElement()
            let got = try await inTwoPages(["find", locator, "x", "click"], leaves: 0, page, FakePage())
            XCTAssertNil(got.error, locator)
            XCTAssertEqual(page.evaluate("clicks"), "1", locator)
        }
    }

    /// The value is compared with the attribute as it is. A quote in it ended the selector it was put into, and the error
    /// said that the element was found and the page changed (#474).
    // spectra-scenario: find-elements / A value with a quote / which element is clicked
    func testAValueOfFindIsComparedAsItIs() async throws {
        let names = ["", "say \"hi\"", "a\\b", "x]", "it's", "two\nlines", "plain", "a \"plain\" one"]
        func page(_ attribute: String) -> FakePage {
            let page = pageWithAnElement()
            _ = page.evaluate("var hit = '', all = [" + names.map { "'\($0.escapedForJS)'" }.joined(separator: ",") + """
                ].map(function(name) { var one = Object.create(el); one.getAttribute = function(n) { return n === '\(attribute)' ? name : null; }; one.click = function() { hit = 'clicked ' + name; }; return one; });
                document.querySelectorAll = function(s) { return s === '[\(attribute)]' ? all : []; };
                """)
            return page
        }
        for name in names.dropFirst() {
            let role = page("role"), got = try await inTwoPages(["find", "role", name, "click"], leaves: 0, role, FakePage())
            XCTAssertNil(got.error, name)
            XCTAssertEqual(role.evaluate("hit"), "clicked " + name)
        }
        // A part of a placeholder is enough, the first one that has it is taken, and a role has to be the whole one.
        for (args, hit) in [(["placeholder", "\"hi"], "say \"hi\""), (["placeholder", "plain"], "plain"), (["role", "\"hi"], nil), (["placeholder", ""], nil), (["role", ""], nil)] {
            let one = page(args[0]), got = try await inTwoPages(["find"] + args + ["click"], leaves: 0, one, FakePage())
            XCTAssertEqual(one.evaluate("hit"), hit.map { "clicked " + $0 } ?? "", "\(args)")
            guard hit == nil else { XCTAssertNil(got.error, "\(args)"); continue }
            guard case SafariBrowserError.foundNothing? = got.error else { XCTFail("\(args): \(String(describing: got.error))"); continue }
        }
    }

    /// Code that fails in the page answers nothing, and that is not an element that was found.
    // spectra-scenario: find-elements / The page does not answer the search / each way to look
    func testAPageThatDoesNotAnswerTheSearchIsSaid() async throws {
        for locator in ["text", "role", "label", "placeholder"] {
            let page = pageWithAnElement()
            _ = page.evaluate("document.querySelectorAll = function() { throw new Error('no'); }")
            let got = try await inTwoPages(["find", locator, "x", "click"], leaves: 0, page, FakePage())
            guard case SafariBrowserError.appleScriptFailed(let text)? = got.error else { XCTFail("\(locator): \(String(describing: got.error))"); continue }
            XCTAssertTrue(text.contains("JavaScript error: Error: no"), text)
            XCTAssertEqual(page.evaluate("clicks"), "0", locator)
        }
    }

    /// A page that says nothing at a step of `find`, as one that begins to load does, is an error at each of them.
    // spectra-scenario: find-elements / The page does not answer the search / a page that says nothing at a later step
    func testAPageThatSaysNothingAtAStepOfFindIsAnError() async throws {
        for (args, steps) in [(["click"], 2), (["fill", "hello"], 1)] {
            for step in 1...steps {
                let page = pageWithAnElement(); var asked = 0
                page.forced = { _ in asked += 1; return asked >= step ? "" : nil }
                let got = try await inTwoPages(["find", "role", "x"] + args, leaves: 0, page, FakePage())
                guard case SafariBrowserError.appleScriptFailed(let text)? = got.error else { XCTFail("\(args) \(step): \(String(describing: got.error))"); continue }
                XCTAssertTrue(text.contains("the page gave no answer"), text); XCTAssertEqual(text.contains("not known whether this was done"), step == steps, text)
            }
        }
    }

    /// The error names what was looked for, and no selector that nobody used. An empty text would be in the first element.
    // spectra-scenario: find-elements / No match found / what the error says
    func testFindSaysWhatItLookedFor() async throws {
        for locator in ["text", "role", "label", "placeholder"] {
            for (value, why) in [("it's not here", "no element has it on this page"), ("", "an empty \(locator)")] {
                let page = pageWithAnElement(), got = try await inTwoPages(["find", locator, value, "click"], leaves: 0, page, FakePage())
                let text = got.error?.localizedDescription ?? "no error"
                XCTAssertTrue(text.hasPrefix("find \(locator) \(value.singleQuotedForShell): \(why)"), text)
                XCTAssertFalse(text.contains("querySelectorAll"), text); XCTAssertEqual(page.evaluate("clicks"), "0", locator)
                if value.isEmpty { XCTAssertTrue(page.sent.isEmpty, locator) }
            }
        }
    }

    /// The first answer of `snapshot` is empty here, so it is read in parts, in the tab the first one was asked of.
    func testBothReadsOfSnapshotAreInOneTab() async throws {
        for args in [["snapshot"], ["snapshot", "--page"]] {
            for leaves in [1, 2] { assertNamedOnce(try await inTwoPages(args, leaves: leaves, FakePage(), FakePage()), "\(args), \(leaves)") }
        }
    }

    /// The same fallback as a step of `exec`, whose flag used to end at the native read.
    func testAnExecStepReadsTheLongTextOfTheOtherTab() async throws {
        let got = try await readInParts({
            print(try await InProcessStepDispatcher().dispatch(cmd: "get text", args: [], sharedTargetArgs: ["--url", "w1.example", "--first-match"]))
        }, leaves: { $0.contains("do JavaScript") })
        XCTAssertTrue(got.stdout == Self.long + "\n", "\(got.stdout.count) characters: \(got.stderr)")
    }

    // MARK: - upload --js

    /// The step that makes the upload's own buffer in the page (`UploadBuffer.start`); its name differs each time.
    private static func startsAnUpload(_ script: String) -> Bool { script.contains("chunks: [] }") && script.contains("window.location.href") }

    /// The target is a raw URL pattern here, looked up again for each step, so the miss is the listing's own.
    // spectra-scenario: document-targeting / A tab that navigates during upload --js / the tab leaves the pattern
    func testAnUploadWhoseTabNavigatesFails() async throws {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent("up-\(UUID().uuidString).txt").path
        try Data(repeating: 0x41, count: 1000).write(to: URL(fileURLWithPath: path))
        defer { try? FileManager.default.removeItem(atPath: path) }
        let fake = FakeSafari(), prepared = Once()
        let context = DaemonRequestContext(probe: { _ in .clear }, environment: [:])
        do {
            try await DaemonRequestContext.$current.withValue(context) {
                try await DaemonRequestContext.$appleScriptRunner.withValue({ script in
                    let reply = try fake.respond(script)
                    guard Self.startsAnUpload(script) else { return reply }
                    prepared.run { fake.navigate(window: 1, tab: 2, to: "https://elsewhere.example/") }
                    return "https://w1.example/2"
                }) { try await UploadCommand.parse(["input", path, "--js", "--url", "w1.example/2"]).run() }
            }
            XCTFail("the upload must fail")
        } catch SafariBrowserError.documentNotFound {
        } catch { XCTFail("expected documentNotFound, got \(error)") }
        prepared.run { XCTFail("the page side of the transfer was never prepared, so the tab never navigated") }
        let listings = fake.scripts.lastIndex { $0.contains("set windowCount to count of windows") }
        let preparedAt = fake.scripts.firstIndex(where: Self.startsAnUpload)
        XCTAssertGreaterThan(try XCTUnwrap(listings), try XCTUnwrap(preparedAt), "the miss is a lookup made after the preparation")
        XCTAssertFalse(fake.scripts.contains { $0.contains("DataTransfer") }, "nothing is put into the file input")
    }

    /// With other tabs matching, a later step may be made in one of them. That tab never got the transfer's
    /// page state, so the last step fails there, as it does on a real page.
    func testAnUploadNeverSucceedsInATabThatDidNotReceiveTheFile() async throws {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent("up-\(UUID().uuidString).txt").path
        try Data(repeating: 0x41, count: 1000).write(to: URL(fileURLWithPath: path))
        defer { try? FileManager.default.removeItem(atPath: path) }
        let fake = FakeSafari(), prepared = Once()
        let context = DaemonRequestContext(probe: { _ in .clear }, environment: [:])
        do {
            try await DaemonRequestContext.$current.withValue(context) {
                try await DaemonRequestContext.$appleScriptRunner.withValue({ script in
                    let reply = try fake.respond(script)
                    if Self.startsAnUpload(script) {
                        prepared.run { fake.navigate(window: 1, tab: 1, to: "https://elsewhere.example/") }
                        return "https://w1.example/1"
                    }
                    if script.contains("DataTransfer") { return script.contains("tab 1 of") ? "OK" : "JS_FAILED:not in this tab" }
                    return reply
                }) { try await UploadCommand.parse(["input", path, "--js", "--url", "w1.example", "--first-match"]).run() }
            }
            XCTFail("the upload must fail")
        } catch SafariBrowserError.appleScriptFailed(let message) {
            XCTAssertEqual(message, "JS file injection failed: JS_FAILED:not in this tab", "the last step was asked of another tab")
        }
        prepared.run { XCTFail("the upload never started, so the tab never navigated") }
    }

    /// The warning of the second lookup names a tab only when that tab is read.
    func testNoSecondWarningWhenTheOnlyOtherMatchesAreInAnotherWindow() async throws {
        let fake = FakeSafari()
        let stderr = try await capturedStderr {
            do {
                try await self.drive(fake, afterEnumeration: { f in (1...3).forEach { f.navigate(window: 1, tab: $0, to: "https://elsewhere.example/") } }) {
                    try await GetText.parse(["--url-regex", "w[12]\\.example", "--first-match"]).run()
                }
                XCTFail("must fail")
            } catch SafariBrowserError.targetTabChanged {} catch { XCTFail("\(error)") }
        }
        XCTAssertEqual(stderr.components(separatedBy: "--first-match resolved").count - 1, 1, stderr)
    }

    // MARK: - screenshot

    private func capture(_ args: [String], on fake: FakeSafari) async throws -> (window: SafariBridge.ActingWindow?, page: SafariBridge.TargetDocument) {
        let found = try await drive(fake) { try await ScreenshotCommand.parse(args).resolveCaptureTarget() }
        return (found?.window, found?.pageTarget ?? .frontWindow)
    }

    // spectra-scenario: screenshot / Each targeting flag picks the window that is captured / flags and windows
    func testEveryTargetingFlagPicksTheCapturedWindow() async throws {
        for (args, window) in [(["--url", "w2.example/1"], .id(102)), (["--url-exact", "https://w2.example/1"], .id(102)),
                               (["--url-endswith", "w2.example/1"], .id(102)), (["--url-regex", "w2\\.example/1$"], .id(102)),
                               (["--window-id", "102"], .id(102)), (["--document", "4"], .id(102)), (["--profile", "個人"], .id(101))] as [([String], SafariBridge.ActingWindow)] {
            let got = try await capture(args, on: FakeSafari())
            XCTAssertEqual(got.window, window, "\(args)")
        }
        let none = try await capture([], on: FakeSafari())
        XCTAssertNil(none.window, "no flag keeps the capture that needs no Accessibility permission")
        do {
            _ = try await capture(["--profile", "其他"], on: FakeSafari())
            XCTFail("a profile with no window must fail, not capture the front window")
        } catch SafariBrowserError.documentNotFound {}
        do {
            _ = try await capture(["--url-exact", "https://w2.example/2"], on: FakeSafari())
            XCTFail("a background tab is refused")
        } catch SafariBrowserError.backgroundTabNotCapturable {}
    }

    /// Without the id of the window, the page steps go to the position that was resolved, not to the window in front.
    // spectra-scenario: screenshot / A listing without window ids / the page steps go to the captured window
    func testWithoutAWindowIDThePageStepsGoToTheResolvedPosition() async throws {
        let listing = FakeEnumeration.sourceForm([1, 2].map {
            .titledTabs(id: nil, profile: "個人", urls: ["https://w\($0).example/1"])
        })
        let got = try await DaemonRequestContext.$current.withValue(DaemonRequestContext(probe: { _ in .clear }, environment: [:])) {
            try await DaemonRequestContext.$appleScriptRunner.withValue({ _ in listing }) {
                try await ScreenshotCommand.parse(["--full", "--url", "w2.example/1"]).resolveCaptureTarget()
            }
        }
        XCTAssertEqual(got?.window, .position(2))
        XCTAssertEqual(got?.pageTarget, .windowIndex(2))
        XCTAssertEqual(got?.settled(on: 77).pageTarget, .windowIndex(2), "Safari knows no window by such a number")
    }

    /// A flag names a window, and without the permission it cannot be told from another one.
    // spectra-scenario: screenshot / A targeted screenshot without Accessibility fails
    func testACaptureOfANamedWindowNeedsAccessibility() async throws {
        let desktop = GUISession { [:] } // unlocked
        for args in [["--url", "w2.example/1"], ["--url-exact", "https://w2.example/1"], ["--profile", "個人"], ["--window", "1"]] {
            let fake = FakeSafari()
            fake.answersForPositions = true
            do {
                _ = try await drive(fake) { try await ScreenshotCommand.parse(args).captureWindow(session: desktop, trusted: false) }
                XCTFail("\(args): a window was found without the permission")
            } catch SafariBrowserError.accessibilityNotGranted {}
            XCTAssertEqual(fake.enumerations, fake.scripts.filter { !$0.contains("set _id to id of window") && !$0.contains("get index of window id") }.count, "nothing after the lookup: \(fake.scripts)")
        }
        // The two crops need it with and without a target, and say so by their own name.
        // spectra-scenario: screenshot / --element without Accessibility is rejected / with and without a target
        for flag in ["--element", "--content-only"] {
            for args in [[], ["--url", "w2.example/1"]] {
                let fake = FakeSafari()
                do {
                    _ = try await drive(fake) { try await ScreenshotCommand.parse([flag] + (flag == "--element" ? ["h1"] : []) + args).captureWindow(session: desktop, trusted: false) }
                    XCTFail(flag)
                } catch SafariBrowserError.accessibilityRequired(let named) { XCTAssertEqual(named, flag) }
                XCTAssertEqual(fake.scripts, [])
            }
        }
        let message = try XCTUnwrap(SafariBrowserError.accessibilityNotGranted.errorDescription)
        for part in ["--window", "--url", "--profile", "Privacy & Security → Accessibility"] { XCTAssertTrue(message.contains(part), part) }
    }

    /// The window that the flags name is the one that is looked for.
    func testTheCaptureLooksForTheWindowThatTheFlagsName() async throws {
        let desktop = GUISession { [:] }
        final class Asked: @unchecked Sendable { var windows: [SafariBridge.ActingWindow?] = [] }
        let asked = Asked()
        for args in [["--url", "w2.example/1"], ["--window", "2"], ["--window", "1"], []] {
            let fake = FakeSafari()
            fake.answersForPositions = true
            _ = try await drive(fake) {
                try await ScreenshotCommand.parse(args).captureWindow(session: desktop, trusted: true, resolve: { asked.windows.append($0); return ("7", nil) })
            }
        }
        XCTAssertEqual(asked.windows, [.id(102), .id(102), .id(101), nil])
    }

    // spectra-scenario: screenshot / Page steps read the tab that was captured / ambiguous URL with --first-match
    func testPageStepsReuseTheOneResolution() async throws {
        let fake = FakeSafari()
        var page: SafariBridge.TargetDocument?
        let stderr = try await capturedStderr {
            do {
                let target = try await self.capture(["--full", "--url", "w1.example", "--first-match"], on: fake).page
                page = target
                _ = try await self.drive(fake) { try await SafariBridge.doJavaScript("1", target: target) }
            } catch { XCTFail("\(error)") }
        }
        let target = try XCTUnwrap(page)
        let step = try XCTUnwrap(reads(fake).last)
        XCTAssertTrue(step.contains("set _w to window id 101") && step.contains("tab 1 of _w"), step)
        XCTAssertEqual(target, .anchoredCurrentTab(windowID: 101, tabInWindow: 1, profile: nil), "a step in a tab that is no longer current fails")
        XCTAssertEqual(fake.enumerations, 1, "one listing for the capture and its page steps")
        XCTAssertEqual(stderr.components(separatedBy: "--first-match resolved").count - 1, 1, stderr)
    }

    /// The tab that was captured is no longer the one that is shown when a page step comes to it.
    func testAPageStepInATabThatIsNotShownAnymoreSaysSo() async {
        func failure(_ error: SafariBrowserError, _ page: SafariBridge.TargetDocument) async -> String {
            do {
                try await ScreenshotCommand.pageStep(page, capture: nil) { throw error }
                return "no error"
            } catch { return error.localizedDescription }
        }
        let changed = SafariBrowserError.appleScriptFailed("SB_TARGET_CHANGED (9001)")
        let text = await failure(changed, .anchoredCurrentTab(windowID: 101, tabInWindow: 1, profile: nil))
        XCTAssertTrue(text.contains("tab 1 of window id 101") && !text.contains("SB_TARGET"), text)
        for (error, page) in [(changed, .windowID(101, tabInWindow: nil)), (.noSafariWindow, .anchoredCurrentTab(windowID: 101, tabInWindow: 1, profile: nil))]
            as [(SafariBrowserError, SafariBridge.TargetDocument)] {
            let same = await failure(error, page)
            XCTAssertEqual(same, error.localizedDescription)
        }
    }

    /// A target that names only a window: each page step goes to the tab that is current then.
    func testPageStepsOfAWindowFollowItsCurrentTab() async throws {
        for args in [["--window-id", "101"], ["--profile", "個人"]] {
            let fake = FakeSafari()
            let target = try await capture(["--full"] + args, on: fake).page
            XCTAssertEqual(target, .windowID(101, tabInWindow: nil), "\(args)")
            _ = try await drive(fake) { try await SafariBridge.doJavaScript("1", target: target) }
            let step = try XCTUnwrap(reads(fake).last)
            XCTAssertTrue(step.contains("window id 101"), step)
            XCTAssertNil(step.range(of: #"tab \d+ of"#, options: .regularExpression), step)
        }
    }

    /// A shape check: the page steps need a real capture, so nothing drives them here. Nothing in the
    /// command may resolve the flags again outside `resolveCaptureTarget`, or find the window again outside `captureWindow`.
    func testScreenshotResolvesItsFlagsInOnePlace() throws {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Sources/SafariBrowser/Commands/ScreenshotCommand.swift")
        let text = try String(contentsOf: file, encoding: .utf8)
        let start = try XCTUnwrap(text.range(of: "func resolveCaptureTarget()")), end = try XCTUnwrap(text.range(of: "    func run() async throws {"))
        let outside = (text[..<start.lowerBound] + text[end.lowerBound...]).split(separator: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }.joined(separator: "\n")
        XCTAssertEqual(text[end.lowerBound...].components(separatedBy: "captureWindow()").count - 1, 1)
        for call in ["target.resolve", "resolveWindowForCapture(", "resolveNativeTarget(", "resolveToConcreteTarget("] {
            XCTAssertFalse(outside.contains(call), call)
        }
    }

    // MARK: - One list of the URL flags

    /// A shape check, not a proof: a command that lists the URL flags by hand forgets some (#233 found four such
    /// lists). `TargetOptions.hasURLFlag` and `hasExplicitTarget` are the lists.
    func testNoCommandComparesTheURLFlagWithNil() throws {
        let sources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Sources/SafariBrowser")
        let pattern = try NSRegularExpression(pattern: #"\.url\s*[!=]=\s*nil"#)
        let files = try XCTUnwrap(FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil))
            .compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }
        XCTAssertGreaterThan(files.count, 50)
        for file in files where file.lastPathComponent != "TargetOptions.swift" {
            let text = try String(contentsOf: file, encoding: .utf8)
            XCTAssertEqual(pattern.numberOfMatches(in: text, range: NSRange(text.startIndex..., in: text)), 0, file.lastPathComponent)
        }
    }
}
