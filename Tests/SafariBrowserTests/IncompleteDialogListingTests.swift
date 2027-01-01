import ArgumentParser
import Foundation
import XCTest

@testable import SafariBrowser

/// #359, #386, #358 and #339: what is said of a dialog when not everything could be read, and `--cancel`.
final class IncompleteDialogListingTests: XCTestCase {
    typealias Provider = DialogTreeScannerTests.Provider
    typealias Node = DialogTreeScannerTests.Node

    /// Window 42 has the dialog, and window 99 behind it cannot be read.
    private var besideUnreadable: Provider {
        var windows = DialogTreeScannerTests.dialog
        windows.roots = [1, 8]
        windows.nodes[8] = Node(role: "AXWindow", id: 99)
        windows.unreadableNodes = [8]
        return windows
    }
    /// A window with a sheet of which only the frame is there.
    private var savePanel: Provider {
        Provider(nodes: [1: Node(role: "AXWindow", children: [2], id: 42), 2: Node(role: "AXSheet")])
    }
    /// The same, but the sheet names the button that cancels it.
    private var printPanel: Provider {
        var panel = savePanel
        panel.nodes[2]!.cancel = 9
        panel.nodes[9] = Node(role: "AXButton", title: "取消")
        return panel
    }

    private func observation(_ provider: Provider, within: TimeInterval = 0.7) -> WindowDialogObservation {
        WindowDialogObservation(snapshot: DialogTreeScanner<Provider>().scan(provider: provider, deadline: .now() + within))
    }

    private struct Ran { var output = "", error: (any Error)?, pressed: [Int] = [] }

    private final class Pressed: @unchecked Sendable {
        private let lock = NSLock()
        private var nodes: [Int] = []
        func add(_ node: Int) { lock.withLock { nodes.append(node) } }
        var all: [Int] { lock.withLock { nodes } }
    }

    /// Runs a command against `windows`, and against `atPress` when it reads them for the press. Everything but the read of
    /// a window and the press itself is the product.
    private func run(_ command: any AsyncParsableCommand, _ windows: Provider, atPress: Provider? = nil) async throws -> Ran {
        let pressed = Pressed(), before = atPress ?? windows
        let boundary = DialogPressBoundary(provider: { _ in before }, press: { node, _, _ in pressed.add(node); return .pressed })
        var ran = Ran()
        ran.output = try await captured {
            await GUISession.$live.withValue(GUISession { [:] }) {
                await GlobalDialogProbe.$shared.withValue(GlobalDialogProbe { windows }) {
                    await DialogPressBoundary.$current.withValue(boundary) {
                        do { var command = command; try await command.run() } catch { ran.error = error }
                    }
                }
            }
        }
        ran.pressed = pressed.all
        return ran
    }
    private func list(_ args: [String] = [], in windows: Provider) async throws -> Ran {
        try await run(try DialogListCommand.parse(args), windows)
    }
    private let work = DialogScope(windowIDs: [42, 99], label: "the windows of profile \"Work\"")
    /// The command after its scope is known: the windows of a profile come from Safari, which is not asked here.
    private struct Report: AsyncParsableCommand {
        var scope: DialogScope?
        init() {}
        init(_ scope: DialogScope?) { self.scope = scope }
        init(from decoder: any Decoder) throws {}
        func run() async throws { try DialogListCommand.report(in: scope) }
    }
    private func report(in scope: DialogScope?, _ windows: Provider) async throws -> Ran { try await run(Report(scope), windows) }
    private func dismiss(_ args: [String], _ windows: Provider, atPress: Provider? = nil) async throws -> Ran {
        try await run(try DialogDismissCommand.parse(args), windows, atPress: atPress)
    }

    // MARK: - what was seen

    // spectra-scenario: global-dialog-inspection / A late window cannot be read / a dialog in the window before it
    func testADialogThatWasSeenIsListedAlthoughAnotherWindowCannotBeRead() async throws {
        let ran = try await list(in: besideUnreadable)
        XCTAssertEqual(ran.output, """
            a blocking dialog may be present; the inspection is incomplete, and this is what was seen
              message: "Source Body"
              buttons: "Cancel", "Continue"
              window: Safari window id 42
              look at this window only: safari-browser dialog list --window-id 42

            No button can be pressed before an inspection is complete.

            """)
        guard case SafariBrowserError.dialogInspectionIncomplete(let unread)? = ran.error else { return XCTFail("\(String(describing: ran.error))") }
        XCTAssertEqual(unread, [99])
        XCTAssertTrue(ran.error!.localizedDescription.contains("Not read whole: Safari window id 99. "), ran.error!.localizedDescription)

        let dismissed = try await dismiss(["--button", "Continue"], besideUnreadable)
        XCTAssertEqual(dismissed.pressed, [], "what was only seen in part may not be pressed")
        guard case SafariBrowserError.dialogInspectionIncomplete(unread: [99])? = dismissed.error else { return XCTFail("\(String(describing: dismissed.error))") }
    }

    /// #600: while a page asks whether to leave it, Safari shows the question as window 77, and window 99, the one of the
    /// page, cannot be read. Window 88 cannot be read either, and what was read of it looks like a dialog.
    private var questionInItsOwnWindow: Provider {
        Provider(roots: [8, 20, 1], nodes: [
            1: Node(role: "AXWindow", subrole: "AXDialog", children: [2, 3, 4], id: 77),
            2: Node(role: "AXStaticText", text: "Leave this page?"), 3: Node(role: "AXButton", title: "Stay"), 4: Node(role: "AXButton", title: "Leave"),
            8: Node(role: "AXWindow", id: 99),
            20: Node(role: "AXWindow", subrole: "AXDialog", children: [21, 22], id: 88), 21: Node(role: "AXButton", title: "Bookmark"), 22: Node(),
        ], unreadableNodes: [8, 22])
    }
    private func withPreferred<R>(_ name: String?, _ body: () async throws -> R) async throws -> R {
        try await PreferredProfile.$setting.withValue(name.map { .named(PreferredProfile(name: $0, source: .environment)) } ?? .none, operation: body)
    }

    // spectra-scenario: scoped-dialog-inspection / The question stands in a window of its own / both commands point at it
    func testAQuestionInAWindowOfItsOwnIsPointedAt() async throws {
        let line = "⚠ Safari shows a dialog as a window of its own, window id 77. The question whether to leave a page is shown so, and the window of that page cannot be read then. "
            + "Which window it belongs to is not known. Nothing was pressed. Read it, without --profile, with: "
        for (profile, command) in [(nil, "safari-browser dialog list --window-id 77"), ("Work", "SAFARI_BROWSER_PROFILE= safari-browser dialog list --window-id 77")] as [(String?, String)] {
            for run in [{ try await self.report(in: .window(99), self.questionInItsOwnWindow) }, { try await self.report(in: .init(windowIDs: [99, 88], label: "x"), self.questionInItsOwnWindow) }]
                + (profile == nil ? [{ try await self.dismiss(["--window-id", "99", "--button", "Leave"], self.questionInItsOwnWindow) }] : []) {
                var ran = Ran(), errors = ""
                for _ in 0..<20 where !errors.contains("window id 77") {   // a busy machine can use up the share of a window
                    errors = try await captured(STDERR_FILENO) { ran = try await self.withPreferred(profile, run) }
                }
                XCTAssertEqual(errors, line + command + "\n")
                XCTAssertFalse(errors.contains("88") || errors.contains("Leave this page?"), "one that was not read whole, or the text of what can be another profile's: \(errors)")
                XCTAssertFalse(ran.output.contains("Leave this page?"), ran.output)
                XCTAssertEqual(ran.pressed, [])
                guard case SafariBrowserError.dialogInspectionIncomplete? = ran.error else { return XCTFail("\(String(describing: ran.error))") }
            }
        }
        // Each of several is named. One without a button is no question, and one of the scope is not pointed at.
        var several = questionInItsOwnWindow
        several.roots = [8, 1, 40, 50]
        several.nodes[40] = Node(role: "AXWindow", subrole: "AXDialog", children: [41], id: 78)
        several.nodes[41] = Node(role: "AXButton", title: "Stay")
        several.nodes[50] = Node(role: "AXWindow", subrole: "AXDialog", id: 79)
        let seen = GlobalDialogProbe { [several] in several }.lookForDialogs()
        if !seen.dialogWindowIDs.isEmpty {   // a busy machine can use up the time
            let both = BlockingDialogWarning.ownWindowLine(seen, besides: [99])
            XCTAssertTrue(both?.contains("window id 77 and window id 78. ") == true && both?.contains("79") == false, both ?? "nil")
            XCTAssertTrue(BlockingDialogWarning.ownWindowLine(seen, besides: [77])?.contains("its own, window id 78. ") == true)
            XCTAssertNil(BlockingDialogWarning.ownWindowLine(seen, besides: [77, 78]))
        }
        // Without a scope the dialog itself is listed, so nothing points at it.
        let all = try await captured(STDERR_FILENO) { _ = try await self.report(in: nil, self.questionInItsOwnWindow) }
        XCTAssertFalse(all.contains("window of its own"), all)
        // A dialog in another window is not one of its own, and is no concern of this window.
        var sheet = besideUnreadable
        sheet.nodes[2]?.subrole = nil
        let other = try await captured(STDERR_FILENO) { _ = try await self.report(in: .window(99), sheet) }
        XCTAssertFalse(other.contains("window of its own"), other)
    }

    // spectra-scenario: scoped-dialog-inspection / The question stands in a window of its own / a script that did not answer
    func testTheWarningAfterATimeoutNamesACommandThatWorks() async throws {
        for (profile, start) in [(nil, "Read it with: safari-browser"), ("Work", "Read it with: SAFARI_BROWSER_PROFILE= safari-browser")] as [(String?, String)] {
            var seen = observation(questionInItsOwnWindow)
            for _ in 0..<20 where !seen.dialogWindowIDs.contains(77) { seen = observation(questionInItsOwnWindow) }
            XCTAssertEqual(seen.dialogWindowIDs, [77])
            let said = try await withPreferred(profile) { BlockingDialogWarning.otherWindowLine(windowKey: .id(99), observation: WindowDialogObservation(snapshot: DialogTreeScanner<Provider>().scan(
                provider: { var one = self.questionInItsOwnWindow; one.roots = [8, 1]; return one }(), deadline: .now() + 0.7))) }
            XCTAssertTrue(said?.hasSuffix(start + " dialog list --window-id 77") == true, said ?? "nil")
        }
    }

    // spectra-scenario: scoped-dialog-inspection / The question stands in a window of its own / it is answered
    func testAfterItIsAnsweredItsWindowIsGone() async throws {
        let before = questionInItsOwnWindow
        func after(_ roots: [Int]) -> Provider { var rest = questionInItsOwnWindow; rest.roots = roots; rest.nodes[30] = Node(role: "AXWindow", id: 98); return rest }
        let unknown = "pressed; could not re-check the inspection scope. Inspect Safari manually; do not repeat the press.\n"
        // The dialog that is open then: none, another one, the same one, and not known, because a window cannot be read.
        for (rest, inScope, said, pointsAt) in [
            (after([30]), 77, "pressed; the window of the dialog is gone\n", nil), (after([30, 1]), 78, "pressed; the window of the dialog is gone, and a dialog is open in window id 77\n", nil),
            (after([30, 1]), 77, unknown, nil), (after([8, 1]), 99, unknown, "window id 77"),
        ] as [(Provider, Int, String, String?)] {
            var reads: [DialogScope?] = [], errors = ""
            var first = before
            first.nodes[1]!.id = inScope
            first.roots = [1]   // the page has id 99 as well, and an id that is there twice is refused
            let command = try DialogDismissCommand.parse(["--window-id", "\(inScope)", "--button", "Leave"])
            let output = try await captured {
                errors = try await self.captured(STDERR_FILENO) {
                    try command.execute(in: .window(inScope), inspect: { scope in
                        reads.append(scope)
                        return reads.count == 1 ? WindowDialogObservation(snapshot: DialogTreeScanner<Provider>().scan(provider: first, deadline: .now() + 0.7, targetWindowIDs: scope?.windowIDs))
                            : .unavailable(reason: "incomplete")
                    }, press: { _, _, _ in .pressed }, lookEverywhere: { self.observation(rest) }, fading: .init(looks: 0))
                }
            }
            XCTAssertTrue(output.hasSuffix(said), output)
            XCTAssertEqual(reads, [.window(inScope), .window(inScope)])
            XCTAssertEqual(errors.contains("a window of its own, " + (pointsAt ?? "")), pointsAt != nil, errors)
            XCTAssertEqual(errors.contains("Nothing else was pressed"), pointsAt != nil, errors)
        }
    }

    // spectra-scenario: scoped-dialog-inspection / The question stands in a window of its own / it opens before the press
    func testAQuestionThatOpensBeforeThePressIsPointedAt() async throws {
        let command = try DialogDismissCommand.parse(["--window-id", "42", "--button", "Continue"])
        let errors = try await captured(STDERR_FILENO) {
            _ = try await self.captured {
                XCTAssertThrowsError(try command.execute(in: .window(42), inspect: { _ in self.observation(DialogTreeScannerTests.dialog) }, press: { _, _, _ in .inspectionIncomplete },
                                                         lookEverywhere: { self.observation(self.questionInItsOwnWindow) }))
            }
        }
        XCTAssertTrue(errors.contains("a window of its own, window id 77. ") && errors.contains("Nothing was pressed"), errors)
    }

    // spectra-scenario: scoped-dialog-inspection / The question stands in a window of its own / the next command
    /// Whoever ran the command without the preferred profile gets the next one without it as well.
    func testTheNextCommandKeepsItsBeginning() async throws {
        var alone = questionInItsOwnWindow
        alone.roots = [1]
        for (off, start) in [(true, "\n  SAFARI_BROWSER_PROFILE= safari-browser dialog dismiss --window-id 77 --button"), (false, "\n  safari-browser dialog dismiss --window-id 77 --button")] {
            let ran = try await PreferredProfile.$isSwitchedOff.withValue(off) { try await self.list(["--window-id", "77"], in: alone) }
            XCTAssertTrue(ran.output.contains(start), ran.output)
        }
    }

    /// A window that takes all the time of the strict scan comes first: the dialog is found by the second look only.
    // spectra-scenario: global-dialog-inspection / A late window cannot be read / a window that takes all the time
    func testADialogBehindAWindowThatTakesAllTheTimeIsListed() async throws {
        var windows = besideUnreadable
        windows.roots = [8, 1]
        windows.unreadableNodes = []
        windows.slowRoleOf = 8
        for (scope, first) in [(DialogScope?.none, ""), (work, "the windows of profile \"Work\"\n")] {
            var ran = Ran()
            for _ in 0..<20 where !ran.output.contains("Source Body") {   // a busy machine can use up the share of a window
                ran = try await report(in: scope, windows)
            }
            XCTAssertTrue(ran.output.hasPrefix(first + "a blocking dialog may be present"), ran.output)
            XCTAssertTrue(ran.output.contains("  message: \"Source Body\"\n  buttons: \"Cancel\", \"Continue\"\n  window: Safari window id 42\n"), ran.output)
            guard case SafariBrowserError.dialogInspectionIncomplete(unread: [99])? = ran.error else { return XCTFail("\(String(describing: ran.error))") }
        }
    }

    // spectra-scenario: global-dialog-inspection / A late window cannot be read / the windows that are looked at
    func testTheSecondLookKeepsToTheScope() {
        var windows = besideUnreadable
        windows.unreadableNodes = []
        windows.nodes[8] = Node(role: "AXWindow", children: [10], id: 99)
        windows.nodes[10] = Node(role: "AXSheet", children: [11])
        windows.nodes[11] = Node(role: "AXStaticText", text: "Of another profile")
        func look(_ ids: Set<Int>?) -> WindowDialogObservation {
            var seen = GlobalDialogProbe { [windows] in windows }.lookForDialogs(windowIDs: ids)
            for _ in 0..<20 where seen.windowIDsWithDialog.isEmpty { seen = GlobalDialogProbe { [windows] in windows }.lookForDialogs(windowIDs: ids) }
            return seen
        }
        XCTAssertEqual(look([42]).seenDialogs.map(\.windowID), [42])
        var alone = look([42])
        for _ in 0..<20 where alone.isIncomplete { alone = look([42]) }
        XCTAssertFalse(alone.isIncomplete, "a window that was not asked for does not count")
        XCTAssertEqual(look([99]).seenDialogs.map(\.dialog.message), ["Of another profile"])
        XCTAssertEqual(look(nil).windowIDsWithDialog, [42, 99])
        XCTAssertTrue(look([42, 7]).isIncomplete, "window 7 is not there")
    }

    // spectra-scenario: global-dialog-inspection / A late window cannot be read / several dialogs
    func testSeveralAreCountedAndTheirTextIsShownOnlyInAScope() async throws {
        var windows = besideUnreadable
        windows.roots = [1, 20, 8]
        windows.nodes[20] = Node(role: "AXWindow", children: [21], id: 43)
        windows.nodes[21] = Node(role: "AXSheet", children: [22, 23])
        windows.nodes[22] = Node(role: "AXStaticText", text: "Second")
        windows.nodes[23] = Node(role: "AXButton", title: "No")
        let end = "\n\nNo button can be pressed before an inspection is complete.\n"
        let all = try await report(in: nil, windows)
        XCTAssertEqual(all.output, """
            2 blocking dialogs may be present; the inspection is incomplete, and this is what was seen
              window: Safari window id 42
              look at this window only: safari-browser dialog list --window-id 42

              window: Safari window id 43
              look at this window only: safari-browser dialog list --window-id 43
            """ + end)
        guard case SafariBrowserError.dialogInspectionIncomplete(unread: [99])? = all.error else { return XCTFail("\(String(describing: all.error))") }
        let scoped = try await report(in: .init(windowIDs: [42, 43, 99], label: work.label), windows)
        XCTAssertEqual(scoped.output, """
            the windows of profile "Work"
            2 blocking dialogs may be present; the inspection is incomplete, and this is what was seen
              message: "Source Body"
              buttons: "Cancel", "Continue"
              window: Safari window id 42
              look at this window only: safari-browser dialog list --window-id 42

              message: "Second"
              buttons: "No"
              window: Safari window id 43
              look at this window only: safari-browser dialog list --window-id 43
            """ + end)
        // One dialog, and next to it something in the same window that cannot be read.
        var one = DialogTreeScannerTests.dialog
        one.nodes[1]!.children.append(30)
        one.unreadableNodes = [30]
        one.nodes[30] = Node()
        let own = try await list(["--window-id", "42"], in: one)
        XCTAssertEqual(own.output, """
            Safari window id 42
            a blocking dialog may be present; the inspection is incomplete, and this is what was seen
              message: "Source Body"
              buttons: "Cancel", "Continue"
              window: Safari window id 42
            """ + end)
    }

    /// It calls itself a dialog, and whether it has a toolbar cannot be read: it can be a page window of another profile.
    // spectra-scenario: global-dialog-inspection / A late window cannot be read / a window that may be a page
    func testTheTextOfAWindowItselfIsNotShownWithoutAScope() async throws {
        let windows = Provider(nodes: [
            1: Node(role: "AXWindow", subrole: "AXDialog", children: [2, 3], id: 42), 2: Node(),
            3: Node(role: "AXStaticText", text: "Bank statements")], unreadableNodes: [2])
        let all = try await list(in: windows)
        XCTAssertFalse(all.output.contains("Bank"), all.output)
        XCTAssertTrue(all.output.contains("dialog list --window-id 42"), all.output)
        let own = try await list(["--window-id", "42"], in: windows)
        XCTAssertTrue(own.output.contains("Bank statements"), own.output)
    }

    func testManyWindowsThatCannotBeReadAreNotAllNamed() {
        let text = SafariBrowserError.dialogInspectionIncomplete(unread: Array(1...10)).localizedDescription
        XCTAssertTrue(text.contains("Safari window id 1, 2, 3, 4, 5, 6, 7, 8 and 2 more. "), text)
        XCTAssertFalse(SafariBrowserError.dialogInspectionIncomplete().localizedDescription.contains("Not read whole"))
    }

    // MARK: - a panel that cannot be read

    // spectra-scenario: global-dialog-inspection / A panel of which only the frame can be read / the panel that saves a file
    func testAnEmptySheetIsSaidToBePossiblyTheSavePanel() async throws {
        for unread in [false, true] {
            var windows = savePanel
            if unread { windows.roots = [1, 8]; windows.nodes[8] = Node(role: "AXWindow", id: 99); windows.unreadableNodes = [8] }
            let ran = try await list(in: windows)
            XCTAssertEqual(ran.error == nil, !unread)
            XCTAssertTrue(ran.output.contains(DialogListCommand.emptySheetNote), ran.output)
            XCTAssertTrue(ran.output.contains("It may be the panel that saves a file"), ran.output)
            XCTAssertFalse(ran.output.contains("--button"), "there is none to name: \(ran.output)")
            XCTAssertFalse(ran.output.contains("--cancel"), ran.output)
        }
        let refused = try await dismiss(["--cancel"], savePanel)
        XCTAssertEqual(refused.pressed, [])
        XCTAssertTrue(refused.error?.localizedDescription.contains(DialogListCommand.emptySheetNote) == true, "\(String(describing: refused.error))")
    }

    // spectra-scenario: global-dialog-inspection / A panel of which only the frame can be read / what is not one
    func testOnlyASheetWithNothingInItIsOne() {
        func isEmpty(_ change: (inout Provider) -> Void) -> Bool? {
            var windows = savePanel
            change(&windows)
            return observation(windows).seenDialogs.first?.dialog.isEmptySheet
        }
        XCTAssertEqual(isEmpty { _ in }, true)
        XCTAssertEqual(isEmpty { $0.fail = "children"; $0.roots = [1] }, nil, "the window itself cannot be read")
        XCTAssertEqual(isEmpty { $0.nodes[2]!.role = "AXDialog" }, false)
        XCTAssertEqual(isEmpty { $0.nodes[2]!.children = [3]; $0.nodes[3] = Node(role: "AXGroup") }, false)
        XCTAssertEqual(isEmpty { $0.nodes[2]!.children = [3]; $0.nodes[3] = Node(); $0.unreadableNodes = [3] }, false)
        XCTAssertEqual(isEmpty { $0.nodes[2]!.cancel = 9; $0.nodes[9] = Node(role: "AXButton") }, false)
        XCTAssertEqual(isEmpty { $0.fail = "cancel" }, false, "it may be a panel that prints")
        XCTAssertEqual(isEmpty { $0.slowCancel = true }, false)
        let late = DialogTreeScanner<Provider>().scan(provider: { var p = savePanel; p.slowSubroleOf = 2; return p }(), deadline: .now() + 0.2)
        XCTAssertEqual(late.candidates.contains { $0.dialog.isEmptySheet }, false, "nobody had time to look into it")
    }

    // MARK: - the button that cancels

    // spectra-scenario: global-dialog-inspection / The button that cancels / a panel that shows no buttons
    func testCancelPressesTheButtonThatTheDialogNames() async throws {
        let listing = try await list(["--window-id", "42"], in: printPanel)
        XCTAssertNil(listing.error)
        XCTAssertTrue(listing.output.contains("  cancel: the button that the dialog names as cancelling it, \"取消\"\n"), listing.output)
        XCTAssertTrue(listing.output.hasSuffix("  safari-browser dialog dismiss --window-id 42 --cancel\n"), listing.output)
        XCTAssertFalse(listing.output.contains("--button"), listing.output)
        XCTAssertFalse(listing.output.contains(DialogListCommand.emptySheetNote), listing.output)
        let ran = try await dismiss(["--cancel"], printPanel)
        XCTAssertNil(ran.error)
        XCTAssertEqual(ran.pressed, [9])
        XCTAssertTrue(ran.output.contains("pressing: the button that the dialog names as cancelling it, \"取消\"\n"), ran.output)
        // Its title is not one of the buttons that were read.
        let named = try await dismiss(["--button", "取消"], printPanel)
        XCTAssertEqual(named.pressed, [])
        guard case SafariBrowserError.dialogButtonNotFound? = named.error else { return XCTFail("\(String(describing: named.error))") }
    }

    // spectra-scenario: global-dialog-inspection / The button that cancels / one of the buttons that are listed
    func testAListedButtonThatCancelsChangesNothingInTheListing() async throws {
        var windows = DialogTreeScannerTests.dialog
        let before = try await list(in: windows)
        windows.nodes[2]!.cancel = 6
        let after = try await list(in: windows)
        XCTAssertEqual(after.output, before.output)
        let ran = try await dismiss(["--cancel"], windows)
        XCTAssertEqual(ran.pressed, [6])
        let named = try await dismiss(["--button", "Continue"], windows)
        XCTAssertEqual(named.pressed, [7])
        // Without a title it cannot be named, so the listing says how it is pressed, next to the others.
        windows.nodes[6]!.title = nil
        let untitled = try await list(in: windows)
        XCTAssertTrue(untitled.output.contains("  cancel: the button that the dialog names as cancelling it\n"), untitled.output)
        XCTAssertTrue(untitled.output.contains("dialog dismiss --button \"<title>\"\n"), untitled.output)
        XCTAssertTrue(untitled.output.hasSuffix("dialog dismiss --cancel\n"), untitled.output)
    }

    // spectra-scenario: global-dialog-inspection / The button that cancels / nothing is pressed
    func testCancelPressesNothingElse() async throws {
        let plain = DialogTreeScannerTests.dialog
        let none = try await dismiss(["--cancel"], plain)
        XCTAssertEqual(none.pressed, [])
        XCTAssertTrue(none.error?.localizedDescription.contains("no button that cancels this dialog could be read") == true)
        XCTAssertTrue(none.error?.localizedDescription.contains("\"Cancel\", \"Continue\"") == true)

        // Another panel of the same kind: no text and no buttons, so it looks the same.
        var another = printPanel
        another.nodes[1]!.children = [12]
        another.nodes[12] = Node(role: "AXSheet", cancel: 9)
        var gone = printPanel, renamed = printPanel, notAButton = printPanel, unread = printPanel
        gone.nodes[2]!.cancel = nil
        renamed.nodes[9]!.title = "Stop"
        notAButton.nodes[9]!.role = "AXGroup"
        unread.fail = "cancel"
        var rewritten = printPanel   // the same sheet, and it asks something else by now
        rewritten.nodes[2]!.children = [3]
        rewritten.nodes[3] = Node(role: "AXStaticText", text: "Save before closing?")
        for (name, atPress) in [("rewritten", rewritten), ("another", another), ("gone", gone), ("renamed", renamed), ("not a button", notAButton), ("unread", unread)] {
            let ran = try await dismiss(["--cancel"], printPanel, atPress: atPress)
            XCTAssertEqual(ran.pressed, [], name)
            XCTAssertNotNil(ran.error, name)
        }
        var incomplete = printPanel
        incomplete.roots = [1, 8]
        incomplete.nodes[8] = Node(role: "AXWindow", id: 99)
        incomplete.unreadableNodes = [8]
        for (first, atPress) in [(incomplete, printPanel), (printPanel, incomplete)] {
            let ran = try await dismiss(["--cancel"], first, atPress: atPress)
            XCTAssertEqual(ran.pressed, [])
            guard case SafariBrowserError.dialogInspectionIncomplete? = ran.error else { return XCTFail("\(String(describing: ran.error))") }
        }
        // A button that names itself does not depend on the one that cancels.
        var failing = plain
        failing.fail = "cancel"
        let named = try await dismiss(["--button", "Continue"], failing)
        XCTAssertEqual(named.pressed, [7])
        var slow = plain
        slow.slowCancel = true
        var scan = observation(slow)
        for _ in 0..<20 where scan.isIncomplete { scan = observation(slow, within: 0.7) }
        XCTAssertFalse(scan.isIncomplete, "a read that does not answer leaves time for the rest")
        XCTAssertNotNil(scan.singleDialogWindowID)
    }

    /// Whatever decides: without such a button nothing else is pressed in its place.
    func testTheExecutorPressesNoOtherButtonForTheOneThatCancels() {
        let snapshot = DialogTreeScanner<Provider>().scan(provider: DialogTreeScannerTests.dialog, deadline: .now() + 0.7)
        let outcome = DialogPressExecutor.perform(
            snapshot: snapshot, deadline: .now() + 0.7, session: .init { [:] }, decide: { _ in .cancel },
            press: { _, _ in XCTFail("there is none"); return .pressed })
        guard case .refused = outcome else { return XCTFail("\(outcome)") }
    }

    /// Two elements can share a hash (2026-12-30: 20000 made for one process had 4157), so they are compared themselves.
    func testPanelsWithTheSameHashAreTwo() {
        struct Element: Hashable { let id: Int; func hash(into hasher: inout Hasher) {} }
        func panel(_ id: Int) -> SafariBridge.BlockingDialog {
            .init(message: "", buttons: [], cancel: .init(title: "", isListed: false), identity: .init(Element(id: id)))
        }
        XCTAssertEqual(DialogDismissCommand.decideCancel(expected: panel(1), current: panel(1)), .pressCancel)
        XCTAssertEqual(DialogDismissCommand.decideCancel(expected: panel(1), current: panel(2)), .refuseDialogChanged)
    }

    // spectra-scenario: global-dialog-inspection / The button that cancels / one of the two options
    func testEitherAButtonOrCancel() {
        for args in [[], ["--cancel", "--button", "OK"]] {
            XCTAssertThrowsError(try DialogDismissCommand.parse(args)) {
                XCTAssertTrue(DialogDismissCommand.message(for: $0).contains("either --button"), "\($0)")
            }
        }
        XCTAssertNoThrow(try DialogDismissCommand.parse(["--cancel", "--window-id", "42"]))
    }

    private func captured(_ stream: Int32 = STDOUT_FILENO, _ body: () async throws -> Void) async throws -> String {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("incomplete-\(UUID().uuidString)")
        FileManager.default.createFile(atPath: file.path, contents: nil)
        defer { try? FileManager.default.removeItem(at: file) }
        let handle = try FileHandle(forWritingTo: file)
        fflush(nil)
        let saved = dup(stream)
        dup2(handle.fileDescriptor, stream)
        let result: Result<Void, any Error>
        do { result = .success(try await body()) } catch { result = .failure(error) }
        fflush(nil)
        dup2(saved, stream)
        close(saved)
        try handle.close()
        try result.get()
        return try String(contentsOf: file, encoding: .utf8)
    }
}
