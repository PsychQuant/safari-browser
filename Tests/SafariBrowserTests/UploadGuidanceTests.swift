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
                    UploadCommand.nativeUploadEffects(selector: "#f", path: "/a", window: .position(1)), jsTarget: .windowIndex(1), warn: { printed.append($0) },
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
                // How to finish by hand (#548).
                XCTAssertTrue(printed.last?.contains("press Cmd+Shift+G in it\nand paste the file's full path (starting with /)") == true, "\(printed)")
            }
        }
    }

    private final class Looks: @unchecked Sendable {
        private let lock = NSLock()
        private var count = 0
        func next() -> Int { lock.withLock { count += 1; return count } }
    }

    /// The click opens the file dialog, and code of the page can open a dialog of its own in it. The look after the timeout
    /// cannot tell them apart. So the error stays the timeout, a line of its own names what is seen (#489), and the advice
    /// about the file dialog is given (#548). Through the bridge, which is what looks.
    // spectra-scenario: file-upload / The time runs out in the file dialog / a dialog that is seen after the click
    func testADialogThatIsSeenAfterTheClickHasALineAndTheTimeoutStays() async {
        let limit = SafariBrowserError.processTimedOut(command: "/usr/bin/osascript", seconds: 30)
        let daemon = DaemonClient.Error.requestOutcomeUnknown(DaemonClient.Error.timedOut)
        let others = DialogHintWithoutAccessibilityTests().windows(withDialog: [202], listed: [101, 202])
        let seen = BlockingDialogState.present(.init(message: "Which kind of file?", buttons: ["OK"]))
        for (failure, after, before) in [(limit, seen, false), (limit, .clear, false), (limit, .unprobed, false), (daemon, seen, false), (daemon, .clear, false),
                                         (daemon, .unprobed, false), (limit, seen, true), (daemon, seen, true)] as [(any Error, BlockingDialogState, Bool)] {
            let sees = after == seen
            let looks = Looks()
            var printed: [String] = []
            let context = DaemonRequestContext(probe: { key in
                if key == .id(5) { return .present(.init(message: "An earlier one", buttons: ["OK"])) }
                return looks.next() == 1 ? .clear : after
            }, environment: [:])
            // One that the command named at its start and that was closed is not the one after the click.
            if before { XCTAssertEqual(context.gate.check(.id(5)), .present(.init(message: "An earlier one", buttons: ["OK"]))) }
            do {
                try await DaemonRequestContext.$current.withValue(context) {
                    // A look at all windows, which finds a dialog in another one.
                    try await WindowDialogObservation.$provider.withValue({ others }) {
                        try await DaemonRequestContext.$appleScriptRunner.withValue({ script in
                            guard script.contains("do JavaScript") else { return "101" }
                            throw failure
                        }) {
                            try await UploadCommand.runNativeUploadEffects(
                                UploadCommand.nativeUploadEffects(selector: "#f", path: "/a", window: .position(1)), jsTarget: .windowIndex(1), warn: { printed.append($0) },
                                runJS: { try await SafariBridge.doJavaScript($0, target: $1) }, runScript: { _ in XCTFail("the click failed") })
                        }
                    }
                }
                XCTFail("the error is passed on")
            } catch { XCTAssertEqual("\(error)", "\(failure)", "sees \(sees)") }
            let line = context.diagnostics.filter { $0.contains("BLOCKING DIALOG") && !$0.contains("An earlier one") }
            XCTAssertEqual(line.count, sees ? 1 : 0, "\(context.diagnostics)")
            XCTAssertEqual(line.first?.contains("Which kind of file?"), sees ? true : nil, "\(context.diagnostics)")
            // Without one in this window, all windows are looked at, as after the timeout of any other command (#489).
            XCTAssertEqual((context.diagnostics + printed).filter { $0.contains("a dialog is open in window id 202") }.count, sees ? 0 : 1, "\(context.diagnostics)")
            XCTAssertEqual(context.diagnostics.joined().contains("could not inspect"), after == .unprobed, "\(context.diagnostics)")
            XCTAssertTrue(printed.contains { $0.contains("the file dialog of Safari may be open") }, "sees \(sees): \(printed)")
        }
    }

    /// Only the click of the upload is like that: for any other call the dialog that is seen is the error.
    func testTheClickAloneCanOpenADialogOfSafari() async throws {
        for click in [true, false] {
            var during: [Bool] = []
            let effects: [UploadCommand.NativeUploadEffect] = click
                ? [.openDialogByClickingFileInput(selector: "#f", js: "1")] : [.warnOnStderr("a"), .runCombinedScript("b")]
            try await UploadCommand.runNativeUploadEffects(effects, jsTarget: .windowIndex(1), warn: { _ in during.append(SafariBridge.canOpenADialogOfSafari) },
                                                           runJS: { _, _ in during.append(SafariBridge.canOpenADialogOfSafari); return "OK" },
                                                           runScript: { _ in during.append(SafariBridge.canOpenADialogOfSafari) })
            XCTAssertEqual(during, click ? [true] : [false, false])
        }
        XCTAssertFalse(SafariBridge.canOpenADialogOfSafari)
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
