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
