import XCTest
@testable import SafariBrowser

final class FileDialogDiagnosticsTests: XCTestCase {
    private final class Capture: @unchecked Sendable {
        private let lock = NSLock()
        private var storage: [String] = []
        func append(_ value: String) { lock.lock(); defer { lock.unlock() }; storage.append(value) }
        var values: [String] { lock.lock(); defer { lock.unlock() }; return storage }
    }

    /// The scripts of these tests only write to the log, so they run for real.
    @discardableResult
    private func reallyRun(_ script: String, timeout: TimeInterval = SafariBridge.defaultProcessTimeout,
                           warnWriter: (@Sendable (String) -> Void)? = nil) async throws -> String {
        try await SafariBridge.$fileDialogStandIn.withValue(nil) {
            try await SafariBridge.runFileDialogScript(script, timeout: timeout, warnWriter: warnWriter)
        }
    }

    /// Any other test that gets as far as a file dialog fails there, and nothing happens on the Mac that runs it (#544).
    func testInATestTheScriptOfAFileDialogDoesNotRun() async {
        let file = NSTemporaryDirectory() + "sb-dialog-\(UUID().uuidString)"
        defer { try? FileManager.default.removeItem(atPath: file) }
        do {
            try await SafariBridge.runFileDialogScript("do shell script \"touch \" & quoted form of \"\(file)\"")
            XCTFail("the script ran")
        } catch { XCTAssertTrue(error is SafariBridge.FileDialogInATest, "\(error)") }
        XCTAssertFalse(FileManager.default.fileExists(atPath: file))
    }

    /// The script as it is, with a variable for the clipboard and without the keys and the panels.
    private func withoutADialog(focus: Bool = true, panelCloses: Bool = true, confirm: String) -> String {
        var script = SafariBridge.fileDialogNavigationScript(path: "/tmp/the file.txt")
        for (old, new) in [("set oldClip to the clipboard", "set oldClip to clip"), ("set the clipboard to", "set clip to"),
                           ("if not frontmost then\n", "if \(!focus) then\n"), ("keystroke \"g\" using {command down, shift down}", ""),
                           ("keystroke \"v\" using command down", "log \"pasted \" & clip"), ("keystroke return", ""),
                           ("repeat until exists sheet 1 of sheet 1 of front window", "repeat until true"),
                           ("repeat until not (exists sheet 1 of sheet 1 of front window)", "repeat until \(panelCloses)"),
                           ("set maxWait to 10", "set maxWait to 900"), (SafariBridge.fileDialogConfirmationScript(), confirm)] {
            XCTAssertTrue(script.contains(old), "the script has it no more: \(old)")
            script = script.replacingOccurrences(of: old, with: new)
        }
        return "set clip to \"mine\"\ntry\n\(script)\non error e\nlog \"failed \" & e\nend try\nlog \"at the end \" & clip"
    }

    // spectra-scenario: file-upload / Clipboard preserved during upload / when it is put back
    func testTheClipboardIsBackBeforeTheFileIsConfirmedAndIsNotWrittenTwice() async throws {
        let pasted = "pasted /tmp/the file.txt", taken = FileDialogDiagnostics.clipboardTaken, back = FileDialogDiagnostics.clipboardBack
        for (what, script, said) in [
            ("all goes well", withoutADialog(confirm: "log \"confirm \" & clip"), [taken, pasted, back, "confirm mine", "at the end mine"]),
            // The person copied something meanwhile, and then the confirmation fails.
            ("a new clip", withoutADialog(confirm: "set clip to \"new\"\nerror \"no button\""), [taken, pasted, back, "failed no button", "at the end new"]),
            ("Safari is not in front", withoutADialog(focus: false, confirm: ""), ["failed Safari lost focus before keystrokes — aborting to avoid sending keys to wrong application", "at the end mine"]),
        ] {
            let captured = Capture()
            try await SafariBridge.runShell("/usr/bin/osascript", ["-e", script], stderrWriter: { captured.append($0) })
            XCTAssertEqual(captured.values.joined().split(separator: "\n").map(String.init), said, what)
            // None of it is about a clipboard that was lost, and the lines about it are not for the person.
            let shown = Capture()
            try await reallyRun(script, warnWriter: { shown.append($0) })
            XCTAssertEqual(shown.values.count, 1, "\(what): \(shown.values)")
            XCTAssertTrue(shown.values.joined().contains("at the end") && !shown.values.joined().contains(taken) && !shown.values.joined().contains(back), "\(what): \(shown.values)")
        }
    }

    /// The error of `osascript` is all that it wrote, so what the script says to this program would be in it.
    // spectra-scenario: file-upload / Clipboard preserved during upload / when a step after that fails
    func testTheErrorOfAFailedScriptHasNothingAboutTheClipboard() async throws {
        let script = withoutADialog(confirm: "error \"no button\"").replacingOccurrences(of: "log \"failed \" & e", with: "error e")
        do {
            try await reallyRun(script, warnWriter: { _ in })
            XCTFail("the script fails")
        } catch SafariBrowserError.appleScriptFailed(let message) {
            XCTAssertTrue(message.contains("no button"), message)
            XCTAssertFalse(message.contains(FileDialogDiagnostics.clipboardTaken) || message.contains(FileDialogDiagnostics.clipboardBack), message)
        }
    }

    // spectra-scenario: file-upload / Clipboard preserved during upload / when the time is over
    func testAScriptThatIsStoppedWithThePathInTheClipboardIsSaid() async throws {
        let script = withoutADialog(panelCloses: false, confirm: "")
        for limit in Self.limits.dropFirst() {
            let captured = Capture()
            do {
                try await reallyRun(script, timeout: limit, warnWriter: { captured.append($0) })
                return XCTFail("Expected timeout")
            } catch let error as SafariBrowserError {
                guard case .processTimedOut = error else { return XCTFail("Wrong error: \(error)") }
                if captured.values.isEmpty, limit != Self.limits.last { continue }
                XCTAssertTrue(captured.values.last?.contains("What was in the clipboard before is lost") == true, "\(captured.values)")
                return
            }
        }
    }

    /// In the program itself nothing takes the place of the script (#567).
    func testOutsideOfATestTheScriptOfAFileDialogRuns() throws {
        XCTAssertNil(SafariBridge.defaultFileDialogStandIn(inATest: false))
        XCTAssertNotNil(SafariBridge.defaultFileDialogStandIn(inATest: true))
        // What the program itself starts with cannot be seen from a test, where the class is there. So the line is read.
        let source = try String(contentsOfFile: "Sources/SafariBrowser/SafariBridge.swift", encoding: .utf8)
        XCTAssertEqual(source.components(separatedBy: "@TaskLocal static var fileDialogStandIn = defaultFileDialogStandIn(inATest: NSClassFromString(\"XCTestCase\") != nil)\n").count, 2)
    }

    func testLargeStderrBeforeStdoutDoesNotBlockCompletion() async throws {
        let result = try await SafariBridge.runShell(
            "/usr/bin/awk", ["BEGIN { for (i = 0; i < 20000; i++) print \"confirmation diagnostic\" > \"/dev/stderr\"; print \"completed\" }"],
            timeout: 60)
        XCTAssertEqual(result, "completed")
    }

    func testLargeBothPipesArePreservedWhenWriterRequested() async throws {
        let captured = Capture()
        let result = try await SafariBridge.runShell(
            "/usr/bin/awk", ["BEGIN { for (i = 0; i < 20000; i++) { print \"diagnostic\" > \"/dev/stderr\"; print \"output\" } }"],
            timeout: 60, stderrWriter: { captured.append($0) })
        XCTAssertEqual(result, String(repeating: "output\n", count: 20000).dropLast().description)
        XCTAssertEqual(captured.values, [String(repeating: "diagnostic\n", count: 20000)])
    }

    func testSuccessfulAppleScriptKeepsStdoutAndRelaysLog() async throws {
        let captured = Capture()
        let output = try await reallyRun(
            "log \"confirmation AXPress\"\nreturn \"saved\"", warnWriter: { captured.append($0) })
        XCTAssertEqual(output, "saved")
        XCTAssertEqual(captured.values.count, 1)
        let trace = try XCTUnwrap(captured.values.first)
        XCTAssertTrue(trace.hasPrefix("file dialog trace: "))
        XCTAssertTrue(trace.contains("confirmation AXPress"))
    }

    func testAppleScriptFailureRelaysLogBeforeOriginalError() async throws {
        let captured = Capture()
        do {
            try await reallyRun(
                "log \"attempted confirmation\"\nerror \"confirmation failed\" number 7",
                warnWriter: { captured.append($0) })
            XCTFail("Expected AppleScript failure")
        } catch let error as SafariBrowserError {
            guard case .appleScriptFailed(let message) = error else { return XCTFail("Wrong error: \(error)") }
            XCTAssertTrue(message.contains("confirmation failed"))
            XCTAssertTrue(captured.values.joined().contains("attempted confirmation"))
        }
    }

    /// How long a process that never ends is given. On a busy machine the first can be over before the process has
    /// written anything; the next one is used then (#478). After the last, nothing written is a failure.
    private static let limits: [TimeInterval] = [0.3, 2, 10, 60]

    func testTimeoutRelaysCapturedStderrWithoutChangingCategory() async throws {
        for limit in Self.limits {
            let captured = Capture()
            do {
                try await SafariBridge.runShell("/bin/sh", ["-c", "printf 'before timeout' >&2; exec /bin/sleep 300"],
                                                timeout: limit, stderrWriter: { captured.append($0) })
                return XCTFail("Expected timeout")
            } catch let error as SafariBrowserError {
                guard case .processTimedOut(_, let seconds) = error else { return XCTFail("Wrong error: \(error)") }
                XCTAssertEqual(seconds, max(1, Int(limit)))
                if captured.values.joined().isEmpty, limit != Self.limits.last { continue }
                return XCTAssertEqual(captured.values, ["before timeout"])
            }
        }
    }

    func testSubprocessFailureKeepsCategoryAndUnmodifiedStderr() async throws {
        let captured = Capture()
        do {
            try await SafariBridge.runShell("/bin/sh", ["-c", "printf 'diagnostic\\n' >&2; exit 7"],
                                            stderrWriter: { captured.append($0) })
            XCTFail("Expected nonzero exit")
        } catch let error as SafariBrowserError {
            guard case .subprocessFailed(let executable, let message) = error else { return XCTFail("Wrong error: \(error)") }
            XCTAssertEqual(executable, "/bin/sh")
            XCTAssertEqual(message, "diagnostic")
            XCTAssertEqual(captured.values, ["diagnostic\n"])
        }
    }

    func testFileScriptTimeoutAlsoDeliversSafeTrace() async throws {
        for limit in Self.limits.dropFirst() {
            let captured = Capture()
            do {
                try await reallyRun("log \"before file timeout\"\ndelay 300",
                                    timeout: limit, warnWriter: { captured.append($0) })
                return XCTFail("Expected timeout")
            } catch let error as SafariBrowserError {
                guard case .processTimedOut = error else { return XCTFail("Wrong error: \(error)") }
                if captured.values.isEmpty, limit != Self.limits.last { continue }
                XCTAssertEqual(captured.values.count, 1)
                let trace = try XCTUnwrap(captured.values.first, "nothing was logged within \(limit) s")
                XCTAssertTrue(trace.contains("before file timeout"))
                return XCTAssertTrue(trace.hasPrefix("file dialog trace: "))
            }
        }
    }

    func testDaemonCapturesFileTraceButOrdinaryRunShellRemainsSilent() async throws {
        let context = DaemonRequestContext()
        try await DaemonRequestContext.$current.withValue(context) {
            let ordinary = try await SafariBridge.runShell("/bin/sh", ["-c", "printf 'unrelated' >&2; printf 'ok'"])
            XCTAssertEqual(ordinary, "ok")
            XCTAssertTrue(context.diagnostics.isEmpty)
            _ = try await reallyRun("log \"file operation\"\nreturn \"ok\"")
        }
        XCTAssertEqual(context.diagnostics.count, 1)
        XCTAssertTrue(try XCTUnwrap(context.diagnostics.first).contains("file operation"))
    }

    func testCustomWriterTakesPrecedenceOverDaemonContext() async throws {
        let context = DaemonRequestContext()
        let captured = Capture()
        try await DaemonRequestContext.$current.withValue(context) {
            _ = try await reallyRun("log \"file operation\"",
                                    warnWriter: { captured.append($0) })
        }
        XCTAssertTrue(context.diagnostics.isEmpty)
        XCTAssertEqual(captured.values.count, 1)
    }

    func testTraceEscapesControlSequencesAndRendersOnlyOneLine() throws {
        let line = try XCTUnwrap(FileDialogDiagnostics.trace("name\u{1B}[2J\nnext\t\u{202E}name\u{7}\r"))
        XCTAssertEqual(line.filter { $0 == "\n" }.count, 1)
        XCTAssertFalse(line.contains("\u{1B}"))
        XCTAssertFalse(line.contains("\u{202E}"))
        XCTAssertTrue(line.contains("\\u{1B}[2J\\nnext\\t\\u{202E}name\\u{7}\\r"))
    }

    func testTraceBoundsRenderedScalarsIncludingCombiningMarksAndSignalsTruncation() throws {
        for raw in [String(repeating: "\u{1B}", count: 5000), "a" + String(repeating: "\u{301}", count: 5000)] {
            let line = try XCTUnwrap(FileDialogDiagnostics.trace(raw))
            XCTAssertLessThanOrEqual(line.unicodeScalars.count, 4096)
            XCTAssertTrue(line.hasSuffix("…[truncated]\n"))
        }
        XCTAssertNil(FileDialogDiagnostics.trace(""))
    }
}
