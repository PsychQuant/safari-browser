import XCTest
@testable import SafariBrowser

/// #67 — `UploadCommand.staleDialogGuidance` detects the stale native
/// file-dialog signature (the dialog is visible but rejecting keystrokes after
/// a prior aborted attempt — the Cmd+Shift+G "Go to Folder" panel never
/// appears) and returns actionable recovery guidance. Pure-function coverage;
/// the live stale-state behavior needs a real Safari + file dialog to
/// reproduce, so only the rewrap logic is unit-tested here.
final class UploadGuidanceTests: XCTestCase {

    func testGuidanceForGoToFolderTimeout() {
        let err = "AppleScript error: 2741:2747: execution error: "
            + "Go to Folder panel did not appear within 10 seconds (-2700)"
        guard let g = UploadCommand.staleDialogGuidance(forErrorText: err) else {
            return XCTFail("expected guidance for the Go-to-Folder stale-dialog timeout")
        }
        XCTAssertTrue(g.contains("Esc"), "should suggest dismissing the dialog")
        XCTAssertTrue(g.contains("drag-and-drop"), "should suggest the drag-drop fallback")
        XCTAssertTrue(g.contains("#24"), "should note the --js 10 MB cap")
    }

    func testGuidanceForFileDialogTimeout() {
        XCTAssertNotNil(UploadCommand.staleDialogGuidance(
            forErrorText: "File dialog did not appear within 10 seconds"))
    }

    // spectra-scenario: file-upload / The time runs out in the file dialog / what is said then
    /// A timeout says nothing of what the dialog did: it stays a timeout, and the advice comes on stderr. Run through the
    /// steps of the command itself.
    func testATimeoutInTheDialogSaysThatItMayStillBeOpen() async {
        let timeout = SafariBrowserError.processTimedOut(command: "/usr/bin/osascript", seconds: 60)
        let daemon = DaemonClient.Error.requestOutcomeUnknown(DaemonClient.Error.timedOut)
        for (inTheClick, error, said, texts) in [
            (false, timeout, "The time ran out while the file dialog was being used:", ["Process timed out after 60 seconds: /usr/bin/osascript"]),
            (true, timeout, "Safari did not answer in time when the file field was clicked:", ["Process timed out after 60 seconds: /usr/bin/osascript"]),
            (true, daemon, "Safari did not answer in time when the file field was clicked:", [daemon.localizedDescription]),
            (false, SafariBrowserError.appleScriptFailed("File dialog did not appear within 10 seconds"), nil, ["File dialog did not appear within 10 seconds", "Recover by either"]),
            (false, SafariBrowserError.appleScriptFailed("Safari lost focus after activate"), nil, ["Safari lost focus after activate"]),
            (true, SafariBrowserError.elementNotFound("#f"), nil, ["#f"]),
        ] as [(Bool, any Error, String?, [String])] {
            var printed: [String] = []
            do {
                try await UploadCommand.runNativeUploadEffects(
                    UploadCommand.nativeUploadEffects(selector: "#f", path: "/a", window: 1), jsTarget: .windowIndex(1), warn: { printed.append($0) },
                    runJS: { _, _ in if inTheClick { throw error }; return "OK" }, runScript: { _ in throw error })
                XCTFail("the error is passed on")
            } catch let thrown {
                for text in texts { XCTAssertTrue(thrown.localizedDescription.contains(text), "\(thrown)") }
                XCTAssertEqual(type(of: thrown) == DaemonClient.Error.self, type(of: error) == DaemonClient.Error.self)
            }
            // The first line is the warning that the keyboard will be used.
            XCTAssertEqual(printed.count, said == nil ? 1 : 2, "\(printed)")
            if let said {
                XCTAssertTrue(printed.last?.hasPrefix(said + " the file dialog of Safari may be open.\nBefore another try") == true, "\(printed)")
                XCTAssertTrue(printed.last?.contains("press Esc") == true && printed.last?.hasSuffix("\n") == true, "\(printed)")
            }
        }
    }

    /// Before the field is clicked there is no dialog: only the two steps speak of one.
    func testNothingBeforeTheClickSpeaksOfADialog() throws {
        let source = try String(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../Sources/SafariBrowser/Commands/UploadCommand.swift").standardized, encoding: .utf8)
        XCTAssertEqual(source.components(separatedBy: "withDialogGuidance(\"").count - 1, 2)
        XCTAssertEqual(source.components(separatedBy: "dialogAfterTimeout").count - 1, 3, "the text itself, and the two kinds of timeout")
    }

    func testNoGuidanceForUnrelatedError() {
        XCTAssertNil(UploadCommand.staleDialogGuidance(
            forErrorText: "Element not found: input[type=file]"))
    }

    func testNoGuidanceForFocusRaceAbort() {
        // The #15 focus-race abort is the FIRST-attempt failure, distinct from
        // the stale-dialog retry loop — must NOT trigger stale-dialog guidance.
        XCTAssertNil(UploadCommand.staleDialogGuidance(
            forErrorText: "Safari lost focus after activate — aborting to avoid sending keystrokes"))
    }
}
