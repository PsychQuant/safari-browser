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
        let daemon = DaemonClient.Error.requestOutcomeUnknown(DaemonClient.Error.timedOut), gone = DaemonClient.Error.requestOutcomeUnknown("connection closed")
        let inTheScript = "The time ran out while the file dialog was being used:", inTheClick = "Safari did not answer in time when the file field was clicked:"
        for (click, script, said, error) in [
            ("OK", timeout, inTheScript, timeout.localizedDescription),
            (timeout, nil, inTheClick, timeout.localizedDescription),
            (daemon, nil, inTheClick, daemon.localizedDescription),
            (gone, nil, nil, gone.localizedDescription), // not a matter of time
            ("OK", SafariBrowserError.appleScriptFailed("File dialog did not appear within 10 seconds"), nil, nil),
            ("OK", SafariBrowserError.appleScriptFailed("Safari lost focus after activate"), nil, SafariBrowserError.appleScriptFailed("Safari lost focus after activate").localizedDescription),
            ("NOT_FOUND", nil, nil, SafariBrowserError.elementNotFound("#f").localizedDescription),
        ] as [(any Sendable, (any Error)?, String?, String?)] {
            var printed: [String] = []
            do {
                try await UploadCommand.runNativeUploadEffects(
                    UploadCommand.nativeUploadEffects(selector: "#f", path: "/a", window: 1), jsTarget: .windowIndex(1), warn: { printed.append($0) },
                    runJS: { _, _ in if let error = click as? any Error { throw error }; return click as! String },
                    runScript: { _ in
                        guard let script else { return XCTFail("the click failed: nothing is typed") }
                        throw script
                    })
                XCTFail("the error is passed on")
            } catch let thrown {
                if let error { XCTAssertEqual(thrown.localizedDescription, error) } else {
                    for text in ["File dialog did not appear within 10 seconds", "Recover by either"] { XCTAssertTrue(thrown.localizedDescription.contains(text), "\(thrown)") }
                }
                let isTimeout = if case SafariBrowserError.processTimedOut = thrown { true } else { (thrown as? DaemonClient.Error)?.isTimeout == true }
                XCTAssertEqual(isTimeout, said != nil, "\(thrown)")
            }
            // The first line is the warning that the keyboard will be used.
            XCTAssertEqual(printed.count, said == nil ? 1 : 2, "\(printed)")
            if let said {
                XCTAssertTrue(printed.last?.hasPrefix(said + " the file dialog of Safari may be open.\nBefore another try") == true, "\(printed)")
                XCTAssertTrue(printed.last?.contains("press Esc") == true && printed.last?.hasSuffix("\n") == true, "\(printed)")
            }
        }
    }

    private final class Looks: @unchecked Sendable {
        private let lock = NSLock()
        private var count = 0
        func next() -> Int { lock.withLock { count += 1; return count } }
    }

    /// With a daemon the error says that the click may have been carried out, and stays. The dialog that is seen has a line
    /// of its own (#489), and the advice about the file dialog stays: the look can take that one for a dialog of the page.
    // spectra-scenario: file-upload / The time runs out in the file dialog / a dialog of the page in the click, with a daemon
    func testWithADaemonTheClickKeepsItsTimeoutAndBothLinesAreSaid() async {
        let looks = Looks()
        var printed: [String] = []
        let context = DaemonRequestContext(probe: { _ in
            looks.next() == 1 ? .clear : .present(.init(message: "Which kind of file?", buttons: ["OK"]))
        }, environment: [:])
        do {
            try await DaemonRequestContext.$current.withValue(context) {
                try await DaemonRequestContext.$appleScriptRunner.withValue({ script in
                    guard script.contains("do JavaScript") else { return "101" }
                    throw DaemonClient.Error.requestOutcomeUnknown(DaemonClient.Error.timedOut)
                }) {
                    try await UploadCommand.runNativeUploadEffects(
                        UploadCommand.nativeUploadEffects(selector: "#f", path: "/a", window: 1), jsTarget: .windowIndex(1), warn: { printed.append($0) },
                        runJS: { try await SafariBridge.doJavaScript($0, target: $1) }, runScript: { _ in XCTFail("the click failed") })
                }
            }
            XCTFail("the error is passed on")
        } catch let error as DaemonClient.Error { XCTAssertTrue(error.isTimeout, "\(error)") } catch { XCTFail("\(error)") }
        XCTAssertTrue(context.diagnostics.contains { $0.contains("BLOCKING DIALOG") }, "\(context.diagnostics)")
        XCTAssertTrue(printed.contains { $0.contains("the file dialog of Safari may be open") }, "\(printed)")
    }

    /// Code of the page can open a dialog of its own in the click. The look after the timeout sees it, and then what blocks
    /// the page is known. Through the bridge, which is what looks.
    // spectra-scenario: file-upload / The time runs out in the file dialog / a dialog of the page in the click
    func testADialogOfThePageInTheClickIsNamed() async {
        for sees in [true, false] {
            let looks = Looks()
            var printed: [String] = []
            do {
                try await DaemonRequestContext.$current.withValue(DaemonRequestContext(probe: { _ in
                    looks.next() == 1 || !sees ? .clear : .present(.init(message: "Which kind of file?", buttons: ["OK"]))
                }, environment: [:])) {
                    try await DaemonRequestContext.$appleScriptRunner.withValue({ script in
                        guard script.contains("do JavaScript") else { return "101" }
                        throw SafariBrowserError.processTimedOut(command: "/usr/bin/osascript", seconds: 30)
                    }) {
                        try await UploadCommand.runNativeUploadEffects(
                            UploadCommand.nativeUploadEffects(selector: "#f", path: "/a", window: 1), jsTarget: .windowIndex(1), warn: { printed.append($0) },
                            runJS: { try await SafariBridge.doJavaScript($0, target: $1) }, runScript: { _ in XCTFail("the click failed") })
                    }
                }
                XCTFail("the error is passed on")
            } catch SafariBrowserError.javaScriptDialogBlocking(let message, let buttons) {
                XCTAssertTrue(sees); XCTAssertEqual(message, "Which kind of file?"); XCTAssertEqual(buttons, ["OK"])
            } catch SafariBrowserError.processTimedOut { XCTAssertFalse(sees) } catch { XCTFail("\(error)") }
            XCTAssertEqual(printed.contains { $0.contains("the file dialog of Safari may be open") }, !sees, "\(printed)")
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
