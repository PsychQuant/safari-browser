import XCTest
@testable import SafariBrowser

/// What a native upload says when the time runs out while the file dialog is being used (#67, #489, #518, #548). The field is
/// clicked, and the dialog used, in the worker; the command sees only that no answer came.
final class UploadGuidanceTests: XCTestCase {
    /// `run` stands for the worker; `probe` says what the look at the window finds after it.
    private func upload(probe: @escaping @Sendable (BlockingDialogGate.WindowKey) -> BlockingDialogState = { _ in .clear }, windows: WindowDialogObservation = .unavailable(reason: "test"),
                        failing error: any Error) async throws -> (run: NativeUploadRun, diagnostics: [String]) {
        let context = DaemonRequestContext(probe: probe, environment: [:])
        let command = try UploadCommand.parse(["--native", "#f", "/a"])
        let run = await DaemonRequestContext.$current.withValue(context) {
            await WindowDialogObservation.$provider.withValue({ windows }) {
                await DaemonRequestContext.$appleScriptRunner.withValue({ _ in "101" }) { @MainActor in
                    await NativeUploadRun.of(command, NativeUploadRun.plan(windowID: 101), worker: { _ in throw error })
                }
            }
        }
        return (run, context.diagnostics)
    }

    // spectra-scenario: file-upload / The time runs out in the file dialog / what is said then
    /// A timeout says nothing of what the dialog did: it stays a timeout, and the advice comes on stderr.
    func testATimeoutSaysThatTheDialogMayStillBeOpen() async throws {
        for (error, says) in [(SafariBrowserError.processTimedOut(command: "/usr/bin/worker eyJz", seconds: 60), true),
                              // The worker stops by itself, before its watchdog.
                              (.appleScriptFailed("Error: execution error: Native upload deadline expired (9004)"), true),
                              (.appleScriptFailed("execution error: Safari lost focus during native upload (-2700)"), false),
                              (.appleScriptFailed("Error: execution error: SB_UPLOAD_INPUT_NOT_FOUND (-2700)"), false)] {
            let (run, _) = try await upload(failing: error)
            let isTimeout = if case SafariBrowserError.processTimedOut(let command, let seconds)? = run.error { command == "native file upload" && seconds == 60 } else { false }
            XCTAssertEqual(isTimeout, says, String(describing: run.error))
            // The first line is the warning that comes before everything.
            XCTAssertEqual(run.warnings.count, says ? 2 : 1, "\(run.warnings)")
            guard says else { continue }
            let said = try XCTUnwrap(run.warnings.last)
            XCTAssertTrue(said.hasPrefix("The time ran out while the file dialog was being used: the file dialog of Safari may be open.\nBefore another try"), said)
            XCTAssertTrue(said.contains("press Esc") && said.hasSuffix("\n"), said)
            // How to finish by hand (#548).
            XCTAssertTrue(said.contains("press Cmd+Shift+G in it\nand paste the file's full path (starting with /)"), said)
            // The panel lists the folders above the file first (#596).
            XCTAssertTrue(said.contains("very many entries") && said.contains("a longer --timeout, or a copy of the file in a place that has no such folder above it"), said)
        }
    }

    /// The click opens the file dialog, and code of the page can open a dialog of its own in it. The look after the timeout
    /// cannot tell them apart. So the error stays the timeout, a line of its own names what is seen (#489), and the advice
    /// about the file dialog is given (#548). Through the bridge, which is what looks.
    // spectra-scenario: file-upload / The time runs out in the file dialog / a dialog that is seen after the click
    func testADialogThatIsSeenAfterTheTimeoutHasALineAndTheTimeoutStays() async throws {
        let others = DialogHintWithoutAccessibilityTests().windows(withDialog: [202], listed: [101, 202])
        let seen = BlockingDialogState.present(.init(message: "Which kind of file?", buttons: ["OK"]))
        for after in [seen, .clear, .unprobed] {
            let sees = after == seen
            let (run, diagnostics) = try await upload(probe: { _ in after }, windows: others, failing: SafariBrowserError.processTimedOut(command: "worker", seconds: 60))
            guard case SafariBrowserError.processTimedOut("native file upload", 60)? = run.error else { return XCTFail(String(describing: run.error)) }
            let line = diagnostics.filter { $0.contains("BLOCKING DIALOG") }
            XCTAssertEqual(line.count, sees ? 1 : 0, "\(diagnostics)")
            XCTAssertEqual(line.first?.contains("Which kind of file?"), sees ? true : nil, "\(diagnostics)")
            // Without one in this window, all windows are looked at, as after the timeout of any other command (#489).
            XCTAssertEqual((diagnostics + run.warnings).filter { $0.contains("a dialog is open in window id 202") }.count, sees ? 0 : 1, "\(diagnostics)")
            XCTAssertTrue(run.warnings.contains { $0.contains("the file dialog of Safari may be open") }, "sees \(sees): \(run.warnings)")
        }
    }

    /// The same dialog had a line before the worker began. It is said again: it can be the one that was asked for.
    // spectra-scenario: blocking-dialog-probe / A dialog is named
    func testTheDialogIsNamedAgainAfterTheTimeout() async throws {
        let seen = BlockingDialogState.present(.init(message: "Which kind of file?", buttons: ["OK"]))
        let context = DaemonRequestContext(probe: { _ in seen }, environment: [:])
        let command = try UploadCommand.parse(["--native", "#f", "/a"])
        await DaemonRequestContext.$current.withValue(context) { @MainActor in
            _ = BlockingDialogGate.shared.check(.id(101))
            _ = await NativeUploadRun.of(command, NativeUploadRun.plan(windowID: 101), worker: { _ in throw SafariBrowserError.processTimedOut(command: "worker", seconds: 60) })
        }
        XCTAssertEqual(context.diagnostics.filter { $0.contains("Which kind of file?") }.count, 2, "\(context.diagnostics)")
    }

    /// Before the worker is started there is no dialog: nothing else speaks of one.
    func testOnlyTheTimeoutOfTheWorkerSpeaksOfADialogThatIsOpen() throws {
        let source = try String(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../Sources/SafariBrowser/Commands/UploadCommand.swift").standardized, encoding: .utf8)
        XCTAssertEqual(source.components(separatedBy: "dialogAfterTimeout").count - 1, 2, "the text itself, and the one place that says it")
    }
}
