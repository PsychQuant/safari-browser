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
                    return reply
                }) { try await body() }
            }
        }
    }

    private func capturedStderr(_ body: () async -> Void) async throws -> String {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("stderr-\(UUID().uuidString)")
        let fd = open(url.path, O_CREAT | O_RDWR, S_IRUSR | S_IWUSR)
        guard fd >= 0 else { throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) }
        defer { close(fd); try? FileManager.default.removeItem(at: url) }
        fflush(nil)
        let saved = dup(STDERR_FILENO)
        defer { close(saved) }
        dup2(fd, STDERR_FILENO)
        await body()
        fflush(nil)
        dup2(saved, STDERR_FILENO)
        return try String(contentsOf: url, encoding: .utf8)
    }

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
            do {
                try await drive(fake, afterEnumeration: { $0.navigate(window: 1, tab: 2, to: "https://elsewhere.example/") }) {
                    try await command.run()
                }
                XCTFail("\(flag): the text of another page was read:\n\(fake.scripts.joined(separator: "\n---\n"))")
            } catch SafariBrowserError.targetTabChanged {
            } catch { XCTFail("\(flag): expected targetTabChanged, got \(error)") }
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
        let guardAt = try XCTUnwrap(script.range(of: "SB_TARGET_CHANGED")), readAt = try XCTUnwrap(script.range(of: "get text of _t"))
        XCTAssertLessThan(guardAt.lowerBound, readAt.lowerBound)
        XCTAssertEqual(SafariBridge.textReadScript(docRef: "document of window id 101", target: .windowID(101, tabInWindow: nil)), """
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
        let commands: [(String, () async throws -> Void)] = [
            ("get text", { try await GetText.parse(ambiguous).run() }),
            ("get text SEL", { try await GetText.parse(["#sel"] + ambiguous).run() }),
            ("get html", { try await GetHTML.parse(["#sel"] + ambiguous).run() }),
            ("save-image", { try await SaveImageCommand.parse([save, "--element", "svg"] + ambiguous).run() }),
        ]
        for (label, run) in commands {
            let fake = FakeSafari()
            let stderr = try await capturedStderr {
                // Only the first content read matters; the fake's canned answers may fail a later step.
                do {
                    try await self.drive(fake, afterEnumeration: { $0.navigate(window: 1, tab: 1, to: "https://elsewhere.example/") }, run)
                } catch SafariBrowserError.ambiguousWindowMatch { XCTFail("\(label): the retry dropped --first-match") } catch {}
            }
            XCTAssertTrue(reads(fake).contains { $0.contains("tab 2 of window id 101") },
                          "\(label): the retry reads the first tab that still matches:\n\(fake.scripts.joined(separator: "\n---\n"))")
            XCTAssertTrue(stderr.contains("window 1 tab 2 (of 2 matches)"),
                          "\(label): the second choice is named too, got:\n\(stderr)")
        }
    }

    // MARK: - upload --js

    /// The target is a raw URL pattern here, looked up again for each step, so the miss is the listing's own.
    // spectra-scenario: document-targeting / A tab that navigates during upload --js / the tab leaves the pattern
    func testAnUploadWhoseTabNavigatesFails() async throws {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent("up-\(UUID().uuidString).txt").path
        try Data(repeating: 0x41, count: 1000).write(to: URL(fileURLWithPath: path))
        defer { try? FileManager.default.removeItem(atPath: path) }
        let fake = FakeSafari()
        let context = DaemonRequestContext(probe: { _ in .clear }, environment: [:])
        do {
            try await DaemonRequestContext.$current.withValue(context) {
                try await DaemonRequestContext.$appleScriptRunner.withValue({ script in
                    let reply = try fake.respond(script)
                    if script.contains("__sbUploadChunks = []") { fake.navigate(window: 1, tab: 2, to: "https://elsewhere.example/") }
                    return reply
                }) { try await UploadCommand.parse(["input", path, "--js", "--url", "w1.example/2"]).run() }
            }
            XCTFail("the upload must fail")
        } catch SafariBrowserError.documentNotFound {
        } catch { XCTFail("expected documentNotFound, got \(error)") }
        XCTAssertFalse(fake.scripts.contains { $0.contains("DataTransfer") }, "nothing is put into the file input")
    }

    /// With other tabs matching, a later step may be made in one of them. That tab never got the transfer's
    /// page state, so the last step fails there, as `undefined.join` does on a real page.
    func testAnUploadNeverSucceedsInATabThatDidNotReceiveTheFile() async throws {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent("up-\(UUID().uuidString).txt").path
        try Data(repeating: 0x41, count: 1000).write(to: URL(fileURLWithPath: path))
        defer { try? FileManager.default.removeItem(atPath: path) }
        let fake = FakeSafari()
        let context = DaemonRequestContext(probe: { _ in .clear }, environment: [:])
        do {
            try await DaemonRequestContext.$current.withValue(context) {
                try await DaemonRequestContext.$appleScriptRunner.withValue({ script in
                    let reply = try fake.respond(script)
                    if script.contains("__sbUploadChunks = []") { fake.navigate(window: 1, tab: 1, to: "https://elsewhere.example/") }
                    if script.contains("DataTransfer") { return script.contains("tab 1 of") ? "OK" : "JS_FAILED:undefined is not an object" }
                    return reply
                }) { try await UploadCommand.parse(["input", path, "--js", "--url", "w1.example", "--first-match"]).run() }
            }
            XCTFail("the upload must fail")
        } catch SafariBrowserError.appleScriptFailed(let message) {
            XCTAssertTrue(message.contains("JS file injection failed"), message)
        }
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

    func testTheCookieDownloadDoesNotMoveToAnotherTab() async throws {
        let fake = FakeSafari()
        _ = try await capturedStderr {
            do {
                try await self.drive(fake, afterEnumeration: { $0.navigate(window: 1, tab: 1, to: "https://elsewhere.example/") }) {
                    try await SaveImageCommand.parse(["/nonexistent/x", "--element", "img", "--with-cookies", "--url", "w1.example", "--first-match"]).run()
                }
                XCTFail("must fail")
            } catch SafariBrowserError.ambiguousWindowMatch {} catch { XCTFail("\(error)") }
        }
        XCTAssertFalse(fake.scripts.contains { $0.contains("tab 2 of window id 101") })
    }

    // MARK: - screenshot

    private func capture(_ args: [String], on fake: FakeSafari) async throws -> (window: Int?, page: SafariBridge.TargetDocument) {
        try await drive(fake) { try await ScreenshotCommand.parse(args).resolveCaptureTarget() }
    }

    // spectra-scenario: screenshot / Each targeting flag picks the window that is captured / flags and windows
    func testEveryTargetingFlagPicksTheCapturedWindow() async throws {
        for (args, window) in [(["--url", "w2.example/1"], 2), (["--url-exact", "https://w2.example/1"], 2),
                               (["--url-endswith", "w2.example/1"], 2), (["--url-regex", "w2\\.example/1$"], 2),
                               (["--window-id", "102"], 2), (["--document", "4"], 2), (["--profile", "個人"], 1)] {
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

    // spectra-scenario: screenshot / Page steps read the tab that was captured / ambiguous URL with --first-match
    func testPageStepsReuseTheOneResolution() async throws {
        let fake = FakeSafari()
        var page: SafariBridge.TargetDocument?
        let stderr = try await capturedStderr {
            do { page = try await self.capture(["--full", "--url", "w1.example", "--first-match"], on: fake).page }
            catch { XCTFail("\(error)") }
        }
        let target = try XCTUnwrap(page)
        _ = try await drive(fake) { try await SafariBridge.doJavaScript("1", target: target) }
        let step = try XCTUnwrap(reads(fake).last)
        XCTAssertTrue(step.contains("set _w to window id 101") && step.contains("tab 1 of _w"), step)
        XCTAssertEqual(target, .anchoredCurrentTab(windowID: 101, tabInWindow: 1, profile: nil), "a step in a tab that is no longer current fails")
        XCTAssertEqual(fake.enumerations, 1, "one listing for the capture and its page steps")
        XCTAssertEqual(stderr.components(separatedBy: "--first-match resolved").count - 1, 1, stderr)
    }

    /// A shape check: the page steps need a real capture, so nothing drives them here. Nothing in the
    /// command may resolve the flags again outside `resolveCaptureTarget`.
    func testScreenshotResolvesItsFlagsInOnePlace() throws {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Sources/SafariBrowser/Commands/ScreenshotCommand.swift")
        let text = try String(contentsOf: file, encoding: .utf8)
        let start = try XCTUnwrap(text.range(of: "func resolveCaptureTarget()")), end = try XCTUnwrap(text.range(of: "    func run() async throws {"))
        let outside = text[..<start.lowerBound] + text[end.lowerBound...]
        for call in ["target.resolve", "resolveNativeTarget(", "resolveToConcreteTarget("] {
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
