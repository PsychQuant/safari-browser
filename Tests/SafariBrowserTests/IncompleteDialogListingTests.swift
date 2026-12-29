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

    private func observation(_ provider: Provider) -> WindowDialogObservation {
        WindowDialogObservation(snapshot: DialogTreeScanner<Provider>().scan(provider: provider, deadline: .now() + 5))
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

    /// A window that takes all the time of the strict scan comes first: the dialog is found by the second look only.
    // spectra-scenario: global-dialog-inspection / A late window cannot be read / a window that takes all the time
    func testADialogBehindAWindowThatTakesAllTheTimeIsListed() async throws {
        var windows = besideUnreadable
        windows.roots = [8, 1]
        windows.unreadableNodes = []
        windows.slowRoleOf = 8
        for args in [[], ["--profile", "Work"]] {
            var ran = Ran()
            for _ in 0..<20 where !ran.output.contains("Source Body") {   // a busy machine can use up the share of a window
                if args.isEmpty { ran = try await list(in: windows) } else {
                    // The windows of a profile come from Safari, which is not asked here.
                    let look = GlobalDialogProbe { [windows] in windows }.lookForDialogs(windowIDs: [42, 99])
                    ran.output = DialogListCommand.describe(seen: look.seenDialogs, scope: .init(windowIDs: [42, 99], label: "the windows of profile \"Work\""))
                    XCTAssertTrue(look.isIncomplete)
                }
            }
            XCTAssertTrue(ran.output.contains("  message: \"Source Body\"\n  buttons: \"Cancel\", \"Continue\"\n  window: Safari window id 42\n"), ran.output)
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
        XCTAssertEqual(look([99]).seenDialogs.map(\.dialog.message), ["Of another profile"])
        XCTAssertEqual(look(nil).windowIDsWithDialog, [42, 99])
        XCTAssertTrue(look([42, 7]).isIncomplete, "window 7 is not there")
    }

    // spectra-scenario: global-dialog-inspection / A late window cannot be read / several dialogs
    func testSeveralAreCountedAndTheirTextIsShownOnlyInAScope() {
        let seen: [WindowDialogObservation.SeenDialog] = [
            .init(windowID: 42, dialog: .init(message: "First", buttons: ["OK"])), .init(windowID: 99, dialog: .init(message: "Second", buttons: ["No"]))]
        let all = DialogListCommand.describe(seen: seen, scope: nil)
        XCTAssertTrue(all.hasPrefix("2 blocking dialogs may be present"), all)
        for hidden in ["First", "Second", "OK", "No\""] { XCTAssertFalse(all.contains(hidden), all) }
        for id in [42, 99] { XCTAssertTrue(all.contains("safari-browser dialog list --window-id \(id)"), all) }
        let work = DialogListCommand.describe(seen: seen, scope: .init(windowIDs: [42, 99], label: "the windows of profile \"Work\""))
        XCTAssertTrue(work.hasPrefix("the windows of profile \"Work\"\n2 blocking"), work)
        for shown in ["\"First\"", "\"Second\""] { XCTAssertTrue(work.contains(shown), work) }
        let one = DialogListCommand.describe(seen: [seen[0]], scope: .window(42))
        XCTAssertFalse(one.contains("--window-id"), "it is what was asked for already")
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
        XCTAssertTrue(none.error?.localizedDescription.contains("names no button that cancels it") == true)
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
        for (name, atPress) in [("another", another), ("gone", gone), ("renamed", renamed), ("not a button", notAButton), ("unread", unread)] {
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

    private func captured(_ body: () async throws -> Void) async throws -> String {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("incomplete-\(UUID().uuidString)")
        FileManager.default.createFile(atPath: file.path, contents: nil)
        defer { try? FileManager.default.removeItem(at: file) }
        let handle = try FileHandle(forWritingTo: file)
        fflush(nil)
        let saved = dup(STDOUT_FILENO)
        dup2(handle.fileDescriptor, STDOUT_FILENO)
        let result: Result<Void, any Error>
        do { result = .success(try await body()) } catch { result = .failure(error) }
        fflush(nil)
        dup2(saved, STDOUT_FILENO)
        close(saved)
        try handle.close()
        try result.get()
        return try String(contentsOf: file, encoding: .utf8)
    }
}
