import ArgumentParser
import Foundation
import XCTest
@testable import SafariBrowser

/// #353: `pdf` and the native `upload` paths name the window they resolved by its id, from the first step to
/// the script that sends keystrokes.
///
/// These tests stop at the script: the export script and the dialog script go straight to `osascript` in the
/// product, and nothing here runs them. What a keystroke does on a real Safari is checked in the acceptance
/// run, not here.
final class WindowLevelNativeDialogTests: XCTestCase {

    private typealias Fake = WindowLevelFakeSafari

    private let uploadPath = "/tmp/window-level-fixture.txt"

    // MARK: pdf

    private func exportPlan(_ flags: [String], fake: Fake) async throws -> PdfCommand.ExportPlan {
        let command = try PdfCommand.parse(["--allow-hid"] + flags + ["/tmp/out.pdf"])
        return try await fake.drive {
            try await command.plannedExport(stagingPath: "/tmp/staging/out.pdf", remaining: { 30 })
        }
    }

    /// Asserts that `needles` occur in `text` in this order.
    private func assertOrder(_ needles: [String], in text: String, file: StaticString = #filePath, line: UInt = #line) {
        var cursor = text.startIndex
        for needle in needles {
            guard let range = text.range(of: needle, range: cursor..<text.endIndex) else {
                return XCTFail("missing, or out of order: \(needle)\n\(text)", file: file, line: line)
            }
            cursor = range.upperBound
        }
    }

    /// The export script's first Safari block (everything it asks Safari before System Events is involved).
    private func openingBlock(of script: String) throws -> String {
        let afterHandlers = try XCTUnwrap(script.range(of: "set pdfEndTime to"))
        let start = try XCTUnwrap(script.range(of: "tell application \"Safari\"", range: afterHandlers.upperBound..<script.endIndex))
        let end = try XCTUnwrap(script.range(of: "end tell", range: start.upperBound..<script.endIndex))
        return String(script[start.lowerBound..<end.upperBound])
    }

    /// Runs that block against `fake` (it contains no keystroke and no System Events statement) and returns
    /// what it did.
    private func runOpeningBlock(of plan: PdfCommand.ExportPlan, on fake: Fake) async throws -> [Fake.Action] {
        let block = try openingBlock(of: plan.script)
        XCTAssertFalse(block.contains("System Events") || block.contains("keystroke"), block)
        _ = try await fake.drive { try await SafariBridge.runAppleScript(block) }
        return fake.actions
    }

    /// The first Safari block of the export script sent before #353 for the front window.
    private static let pdfFrontWindowBlock = """
        tell application "Safari"
            set pdfWindowID to id of window 1
            set pdfPageURL to URL of current tab of window 1
            set index of window 1 to 1
            activate
        end tell
        """

    // spec-example: pdf-export / export script by window id
    func testExportScriptByWindowID() async throws {
        // --window 2: pinned, and the export script names the window by its id from its first statement.
        let pinned = Fake()
        let byNumber = try await exportPlan(["--window", "2"], fake: pinned)
        assertOrder([
            "if not (exists window id 5822) then error \"SB_WINDOW_GONE\" number 9002",
            "set pdfPageURL to URL of current tab of window id 5822",
            "set index of window id 5822 to 1",
            "activate",
        ], in: byNumber.script)
        XCTAssertFalse(byNumber.script.contains("set _t to") || byNumber.script.contains("set current tab"),
                       "a window target says nothing about a tab:\n\(byNumber.script)")
        XCTAssertFalse(Fake.namesAPosition(byNumber.script), byNumber.script)
        XCTAssertFalse(byNumber.switchesTab)
        XCTAssertFalse(pinned.scripts(afterFirst: Fake.isAnchor).contains(where: Fake.namesAPosition), pinned.transcript)
        let pinnedActions = try await runOpeningBlock(of: byNumber, on: pinned)
        XCTAssertEqual(pinnedActions, [.raised(windowID: 5822), .activated])

        // A background tab found by its URL: the switch is inside the script, checked first, before the raise.
        let byURLFake = Fake()
        let byURL = try await exportPlan(["--url", "work.example/a2"], fake: byURLFake)
        assertOrder([
            "if not (exists window id 5822) then error \"SB_WINDOW_GONE\" number 9002",
            "set _t to tab 2 of window id 5822",
            "set pdfPageURL to URL of _t",
            "if pdfPageURL does not contain \"work.example/a2\"",
            "SB_TARGET_CHANGED",
            "set current tab of window id 5822 to _t",
            "set index of window id 5822 to 1",
            "activate",
        ], in: byURL.script)
        XCTAssertTrue(byURL.switchesTab)
        XCTAssertFalse(byURLFake.scripts.contains { $0.contains("set current tab") },
                       "no separate AppleScript switches the tab:\n\(byURLFake.transcript)")
        XCTAssertEqual(byURLFake.actions, [])
        let byURLActions = try await runOpeningBlock(of: byURL, on: byURLFake)
        XCTAssertEqual(byURLActions, [.madeCurrent(windowID: 5822, tab: 2), .raised(windowID: 5822), .activated])

        // The current tab found by its URL: checked all the same, and nothing is made current.
        let currentFake = Fake()
        let byCurrent = try await exportPlan(["--url", "work.example/a1"], fake: currentFake)
        assertOrder([
            "if not (exists window id 5822) then error \"SB_WINDOW_GONE\" number 9002",
            "set _t to tab 1 of window id 5822",
            "set pdfPageURL to URL of _t",
            "if pdfPageURL does not contain \"work.example/a1\"",
            "SB_TARGET_CHANGED",
            "set index of window id 5822 to 1",
        ], in: byCurrent.script)
        // The address is read once: what the owner checks compare with is what passed the check.
        for script in [byURL.script, byCurrent.script] { XCTAssertEqual(script.components(separatedBy: "URL of _t").count - 1, 1, script) }
        // With --first-match the neighbour that matches as well is not exported.
        let firstPlan = try await exportPlan(["--url", "work.example", "--first-match"], fake: Fake())
        var shifted = Fake.threeWindows
        shifted[1].tabs.removeFirst()
        let neighbour = Fake(windows: shifted)
        do {
            _ = try await runOpeningBlock(of: firstPlan, on: neighbour)
            XCTFail("the neighbour was exported")
        } catch SafariBrowserError.appleScriptFailed(let message) {
            XCTAssertTrue(message.contains("SB_TARGET_CHANGED"), message)
            XCTAssertEqual(neighbour.actions, [])
        }
        XCTAssertFalse(byCurrent.switchesTab)
        let byCurrentActions = try await runOpeningBlock(of: byCurrent, on: currentFake)
        XCTAssertEqual(byCurrentActions, [.raised(windowID: 5822), .activated], "tab 1 is current: no tab is made current")

        // …and when that tab shows another URL by the time the script runs, the block stops before the raise.
        let moved = try await exportPlan(["--url", "work.example/a1"], fake: Fake())
        var windows = Fake.threeWindows
        windows[1].tabs[0] = "https://other.example/"
        let changed = Fake(windows: windows)
        do {
            _ = try await runOpeningBlock(of: moved, on: changed)
            XCTFail("the URL check must stop the export")
        } catch SafariBrowserError.appleScriptFailed(let message) {
            XCTAssertTrue(message.contains("SB_TARGET_CHANGED"), message)
            XCTAssertEqual(changed.actions, [], "nothing is switched, raised or activated")
        }

        // A tab named by its position: the same, without the URL check.
        let byPositionFake = Fake()
        let byPosition = try await exportPlan(["--window-id", "5822", "--tab-in-window", "2"], fake: byPositionFake)
        assertOrder([
            "if not (exists window id 5822) then error \"SB_WINDOW_GONE\" number 9002",
            "if (count of tabs of window id 5822) < 2 then error \"SB_TAB_GONE\" number 9003",
            "set _t to tab 2 of window id 5822",
            "set pdfPageURL to URL of _t",
            "set current tab of window id 5822 to _t",
            "set index of window id 5822 to 1",
            "activate",
        ], in: try openingBlock(of: byPosition.script))
        XCTAssertFalse(byPosition.script.contains("SB_TARGET_CHANGED"), byPosition.script)
        let byPositionActions = try await runOpeningBlock(of: byPosition, on: byPositionFake)
        XCTAssertEqual(byPositionActions, [.madeCurrent(windowID: 5822, tab: 2), .raised(windowID: 5822), .activated])

        // The tab the resolution named is gone by the time the script runs (the window is still open): the
        // block stops with the tab-gone marker before anything is switched or raised, and the error a caller
        // reads is a miss on that tab, not Safari's "invalid index".
        var oneTab = Fake.threeWindows
        oneTab[1].tabs.removeLast()
        let shrunk = Fake(windows: oneTab)
        do {
            _ = try await runOpeningBlock(of: byPosition, on: shrunk)
            XCTFail("tab 2 is gone")
        } catch SafariBrowserError.appleScriptFailed(let message) {
            XCTAssertEqual(SafariBridge.appleScriptErrorCode(in: message), 9003, message)
            XCTAssertEqual(shrunk.actions, [], "nothing is switched, raised or activated")
        }
        // What the command makes of that answer is `PdfCommand.runExportScript`, the function `exportNative`
        // calls: only the script's runner and stderr are replaced.
        var tabGoneAdvice: [String] = []
        do {
            try await shrunk.drive {
                try await PdfCommand.runExportScript(
                    byPosition, timeout: 30,
                    run: { script, _ in
                        XCTAssertEqual(script, byPosition.script, "the plan's script is the one that runs")
                        throw SafariBrowserError.appleScriptFailed("42:118: execution error: SB_TAB_GONE (9003)")
                    },
                    warn: { tabGoneAdvice.append($0) })
            }
            XCTFail("expected documentNotFound")
        } catch SafariBrowserError.documentNotFound(let pattern, _) {
            XCTAssertEqual(pattern, "window id 5822 tab 2")
            XCTAssertEqual(tabGoneAdvice, [], "nothing was opened: no advice about a save dialog")
        }

        // No targeting flag: the block sent before.
        let plain = try await exportPlan([], fake: Fake())
        XCTAssertTrue(plain.script.contains(Self.pdfFrontWindowBlock), plain.script)
        XCTAssertFalse(plain.script.contains("SB_WINDOW_GONE"), plain.script)
        XCTAssertFalse(plain.script.contains("SB_TAB_GONE"), plain.script)

        // The script reports that the pinned window is gone: the error a caller reads names `--window 2`.
        do {
            try await pinned.drive {
                try await PdfCommand.runExportScript(
                    byNumber, timeout: 30,
                    run: { _, _ in throw SafariBrowserError.appleScriptFailed("42:118: execution error: SB_WINDOW_GONE (9002)") },
                    warn: { _ in XCTFail("no advice after a miss") })
            }
            XCTFail("expected documentNotFound")
        } catch SafariBrowserError.documentNotFound(let pattern, _) {
            XCTAssertEqual(pattern, "window 2 (window id 5822 at command start)")
        }
        // Under --profile the miss of the export script is worded for the profile, as the other steps word it.
        let scopedFake = Fake()
        let scopedPlan = try await exportPlan(["--window-id", "5822", "--profile", "Work"], fake: scopedFake)
        var remaining = Fake.threeWindows
        remaining.removeAll { $0.id == 5822 }
        do {
            try await Fake(windows: remaining).drive {
                try await PdfCommand.runExportScript(
                    scopedPlan, timeout: 30,
                    run: { _, _ in throw SafariBrowserError.appleScriptFailed("execution error: SB_WINDOW_GONE (9002)") },
                    warn: { _ in })
            }
            XCTFail("expected documentNotFound")
        } catch SafariBrowserError.documentNotFound(let pattern, let entries) {
            XCTAssertEqual(pattern, "window id 5822 (profile: \"Work\")")
            XCTAssertEqual(entries, ["window id 6933: https://work.example/b1"])
        }
    }

    func testTheOwnerChecksOfTheExportScriptStillCompareIDs() throws {
        let script = PdfCommand.exportScript(path: "/tmp/staging/out.pdf", window: .id(5822))
        XCTAssertTrue(script.contains("if id of front window is not expectedID then error"), script)
        XCTAssertTrue(script.contains("set pdfWindowID to 5822"), script)
        // Safari's `front window` is named only inside the owner check.
        let handlerEnd = try XCTUnwrap(script.range(of: "end verifyPDFOwner"))
        let afterHandler = script[handlerEnd.upperBound...]
        let systemEvents = try XCTUnwrap(afterHandler.range(of: "tell application \"System Events\""))
        XCTAssertFalse(afterHandler[..<systemEvents.lowerBound].contains("front window"),
                       "the opening Safari block must not name the front window")
    }

    /// The "the save dialog may still be open" advice follows only an error after which it can be: a target
    /// that was never found, or that changed before the script did anything, opened no dialog.
    // spec-example: pdf-export / save-dialog advice after a failed export
    func testTheSaveDialogAdviceFollowsOnlyAnErrorThatCanLeaveOneOpen() {
        XCTAssertFalse(PdfCommand.needsRecoveryAdvice(
            after: SafariBrowserError.documentNotFound(pattern: "window 9", availableDocuments: [])))
        XCTAssertFalse(PdfCommand.needsRecoveryAdvice(
            after: SafariBrowserError.targetChangedBeforeActing(expected: "window id 5822 tab 2")))
        // The owner check's own error, before or after the save sheet is on screen: the advice is printed.
        XCTAssertTrue(PdfCommand.needsRecoveryAdvice(after: SafariBrowserError.appleScriptFailed(
            "execution error: PDF target window changed; cancel the save dialog before retrying (-2700)")))
        XCTAssertTrue(PdfCommand.needsRecoveryAdvice(
            after: SafariBrowserError.appleScriptFailed("execution error: Save dialog did not appear (-2700)")))
        XCTAssertTrue(PdfCommand.needsRecoveryAdvice(after: CancellationError()))
        XCTAssertTrue(PdfCommand.needsRecoveryAdvice(
            after: SafariBrowserError.processTimedOut(command: "osascript", seconds: 30)), "a timeout")
    }

    /// The same four rows through `runExportScript`, the function the command calls: what reaches stderr.
    func testTheExportWrapperPrintsTheAdviceOnlyAfterAnErrorThatCanLeaveADialogOpen() async throws {
        let fake = Fake()
        let plan = try await exportPlan(["--url", "work.example/a2"], fake: fake)
        func advice(after message: String) async -> (error: Error?, printed: [String]) {
            var printed: [String] = []
            do {
                try await fake.drive {
                    try await PdfCommand.runExportScript(
                        plan, timeout: 30, run: { _, _ in throw SafariBrowserError.appleScriptFailed(message) }, warn: { printed.append($0) })
                }
                return (nil, printed)
            } catch {
                return (error, printed)
            }
        }
        let gone = await advice(after: "execution error: SB_WINDOW_GONE (9002)")
        guard case SafariBrowserError.documentNotFound? = gone.error else { return XCTFail("\(String(describing: gone.error))") }
        XCTAssertEqual(gone.printed, [])
        let changed = await advice(after: "execution error: SB_TARGET_CHANGED (9001)")
        guard case SafariBrowserError.targetChangedBeforeActing(let expected, let stage)? = changed.error else {
            return XCTFail("\(String(describing: changed.error))")
        }
        XCTAssertEqual(stage, .beforeAnyAction, "pdf raises this error only before any action")
        XCTAssertTrue(expected.contains("window id 5822 tab 2"), expected)
        XCTAssertEqual(changed.printed, [])
        let owner = await advice(after: "execution error: PDF target window changed; cancel the save dialog before retrying (-2700)")
        guard case SafariBrowserError.appleScriptFailed? = owner.error else { return XCTFail("\(String(describing: owner.error))") }
        XCTAssertEqual(owner.printed, [PdfCommand.recoveryAdvice])
        let other = await advice(after: "execution error: Save dialog did not appear (-2700)")
        XCTAssertEqual(other.printed, [PdfCommand.recoveryAdvice])
        // A run that succeeds prints nothing and runs the plan's script once.
        var ran: [String] = []
        try await fake.drive {
            try await PdfCommand.runExportScript(plan, timeout: 30, run: { script, _ in ran.append(script) }, warn: { _ in XCTFail("no advice") })
        }
        XCTAssertEqual(ran, [plan.script])
    }

    /// A shape check, not a proof (`run()` needs a GUI session and the keyboard): the advice line is written
    /// only inside the `needsRecoveryAdvice` branch.
    func testTheSaveDialogAdviceIsWrittenOnlyInsideItsCheck() throws {
        let source = try String(contentsOfFile: "Sources/SafariBrowser/Commands/PdfCommand.swift", encoding: .utf8)
        let lines = source.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        let advice = lines.indices.filter { lines[$0].contains("PDF native export failed; inspect Safari") }
        XCTAssertEqual(advice.count, 1, "the advice text is written in one place")
        XCTAssertEqual(lines[try XCTUnwrap(advice.first) - 1], "static let recoveryAdvice =")
        let uses = lines.filter { $0.contains("recoveryAdvice") && !$0.hasPrefix("static let") }
        XCTAssertEqual(uses, ["if needsRecoveryAdvice(after: error) { warn(recoveryAdvice) }"], "and printed in one place, inside its check")
        XCTAssertTrue(source.contains("try await Self.runExportScript(plan, timeout: try deadline.remaining())"),
                      "exportNative runs the script through the wrapper the tests run")
    }

    // MARK: upload

    private struct Upload {
        let plan: UploadCommand.NativeUploadPlan
        let notices: [String]
        let warnings: [String]
        let request: NativeUploadRequest
        var script: String { request.makeScript() }
    }

    private func planned(_ flags: [String], fake: Fake, notice: (String) -> Void = { _ in }) async throws -> (UploadCommand, UploadCommand.NativeUploadPlan) {
        let command = try UploadCommand.parse(["--native", "input[type=file]", uploadPath] + flags)
        return (command, try await fake.drive { try await command.nativeUploadPlan(expandedPath: self.uploadPath, notice: notice) })
    }

    /// Plans a native upload against `fake`, then runs it with `UploadCommand.runNativeUpload`, the function
    /// the command itself calls: only the System Events probe, the worker, the clipboard and stderr are
    /// replaced, so what the worker is asked for and how a failed check is reported are the product's.
    private func upload(_ flags: [String], fake: Fake) async throws -> Upload {
        var notices: [String] = []
        let (command, plan) = try await planned(flags, fake: fake, notice: { notices.append($0) })
        let before = fake.scripts.count
        let run = try await fake.drive { @MainActor in await NativeUploadRun.of(command, plan) }
        if let error = run.error { throw error }
        XCTAssertEqual(fake.scripts.count, before, "after the plan everything is one transaction of the worker (#15)")
        XCTAssertEqual(run.requests.count, 1)
        return Upload(plan: plan, notices: notices, warnings: run.warnings, request: try XCTUnwrap(run.requests.first))
    }

    // spec-example: file-upload / native upload by window id
    func testNativeUploadByWindowID() async throws {
        // --window 2: the read and the script of the worker name window id 5822.
        let pinned = Fake()
        let byNumber = try await upload(["--window", "2"], fake: pinned)
        XCTAssertEqual(byNumber.plan.window, .id(5822))
        XCTAssertEqual(SafariBridge.resolveDocumentReference(byNumber.plan.jsTarget), "document of window id 5822")
        let afterPin = pinned.scripts(afterFirst: Fake.isAnchor)
        XCTAssertFalse(afterPin.contains(where: Fake.namesAPosition), pinned.transcript)
        XCTAssertTrue(afterPin.contains { $0.contains("get URL of document of window id 5822") }, pinned.transcript)
        XCTAssertEqual(byNumber.request.windowID, 5822)
        XCTAssertNil(byNumber.request.tabIndex)
        XCTAssertNil(byNumber.request.targetConstraint)
        assertOrder(["set uploadWindowID to 5822", "if not (exists window id 5822) then error \"SB_WINDOW_GONE\" number 9002",
                     "set index of window id uploadWindowID to 1", "activate"], in: byNumber.script)
        XCTAssertFalse(Fake.namesAPosition(byNumber.script), byNumber.script)
        XCTAssertEqual(pinned.actions, [], "a window target switches no tab")
        XCTAssertFalse(pinned.scripts.contains { $0.contains("set _t to") }, "and no script checks one:\n\(pinned.transcript)")
        XCTAssertNil(byNumber.plan.stepChecks, "a window target names no tab")

        // A background tab found by its URL: one script checks it and makes it current; then the read goes to that tab of
        // window id 5822, only while it is still the current tab, and the worker checks it once more.
        let background = Fake()
        let byURL = try await upload(["--url", "work.example/a2"], fake: background)
        XCTAssertEqual(background.actions, [.madeCurrent(windowID: 5822, tab: 2)])
        XCTAssertEqual(byURL.plan.jsTarget, .anchoredCurrentTab(windowID: 5822, tabInWindow: 2, profile: nil))
        let later = background.scripts(afterFirst: Fake.isEnumeration)
        XCTAssertFalse(later.contains(where: Fake.namesAPosition), background.transcript)
        XCTAssertEqual(later.filter { $0.contains("set _t to tab 2 of window id 5822") && $0.contains("SB_TARGET_CHANGED") }.count, 1,
                       "one script checks the tab:\n\(background.transcript)")
        let read = try XCTUnwrap(later.first { $0.contains("get URL of tab 2 of _w") }, background.transcript)
        // The three checks of a step in a named tab, in this order: there, current, URL check.
        assertOrder([
            "set _w to window id 5822",
            "if (count of tabs of _w) < 2 then error \"SB_TAB_GONE\" number 9003",
            "(index of current tab of _w) is not 2",
            "set _t to tab 2 of _w",
            "(URL of _t) does not contain \"work.example/a2\"",
        ], in: read)
        XCTAssertFalse(later.contains { $0.contains("do JavaScript") }, "the field is touched by the worker alone")
        XCTAssertEqual(byURL.plan.stepChecks, SafariBridge.AnchoredStepChecks(urlGuard: SafariBridge.tabGuardClause(
            named: .urlMatch(.contains("work.example/a2")), matchedURL: "https://work.example/a2", firstMatch: false)))
        XCTAssertEqual(byURL.request.windowID, 5822)
        XCTAssertEqual(byURL.request.tabIndex, 2)
        assertOrder([
            "if not (exists window id 5822) then error \"SB_WINDOW_GONE\" number 9002",
            "if (count of tabs of window id 5822) < 2 then error \"SB_TAB_GONE\" number 9003",
            "if uploadTabIndex is not 2 then error \"SB_TARGET_CHANGED\" number 9001",
            "set uploadPageURL to URL of current tab of window id uploadWindowID",
            "my verifyUploadRequestedTarget()",
            "set index of window id uploadWindowID to 1",
        ], in: byURL.script)
        XCTAssertFalse(byURL.script.contains("set current tab"), "the worker never switches a tab")
        // A page that rewrote its own address and still satisfies --url goes on; with --first-match it is stopped, as
        // a neighbour would be.
        let constraint = try XCTUnwrap(byURL.request.targetConstraint)
        XCTAssertTrue(constraint.matches("https://work.example/a2"))
        XCTAssertTrue(constraint.matches("https://work.example/a2#next"))
        XCTAssertFalse(constraint.matches("https://other.example/"))
        let byFirst = try await upload(["--url", "work.example/a2", "--first-match"], fake: Fake())
        XCTAssertEqual(byFirst.request.targetConstraint?.matches("https://work.example/a2"), true)
        XCTAssertEqual(byFirst.request.targetConstraint?.matches("https://work.example/a2#next"), false)

        // The current tab found by its URL: checked by one script, and no tab is made current.
        let current = Fake()
        let byCurrent = try await upload(["--url", "work.example/a1"], fake: current)
        XCTAssertEqual(current.actions, [])
        XCTAssertEqual(current.scripts.filter { $0.contains("set _t to tab 1 of window id 5822") && $0.contains("SB_TARGET_CHANGED") }.count, 1,
                       current.transcript)
        XCTAssertEqual(byCurrent.plan.jsTarget, .anchoredCurrentTab(windowID: 5822, tabInWindow: 1, profile: nil))
        XCTAssertEqual(byCurrent.request.tabIndex, 1)

        // Another tab becomes current after the check: the upload stops at the read.
        let switchedBack = Fake()
        switchedBack.after(script: 2) { $0[1].current = 1 }
        do {
            _ = try await upload(["--url", "work.example/a2"], fake: switchedBack)
            XCTFail("tab 2 is no longer current")
        } catch SafariBrowserError.targetChangedBeforeActing(_, let stage) {
            XCTAssertEqual(stage, .afterTabSwitch, "the command had made tab 2 current by then")
        }

        // The tab navigates after the tab script checked it: the read's answer no longer satisfies --url, and
        // the upload stops there.
        let navigating = Fake()
        navigating.after(script: 2) { $0[1].tabs[1] = "https://other.example/" }
        do {
            _ = try await upload(["--url", "work.example/a2"], fake: navigating)
            XCTFail("tab 2 no longer shows a URL --url matches")
        } catch SafariBrowserError.targetChangedBeforeActing(let expected, let stage) {
            XCTAssertEqual(stage, .afterTabSwitch)
            XCTAssertTrue(expected.contains("window id 5822 tab 2"), expected)
            XCTAssertEqual(navigating.actions, [.madeCurrent(windowID: 5822, tab: 2)])
        }

        // The tab is closed before the read, and one tab is left: document-not-found for the tab that was
        // named, not "no longer current".
        let closedTab = Fake()
        closedTab.after(script: 2) { $0[1].tabs.removeLast(); $0[1].current = 1 }
        do {
            _ = try await upload(["--window-id", "5822", "--tab-in-window", "2"], fake: closedTab)
            XCTFail("tab 2 is gone")
        } catch SafariBrowserError.documentNotFound(let pattern, _) {
            XCTAssertEqual(pattern, "window id 5822 tab 2")
        }

        // --url-regex: the read compares with the URL the resolution read, as the worker does. A URL
        // the pattern still matches, but another one, stops the upload at the read.
        let stillMatching = Fake()
        stillMatching.after(script: 2) { $0[1].tabs[1] = "https://work.example/x/a2" }
        do {
            _ = try await upload(["--url-regex", "a2$"], fake: stillMatching)
            XCTFail("tab 2 shows another URL than the one the resolution read")
        } catch SafariBrowserError.targetChangedBeforeActing(_, let stage) {
            XCTAssertEqual(stage, .afterTabSwitch)
        }
        let byRegex = try await upload(["--url-regex", "a2$"], fake: Fake())
        XCTAssertEqual(byRegex.request.targetConstraint?.matches("https://work.example/x/a2"), false)

        // No targeting flag: the front window, by the id that it has when the command starts.
        let plain = try await upload([], fake: Fake())
        XCTAssertEqual(plain.plan.jsTarget, .frontWindow)
        XCTAssertEqual(plain.request.windowID, 4711)
        XCTAssertNil(plain.request.tabIndex)
        XCTAssertNil(plain.request.targetConstraint)
    }

    /// What the worker reports is translated by `runNativeUpload`: the checks with a marker are made before the file
    /// dialog opens, and any other answer is left as it is.
    // spectra-scenario: file-upload / The page changes before the file dialog opens / the error
    func testWhatTheWorkerReportsIsTranslated() async throws {
        func outcome(_ message: String) async throws -> NativeUploadRun {
            let fake = Fake()
            let (command, plan) = try await planned(["--url", "work.example/a2"], fake: fake)
            let run = try await fake.drive { @MainActor in
                await NativeUploadRun.of(command, plan, worker: { _ in throw SafariBrowserError.appleScriptFailed(message) })
            }
            XCTAssertEqual(run.warnings, [UploadCommand.nativeInterferenceWarning], message)
            return run
        }
        guard case SafariBrowserError.targetChangedBeforeActing(let expected, let stage)? = try await outcome("Error: execution error: SB_TARGET_CHANGED (9001)").error else {
            return XCTFail("a failed check of the worker is targetChangedBeforeActing")
        }
        XCTAssertEqual(stage, .afterTabSwitch, "no file dialog was opened")
        XCTAssertTrue(expected.contains("window id 5822 tab 2"), expected)
        for gone in ["execution error: SB_WINDOW_GONE (9002)", "execution error: SB_TAB_GONE (9003)"] {
            guard case SafariBrowserError.documentNotFound? = try await outcome(gone).error else { return XCTFail("\(gone) is documentNotFound") }
        }
        // System Events answers -1728 for a sheet or a button that is not there: not a missing window. The owner checks
        // of the script (the window closed or lost the front while the dialog was used) say it themselves.
        for passed in ["execution error: System Events got an error: Can’t get sheet 1 of window 1 of process \"Safari\". (-1728)",
                       "execution error: Native upload target window changed (-2700)"] {
            guard case SafariBrowserError.appleScriptFailed(passed)? = try await outcome(passed).error else { return XCTFail("\(passed) passes through") }
        }
    }

    /// #531, #555: the window of the profile goes away before the page is read. Only pages of that profile are listed.
    // spectra-scenario: document-targeting / The file dialog for a profile, when its window has closed
    func testAMissOfAnUploadListsThePagesOfItsProfile() async throws {
        for flags in [["--profile", "Work"], ["--profile", "Work", "--url", "work.example/a1"], ["--profile", "Work", "--window", "1"]] {
            let fake = Fake()
            let resolved = flags.contains("--window") ? 2 : 1
            fake.after(script: resolved) { $0.removeAll { $0.id == 5822 } }
            do {
                _ = try await upload(flags, fake: fake)
                XCTFail("\(flags): the window is gone")
            } catch SafariBrowserError.documentNotFound(_, let listing) {
                XCTAssertTrue(listing.contains { $0.contains("work.example/b1") }, "\(flags): \(listing)")
                XCTAssertFalse(listing.contains { $0.contains("home.example") }, "\(flags): \(listing)")
            }
        }
    }

    // spec-example: document-targeting / tab switch scripts
    func testTabSwitchScripts() async throws {
        /// The scripts that bind a tab and can make it current.
        func switches(_ fake: Fake) -> [String] { fake.scripts.filter { $0.contains("set current tab") } }
        func madeCurrent(_ fake: Fake) -> [Fake.Action] {
            fake.actions.filter { if case .madeCurrent = $0 { return true }; return false }
        }

        // A background tab found by its URL: one script, the check first, then the tab is made current.
        let background = Fake()
        _ = try await upload(["--url", "work.example/a2"], fake: background)
        XCTAssertEqual(switches(background).count, 1, background.transcript)
        assertOrder(["set _t to tab 2 of window id 5822", "SB_TARGET_CHANGED", "set current tab of window id 5822 to _t"],
                    in: switches(background).first ?? "")
        XCTAssertEqual(madeCurrent(background), [.madeCurrent(windowID: 5822, tab: 2)])

        // The current tab found by its URL: the same one script checks it, and no tab is made current.
        let current = Fake()
        _ = try await upload(["--url", "work.example/a1"], fake: current)
        XCTAssertEqual(switches(current).count, 1, current.transcript)
        assertOrder(["set _t to tab 1 of window id 5822", "SB_TARGET_CHANGED"], in: switches(current).first ?? "")
        XCTAssertEqual(madeCurrent(current), [])

        // --first-match, and the tab that was chosen is gone: the neighbour that matches too does not come forward.
        let shifted = Fake()
        shifted.after(script: 1) { $0[1].tabs.removeFirst(); $0[1].tabs.append("https://work.example/a3"); $0[1].current = 2 }
        do {
            _ = try await upload(["--url", "work.example", "--first-match"], fake: shifted)
            XCTFail("the neighbour was taken")
        } catch SafariBrowserError.targetChangedBeforeActing(_, let stage) {
            XCTAssertEqual(stage, .beforeAnyAction)
            XCTAssertEqual(shifted.actions, [], shifted.transcript)
        }

        // A tab named by its position: one script, no URL check, the tab is made current.
        let byPosition = Fake()
        _ = try await upload(["--window-id", "5822", "--tab-in-window", "2"], fake: byPosition)
        XCTAssertEqual(switches(byPosition).count, 1, byPosition.transcript)
        XCTAssertFalse(switches(byPosition).first?.contains("SB_TARGET_CHANGED") == true, "a position is not checked by URL")
        XCTAssertEqual(madeCurrent(byPosition), [.madeCurrent(windowID: 5822, tab: 2)])

        // A window with no tab named: no such script.
        let windowOnly = Fake()
        _ = try await upload(["--window", "2"], fake: windowOnly)
        XCTAssertEqual(switches(windowOnly), [])

        // The tab is switched away again after the check: the upload stops before the worker.
        let switchedBack = Fake()
        switchedBack.after(script: 2) { $0[1].current = 1 }
        do {
            _ = try await upload(["--url", "work.example/a2"], fake: switchedBack)
            XCTFail("tab 2 is no longer current")
        } catch SafariBrowserError.targetChangedBeforeActing {
            XCTAssertFalse(switchedBack.scripts.contains { $0.contains("do JavaScript") }, switchedBack.transcript)
        }

        // The tab navigates after that AppleScript: the upload stops at the read, before the worker.
        let navigating = Fake()
        navigating.after(script: 2) { $0[1].tabs[1] = "https://other.example/" }
        do {
            _ = try await upload(["--url", "work.example/a2"], fake: navigating)
            XCTFail("tab 2 no longer shows a URL --url matches")
        } catch SafariBrowserError.targetChangedBeforeActing(_, let stage) {
            XCTAssertEqual(stage, .afterTabSwitch)
            XCTAssertFalse(navigating.scripts.contains { $0.contains("do JavaScript") }, navigating.transcript)
        }

        // Tab 2 is closed after the tab script, one tab is left: the read stops with a miss for tab 2.
        let tabClosing = Fake()
        tabClosing.after(script: 2) { $0[1].tabs.removeLast(); $0[1].current = 1 }
        do {
            _ = try await upload(["--url", "work.example/a2"], fake: tabClosing)
            XCTFail("tab 2 is gone")
        } catch SafariBrowserError.documentNotFound(let pattern, _) {
            XCTAssertTrue(pattern.hasPrefix("window id 5822 tab 2"), pattern)
            XCTAssertFalse(tabClosing.scripts.contains { $0.contains("do JavaScript") }, "the file input is not clicked")
        }

        // pdf: a tab named by its position that is gone when the export script runs: the script stops before
        // any tab is made current or the window is raised.
        let shrinking = Fake()
        let tabOfWindow = try await exportPlan(["--window-id", "5822", "--tab-in-window", "2"], fake: shrinking)
        var oneTab = Fake.threeWindows
        oneTab[1].tabs.removeLast()
        let shrunk = Fake(windows: oneTab)
        do {
            _ = try await runOpeningBlock(of: tabOfWindow, on: shrunk)
            XCTFail("tab 2 is gone")
        } catch SafariBrowserError.appleScriptFailed(let message) {
            XCTAssertEqual(SafariBridge.appleScriptErrorCode(in: message), SafariBridge.WindowLevelMarker.tabGone, message)
            XCTAssertEqual(shrunk.actions, [])
        }
        // What the command makes of that marker, through the function it calls.
        do {
            try await shrunk.drive {
                try await PdfCommand.runExportScript(
                    tabOfWindow, timeout: 30,
                    run: { _, _ in throw SafariBrowserError.appleScriptFailed("execution error: SB_TAB_GONE (9003)") }, warn: { _ in })
            }
            XCTFail("expected documentNotFound")
        } catch SafariBrowserError.documentNotFound(let pattern, _) {
            XCTAssertEqual(pattern, "window id 5822 tab 2")
        }

        // pdf: no AppleScript of its own; the check and the switch are inside the export script, before the raise.
        let pdfFake = Fake()
        let plan = try await exportPlan(["--url", "work.example/a2"], fake: pdfFake)
        XCTAssertEqual(switches(pdfFake), [])
        assertOrder(["set pdfPageURL to URL of _t", "SB_TARGET_CHANGED", "set current tab of window id 5822 to _t",
                     "set index of window id 5822 to 1"], in: plan.script)
        XCTAssertFalse(try openingBlock(of: plan.script).contains("URL of current tab of"),
                       "the URL the owner checks compare with is read from the tab that was bound and checked")
        let pdfActions = try await runOpeningBlock(of: plan, on: pdfFake)
        XCTAssertEqual(pdfActions, [.madeCurrent(windowID: 5822, tab: 2), .raised(windowID: 5822), .activated])
        let pdfCurrentFake = Fake()
        let currentPlan = try await exportPlan(["--url", "work.example/a1"], fake: pdfCurrentFake)
        assertOrder(["set _t to tab 1 of window id 5822", "SB_TARGET_CHANGED", "set index of window id 5822 to 1"], in: currentPlan.script)
        let pdfCurrentActions = try await runOpeningBlock(of: currentPlan, on: pdfCurrentFake)
        XCTAssertEqual(pdfCurrentActions, [.raised(windowID: 5822), .activated])

        // close: never.
        let closeFake = Fake()
        let error = await closeFake.run(CloseCommand.self, ["--url", "work.example/a2"])
        XCTAssertNil(error)
        XCTAssertEqual(switches(closeFake), [])
        XCTAssertFalse(closeFake.actions.contains(.madeCurrent(windowID: 5822, tab: 2)))
    }

    /// A tab that moved between the resolution and the switch: the upload stops before the tab is switched,
    /// before the file dialog opens, and before any warning.
    func testATabThatMovedStopsANativeUploadBeforeAnythingIsTouched() async throws {
        let fake = Fake()
        fake.after(script: 1) { $0[1].tabs[1] = "https://other.example/" }
        let command = try UploadCommand.parse(["--native", "input[type=file]", uploadPath, "--url", "work.example/a2"])
        do {
            _ = try await fake.drive { try await command.nativeUploadPlan(expandedPath: self.uploadPath, notice: { _ in }) }
            XCTFail("expected targetChangedBeforeActing")
        } catch SafariBrowserError.targetChangedBeforeActing {
            XCTAssertEqual(fake.actions, [])
            XCTAssertFalse(fake.scripts.contains { $0.contains("do JavaScript") }, fake.transcript)
        }
    }

    /// Several tabs satisfied the flag, so the whole address is compared, also what is behind `#`, in each step of each
    /// command. With one tab that fits, only the page is.
    func testFirstMatchComparesTheWholeAddressInEachCommand() async throws {
        let moved: (inout [Fake.Window]) -> Void = { $0[1].tabs[0] = "https://work.example/a1#part" }
        for (flags, stops) in [(["--url", "work.example", "--first-match"], true), (["--url", "work.example/a1"], false)] {
            func check(_ error: Error?, _ step: String) {
                let changed: Bool
                switch error {
                case nil: changed = false
                case SafariBrowserError.targetChangedBeforeActing?: changed = true
                case let other?:
                    changed = "\(other)".contains("SB_TARGET_CHANGED")
                    XCTAssertTrue(changed, "\(step): \(other)")
                }
                XCTAssertEqual(changed, stops, "\(step) \(flags)")
            }
            let closing = Fake()
            closing.after(script: 1, moved)
            check(await closing.run(CloseCommand.self, flags), "close")

            let exporting = Fake(), export = try await exportPlan(flags, fake: exporting)
            exporting.after(script: exporting.scripts.count + 1, moved)
            _ = try await exporting.drive { try await SafariBridge.runAppleScript("tell application \"Safari\"\nend tell") }
            do { _ = try await runOpeningBlock(of: export, on: exporting); check(nil, "pdf") } catch { check(error, "pdf") }

            // The page has its address back after the step that brings the tab forward, which is the one that is looked at.
            let bringing = Fake()
            bringing.after(script: 1, moved)
            bringing.after(script: 2) { $0[1].tabs[0] = "https://work.example/a1" }
            let command = try UploadCommand.parse(["--native", "input[type=file]", uploadPath] + flags)
            do {
                _ = try await bringing.drive { try await command.nativeUploadPlan(expandedPath: self.uploadPath, notice: { _ in }) }
                check(nil, "upload, the tab")
            } catch { check(error, "upload, the tab") }

            let resolved = SafariBridge.tabGuardClause(named: .urlMatch(.contains(flags[1])), matchedURL: "https://work.example/a1", firstMatch: stops)
            let uploading = Fake(), plan = try await upload(flags, fake: uploading).plan
            XCTAssertEqual(plan.stepChecks?.urlGuard, resolved, "upload, the read")
            XCTAssertEqual(plan.constraint?.matches("https://work.example/a1#part"), !stops, "upload, the worker")
            let taking = Fake(), screenshot = try ScreenshotCommand.parse(["/tmp/out.png"] + flags)
            let capture = try await taking.drive { try await screenshot.resolveCaptureTarget() }
            XCTAssertEqual(capture?.pageChecks?.urlGuard, resolved, "screenshot")
        }
    }

    // spec-example: non-interference / tab switch notice and script
    func testTabSwitchNoticeAndScript() async throws {
        let background = Fake()
        let switching = try await upload(["--url", "work.example/a2"], fake: background)
        XCTAssertEqual(switching.notices, ["ℹ️  Target tab will be brought to the front of its window before upload.\n"])
        XCTAssertEqual(switching.warnings, [UploadCommand.nativeInterferenceWarning], "the warning follows, once")
        XCTAssertEqual(background.actions, [.madeCurrent(windowID: 5822, tab: 2)])

        let current = Fake()
        let still = try await upload(["--url", "work.example/a1"], fake: current)
        XCTAssertEqual(still.notices, [])
        XCTAssertEqual(current.actions, [])

        // pdf: the notice precedes the keyboard warning, and is absent when nothing is switched.
        let plan = try await exportPlan(["--url", "work.example/a2"], fake: Fake())
        XCTAssertTrue(plan.switchesTab)
        let notices = PdfCommand.exportNotices(switchesTab: true)
        XCTAssertEqual(notices.count, 2)
        XCTAssertTrue(notices[0].contains("Target tab will be brought to the front of its window"), notices[0])
        XCTAssertTrue(notices[1].contains("Controlling keyboard"), notices[1])
        XCTAssertEqual(PdfCommand.exportNotices(switchesTab: false).count, 1)
        let untouched = try await exportPlan(["--url", "work.example/a1"], fake: Fake())
        XCTAssertFalse(untouched.switchesTab)
    }
}
