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
            Warning: a script of the command ran out of time, and its target was a background tab when checked. Safari \
            may have suspended the tab or be slow to run its scripts, or a pending dialog may be hidden there; this \
            observation does not prove any of them. Before you follow a Console.app hint, recheck the target, \
            run `safari-browser tab focus` with the same target flags (it changes the tab that the window shows, so an agent should ask the person first), then run `safari-browser dialog list --window-id 71`. If the \
            command failed, try it again only if it is safe to repeat: it may have taken effect.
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
        let printed = try await Self.captured(STDERR_FILENO) {
            code = await Self.command(["js", "1+1", "--window-id", "71", "--tab-in-window", "2"], steps: steps) { source in
                steps.append(Self.operation(source) + ";")
                throw SafariBrowserError.processTimedOut(command: "fixture", seconds: 30)
            }
        }
        // `js` looks for a dialog once for the whole command (#226), so not again after the timeout;
        // `testVisibleDialogAppearingAfterTimeoutTakesPrecedence` has the commands that do.
        XCTAssertEqual(steps.text, "dialog id(71);do JavaScript in tab 2 of window id 71;tab;", "one look for a dialog, one script, one look at the tab")
        XCTAssertEqual(code, 1)
        XCTAssertEqual(printed, """
            Warning: a script of the command ran out of time, and its target was a background tab when checked. Safari \
            may have suspended the tab or be slow to run its scripts, or a pending dialog may be hidden there; this \
            observation does not prove any of them. Before you follow a Console.app hint, recheck the target, \
            run `safari-browser tab focus` with the same target flags (it changes the tab that the window shows, so an agent should ask the person first), then run `safari-browser dialog list --window-id 71`. If the \
            command failed, try it again only if it is safe to repeat: it may have taken effect.
            Error: Process timed out after 30 seconds: fixture
            Hint: if this recurs, check Console.app for System Events or Apple Event dispatcher issues.\n
            """)
    }

    // spectra-scenario: background-tab-diagnostics / A clean-up step times out / the slot of a large result
    /// `js --large` has its result and only the removal of its slot runs out of time: the command succeeds, and the
    /// warning does not say that it failed. No writer is given to that step, so this is also the way without one.
    func testACleanUpThatTimesOutDoesNotReadAsAFailedCommand() async throws {
        let steps = ExecSubprocessOutputTests.Output(), page = FakePage()
        var code: Int32 = -1
        var printed = ""
        let result = try await Self.captured(STDOUT_FILENO) {
            printed = try await Self.captured(STDERR_FILENO) {
                code = await Self.command(["js", "--large", "1+1", "--window-id", "71", "--tab-in-window", "2"], steps: steps) { source in
                    if source.contains("do JavaScript \"delete window.") { throw SafariBrowserError.processTimedOut(command: "fixture", seconds: 30) }
                    return try page.respond(source)
                }
            }
        }
        XCTAssertEqual(code, 0, printed)
        XCTAssertEqual(result, "2\n")
        XCTAssertEqual(printed, """
            Warning: a script of the command ran out of time, and its target was a background tab when checked. Safari \
            may have suspended the tab or be slow to run its scripts, or a pending dialog may be hidden there; this \
            observation does not prove any of them. Before you follow a Console.app hint, recheck the target, \
            run `safari-browser tab focus` with the same target flags (it changes the tab that the window shows, so an agent should ask the person first), then run `safari-browser dialog list --window-id 71`. If the \
            command failed, try it again only if it is safe to repeat: it may have taken effect.\n
            """)
    }

    // spectra-scenario: background-tab-diagnostics / Empty background text / get text reads nothing
    func testTheTextCommandOnATabWithoutTextSucceedsWithAHint() async throws {
        let steps = ExecSubprocessOutputTests.Output()
        var code: Int32 = -1
        var printed = ""
        let result = try await Self.captured(STDOUT_FILENO) {
            printed = try await Self.captured(STDERR_FILENO) {
                code = await Self.command(["get", "text", "--window-id", "71", "--tab-in-window", "2"], steps: steps) { source in
                    steps.append(Self.operation(source) + ";")
                    return source.contains("s.len") ? "0" : ""
                }
            }
        }
        XCTAssertEqual(code, 0)
        XCTAssertEqual(result, "\n", "the empty text, as a line")
        XCTAssertEqual(steps.text, "dialog id(71);get text of tab 2 of window id 71;dialog id(71);tab;"
            + String(repeating: "do JavaScript in tab 2 of window id 71;", count: 3), "the read, the look at the tab, then the page's own text")
        XCTAssertEqual(printed, """
            Warning: the resolved target was in the background when checked. A pending dialog \
            may be hidden; this observation does not prove that a dialog exists. Recheck the \
            target, run `safari-browser tab focus` with the same target flags (it changes the tab that the window shows, so an agent should ask the person first), then run `safari-browser dialog list --window-id 71`.\n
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
            target, run `safari-browser tab focus` with the same target flags (it changes the tab that the window shows, so an agent should ask the person first), then run `safari-browser dialog list --window-id 71`.\n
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
        let steps = ExecSubprocessOutputTests.Output()
        let context = DaemonRequestContext(probe: { _ in steps.append("dialog;"); return sequence.next() }, environment: [:])
        do {
            _ = try await DaemonRequestContext.$current.withValue(context) {
                try await DaemonRequestContext.$appleScriptRunner.withValue({ _ in
                    steps.append("script;")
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
        XCTAssertEqual(steps.text, "dialog;script;dialog;", "the second look is after the script ran out of time")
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

    /// What a script does and to which object, for each JavaScript and each read of text in it: a script that names
    /// the right tab and works on another one reads differently here. A script with neither comes back whole. The
    /// question whether the page is hidden (#321), which goes along with a read, is left out.
    private static func operation(_ source: String) -> String {
        let javaScript = #"do JavaScript "(?:[^"\\]++|\\.)*+" in "#
        let short = source.replacingOccurrences(of: javaScript, with: "do JavaScript in ", options: .regularExpression)
            .replacingOccurrences(of: "set _r to text of ", with: "get text of ")
        let found = short.split(separator: "\n").filter { !$0.contains("set _v to do JavaScript in ") }.compactMap { line in
            line.range(of: #"(do JavaScript in|get text of) .*"#, options: .regularExpression).map { String(line[$0]) }
        }
        return found.isEmpty ? source : found.joined(separator: "+")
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
                // Written out here: the product's own script would agree with itself about a wrong window.
                guard source.contains("tell window id 71\n"), source.contains("URL of tab 2\n") else { return "" }
                steps.append("tab;")
                return "1\u{1d}3\u{1d}https://fixture/"
            }) {
                await CLIExecution.execute(arguments: arguments, mode: .persistent, environment: [:],
                                           dialogProbe: { steps.append("dialog \($0);"); return .clear })
            }
        }
    }

    /// What `body` writes to `stream` (standard output or error) of the process. Tests of one process run one after
    /// the other, so nothing else writes there.
    private static func captured(_ stream: Int32, _ body: () async throws -> Void) async throws -> String {
        func checked(_ result: Int32) throws -> Int32 {
            if result < 0 { throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) }
            return result
        }
        var path = Array((NSTemporaryDirectory() + "captured-XXXXXX").utf8CString)
        let fd = try checked(mkstemp(&path))
        defer { close(fd); unlink(path) }
        let saved = try checked(dup(stream))
        defer { close(saved) }
        fflush(nil)
        _ = try checked(dup2(fd, stream))
        let outcome: Result<Void, any Error>
        do { outcome = .success(try await body()) } catch { outcome = .failure(error) }
        fflush(nil)
        _ = try checked(dup2(saved, stream))
        try outcome.get()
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
