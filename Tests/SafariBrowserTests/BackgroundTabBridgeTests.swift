import Foundation
import XCTest
@testable import SafariBrowser

final class BackgroundTabBridgeTests: XCTestCase, @unchecked Sendable {
    private let fixed = SafariBridge.TargetDocument.resolvedTab(windowID: 71, tabInWindow: 2, rematch: nil, profile: nil)

    func testBindingRetainsStableCoordinatesAndMatcherWithoutGuessingCurrentTarget() {
        let resolved = SafariBridge.ResolvedWindowTarget(windowIndex: 9, tabIndexInWindow: nil, windowID: 71, anchorTabIndex: 2)
        let binding = SafariBridge.backgroundDiagnosticTarget(for: .urlMatch(.exact("https://fixture/")), resolved: resolved)
        XCTAssertEqual(binding?.windowID, 71)
        XCTAssertEqual(binding?.tabIndex, 2)
        XCTAssertEqual(binding?.matcher, .exact("https://fixture/"))
        XCTAssertNil(SafariBridge.backgroundDiagnosticTarget(for: .frontWindow, resolved: resolved))
        XCTAssertNil(SafariBridge.backgroundDiagnosticTarget(for: .windowIndex(9), resolved: resolved))
        let legacy = SafariBridge.ResolvedWindowTarget(windowIndex: 9, tabIndexInWindow: 2)
        XCTAssertNil(SafariBridge.backgroundDiagnosticTarget(for: .documentIndex(2), resolved: legacy))
    }

    func testTimeoutAddsBackgroundHintAndPreservesOriginalError() async {
        let context = DaemonRequestContext(probe: { _ in .clear }, environment: [:])
        let observations = ExecSubprocessOutputTests.Output(), printed = ExecSubprocessOutputTests.Output()
        let fixed = SafariBridge.TargetDocument.resolvedTab(windowID: 71, tabInWindow: 2, rematch: .exact("https://fixture/"), profile: nil)
        do {
            _ = try await DaemonRequestContext.$current.withValue(context) {
                try await DaemonRequestContext.$appleScriptRunner.withValue({ _ in
                    throw SafariBrowserError.processTimedOut(command: "fixture", seconds: 30)
                }) {
                    try await BackgroundTabDiagnostics.$query.withValue({ source in
                        observations.append(source)
                        return "1\u{1d}3\u{1d}https://fixture/"
                    }) { try await SafariBridge.doJavaScript("1+1", target: fixed, warnWriter: { printed.append($0) }) }
                }
            }
            XCTFail("Expected original timeout")
        } catch {
            if case SafariBrowserError.processTimedOut("fixture", 30) = error {} else { XCTFail("Replaced error: \(error)") }
            // What the command line prints of a failure, after what the bridge wrote.
            printed.append("Error: " + ((error as? SafariBrowserError)?.errorDescription ?? "\(error)"))
        }
        XCTAssertEqual(printed.text, """
            Warning: the command ran out of time, and its target was a background tab when checked. Safari may \
            have suspended the tab or be slow to run its scripts, or a pending dialog may be hidden there; this \
            observation does not prove any of them. Before the Console.app hint below, recheck the target, \
            run `safari-browser tab focus` with the same target flags, then run `safari-browser dialog list`. Try the \
            command again only if it is safe to repeat: it may have taken effect.
            Error: Process timed out after 30 seconds: fixture
            Hint: if this recurs, check Console.app for System Events or Apple Event dispatcher issues.
            """)
        XCTAssertEqual(context.diagnostics, [], "the writer given is the only place the warning goes")
        XCTAssertTrue(observations.text.contains("window id 71"))
    }

    // spectra-scenario: background-tab-diagnostics / Background timeout / a script on tab 2 of 3
    /// The whole command, with the process's own standard error: the warning, then the error with its hint. Tab 2
    /// of window 71 is the only one that the stand-ins know.
    func testTheCommandWritesTheWarningBeforeTheError() async throws {
        let steps = ExecSubprocessOutputTests.Output()
        var code: Int32 = -1
        let printed = try await Self.standardError {
            code = await Self.command(["js", "1+1", "--window-id", "71", "--tab-in-window", "2"], steps: steps) { source in
                guard source.contains("do JavaScript"), Self.namesTab2(source) else { throw SafariBrowserError.appleScriptFailed("another script") }
                steps.append("script;")
                throw SafariBrowserError.processTimedOut(command: "fixture", seconds: 30)
            }
        }
        // `js` looks for a dialog once for the whole command (#226), so not again after the timeout;
        // `testVisibleDialogAppearingAfterTimeoutTakesPrecedence` has the commands that do.
        XCTAssertEqual(steps.text, "dialog id(71);script;tab;", "one look for a dialog, one script, one look at the tab")
        XCTAssertEqual(code, 1)
        XCTAssertEqual(printed, """
            Warning: the command ran out of time, and its target was a background tab when checked. Safari may \
            have suspended the tab or be slow to run its scripts, or a pending dialog may be hidden there; this \
            observation does not prove any of them. Before the Console.app hint below, recheck the target, \
            run `safari-browser tab focus` with the same target flags, then run `safari-browser dialog list`. Try the \
            command again only if it is safe to repeat: it may have taken effect.
            Error: Process timed out after 30 seconds: fixture
            Hint: if this recurs, check Console.app for System Events or Apple Event dispatcher issues.\n
            """)
    }

    // spectra-scenario: background-tab-diagnostics / Empty background text / get text reads nothing
    func testTheTextCommandOnATabWithoutTextSucceedsWithAHint() async throws {
        let steps = ExecSubprocessOutputTests.Output()
        var code: Int32 = -1
        let printed = try await Self.standardError {
            code = await Self.command(["get", "text", "--window-id", "71", "--tab-in-window", "2"], steps: steps) { source in
                guard Self.namesTab2(source) else { throw SafariBrowserError.appleScriptFailed("another tab") }
                guard source.contains("do JavaScript") else { steps.append(source.contains("get text of") ? "text;" : source); return "" }
                return source.contains("s.len") ? "0" : ""
            }
        }
        XCTAssertEqual(code, 0)
        XCTAssertTrue(steps.text.contains("text;"), steps.text)
        XCTAssertEqual(printed, """
            Warning: the resolved target was in the background when checked. A pending dialog \
            may be hidden; this observation does not prove that a dialog exists. Recheck the \
            target, run `safari-browser tab focus` with the same target flags, then run `safari-browser dialog list`.\n
            """)
    }

    func testEmptyTextAddsHintButRemainsSuccessfulEmptyText() async throws {
        let context = DaemonRequestContext(probe: { _ in .clear }, environment: [:])
        let result = try await DaemonRequestContext.$current.withValue(context) {
            try await DaemonRequestContext.$appleScriptRunner.withValue({ _ in "" }) {
                try await BackgroundTabDiagnostics.$query.withValue({ _ in "1\u{1d}3\u{1d}https://fixture/" }) {
                    try await SafariBridge.getCurrentText(target: fixed)
                }
            }
        }
        XCTAssertEqual(result, "")
        XCTAssertEqual(context.diagnostics, ["""
            Warning: the resolved target was in the background when checked. A pending dialog \
            may be hidden; this observation does not prove that a dialog exists. Recheck the \
            target, run `safari-browser tab focus` with the same target flags, then run `safari-browser dialog list`.\n
            """])
    }

    func testSuccessfulNonemptyTextDoesNotStartBackgroundQuery() async throws {
        let observations = ExecSubprocessOutputTests.Output()
        let context = DaemonRequestContext(probe: { _ in .clear }, environment: [:])
        let result = try await DaemonRequestContext.$current.withValue(context) {
            try await DaemonRequestContext.$appleScriptRunner.withValue({ _ in "content" }) {
                try await BackgroundTabDiagnostics.$query.withValue({ source in
                    observations.append(source); return "1\u{1d}3\u{1d}https://fixture/"
                }) { try await SafariBridge.getCurrentText(target: fixed) }
            }
        }
        XCTAssertEqual(result, "content")
        XCTAssertTrue(observations.text.isEmpty)
        XCTAssertTrue(context.diagnostics.isEmpty)
    }
    func testStaleURLAndFailedObservationCannotReplaceTimeout() async {
        for staleURL in [true, false] {
            let context = DaemonRequestContext(probe: { _ in .clear }, environment: [:])
            let matched = SafariBridge.TargetDocument.resolvedTab(windowID: 71, tabInWindow: 2,
                rematch: .exact("https://fixture/"), profile: nil)
            do {
                _ = try await DaemonRequestContext.$current.withValue(context) {
                    try await DaemonRequestContext.$appleScriptRunner.withValue({ _ in
                        throw SafariBrowserError.processTimedOut(command: "original", seconds: 30)
                    }) {
                        try await BackgroundTabDiagnostics.$query.withValue({ _ in
                            if staleURL { return "1\u{1d}3\u{1d}https://changed/" }
                            throw SafariBrowserError.fileNotFound("probe-error")
                        }) { try await SafariBridge.doJavaScript("1+1", target: matched) }
                    }
                }
                XCTFail("Expected original error")
            } catch SafariBrowserError.processTimedOut(let command, _) {
                XCTAssertEqual(command, "original")
            } catch { XCTFail("Replaced error: \(error)") }
            XCTAssertTrue(context.diagnostics.isEmpty)
        }
    }

    func testVisibleDialogAppearingAfterTimeoutTakesPrecedence() async {
        let sequence = ProbeSequence()
        let observations = ExecSubprocessOutputTests.Output()
        let context = DaemonRequestContext(probe: { _ in sequence.next() }, environment: [:])
        do {
            _ = try await DaemonRequestContext.$current.withValue(context) {
                try await DaemonRequestContext.$appleScriptRunner.withValue({ _ in
                    throw SafariBrowserError.processTimedOut(command: "fixture", seconds: 30)
                }) {
                    try await BackgroundTabDiagnostics.$query.withValue({ source in
                        observations.append(source); return "1\u{1d}3\u{1d}https://fixture/"
                    }) { try await SafariBridge.doJavaScript("1+1", target: fixed) }
                }
            }
            XCTFail("Expected visible-dialog error")
        } catch SafariBrowserError.javaScriptDialogBlocking { }
        catch { XCTFail("Unexpected error: \(error)") }
        XCTAssertTrue(observations.text.isEmpty)
        XCTAssertTrue(context.diagnostics.joined().contains("visible"))
        XCTAssertFalse(context.diagnostics.joined().contains("background"))
    }

    func testExplicitWarningWriterReceivesEmptyTextHint() async throws {
        let context = DaemonRequestContext(probe: { _ in .clear }, environment: [:])
        let output = ExecSubprocessOutputTests.Output()
        let result = try await DaemonRequestContext.$current.withValue(context) {
            try await DaemonRequestContext.$appleScriptRunner.withValue({ _ in "" }) {
                try await BackgroundTabDiagnostics.$query.withValue({ _ in "1\u{1d}3\u{1d}https://fixture/" }) {
                    try await SafariBridge.getCurrentText(target: fixed, warnWriter: { output.append($0) })
                }
            }
        }
        XCTAssertEqual(result, "")
        XCTAssertTrue(output.text.contains("safari-browser tab focus"))
        XCTAssertTrue(context.diagnostics.isEmpty)
    }

    private static func namesTab2(_ source: String) -> Bool {
        source.range(of: #"tab 2 of window id 71(?![0-9])"#, options: .regularExpression) != nil
    }

    /// Runs a whole command on a made-up window 71 whose tab 1 of 3 is the current one. `answer` answers what is
    /// asked of the target; `steps` gets the looks for a dialog and at the tab.
    private static func command(
        _ arguments: [String], steps: ExecSubprocessOutputTests.Output, answer: @escaping @Sendable (String) throws -> String
    ) async -> Int32 {
        await DaemonRequestContext.$appleScriptRunner.withValue({ source in
            // A command reads the window's id and its number of tabs first.
            source == SafariBridge.tabAnchorScript(windowID: 71) ? "71\u{1d}3" : try answer(source)
        }) {
            await BackgroundTabDiagnostics.$query.withValue({ source in
                guard source == BackgroundTabDiagnostics.script(for: .init(windowID: 71, tabIndex: 2, matcher: nil)) else { return "" }
                steps.append("tab;")
                return "1\u{1d}3\u{1d}https://fixture/"
            }) {
                await CLIExecution.execute(arguments: arguments, mode: .persistent, environment: [:],
                                           dialogProbe: { steps.append("dialog \($0);"); return .clear })
            }
        }
    }

    /// What `body` writes to the standard error of the process.
    private static func standardError(_ body: () async -> Void) async throws -> String {
        func checked(_ result: Int32) throws -> Int32 {
            if result < 0 { throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) }
            return result
        }
        var path = Array((NSTemporaryDirectory() + "stderr-XXXXXX").utf8CString)
        let fd = try checked(mkstemp(&path))
        defer { close(fd); unlink(path) }
        let saved = try checked(dup(STDERR_FILENO))
        defer { close(saved) }
        fflush(nil)
        _ = try checked(dup2(fd, STDERR_FILENO))
        await body()
        fflush(nil)
        _ = try checked(dup2(saved, STDERR_FILENO))
        lseek(fd, 0, SEEK_SET)
        return String(decoding: try FileHandle(fileDescriptor: fd).readToEnd() ?? Data(), as: UTF8.self)
    }

    private final class ProbeSequence: @unchecked Sendable {
        private let lock = NSLock()
        private var calls = 0
        func next() -> BlockingDialogState {
            lock.lock(); defer { lock.unlock() }
            calls += 1
            return calls == 1 ? .clear : .present(SafariBridge.BlockingDialog(message: "visible", buttons: ["OK"]))
        }
    }

}
