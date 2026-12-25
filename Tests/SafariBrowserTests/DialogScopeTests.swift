import ArgumentParser
import CoreGraphics
import Foundation
import XCTest
@testable import SafariBrowser

/// `dialog list` and `dialog dismiss` with `--profile` and `--window` (#387, #398).
final class DialogScopeTests: XCTestCase {
    typealias Provider = DialogTreeScannerTests.Provider

    /// Windows 42 and 43 are Work's and 99 is Home's, 99 in front. 42 has the dialog; 99 has one too, and cannot be read whole.
    private func windows() -> Provider {
        var p = DialogTreeScannerTests.dialog
        p.roots = [8, 1, 20]
        p.nodes[8] = .init(role: "AXWindow", children: [9], id: 99)
        p.nodes[9] = .init(role: "AXGroup")
        p.unreadableNodes = [9]
        p.nodes[20] = .init(role: "AXWindow", id: 43)
        return p
    }
    private let listed: [FakeEnumeration.Window] = [
        .titledTabs(id: 99, profile: "Home", urls: ["https://private.example/"]),
        .titledTabs(id: 42, profile: "Work", urls: ["https://a.example/"]), .titledTabs(id: 43, profile: "Work", urls: ["https://b.example/"])]

    private final class Pressed: @unchecked Sendable {
        private let lock = NSLock()
        private var nodes: [Int] = []
        func add(_ node: Int) { lock.withLock { nodes.append(node) } }
        var all: [Int] { lock.withLock { nodes } }
    }

    /// The command against those windows. Everything but Safari's answers and the press itself is the product.
    private func run(_ command: String, _ args: [String], _ provider: Provider? = nil, listed: [FakeEnumeration.Window]? = nil,
                     session: [String: Bool] = [:], beforePress: Provider? = nil, after: Provider? = nil,
                     smallQueryAnswers: Bool = true) async -> (out: String, error: String?, pressed: [Int]) {
        let provider = provider ?? windows(), listed = listed ?? self.listed, pressed = Pressed()
        var out = "", failure: String?
        await GUISession.$live.withValue(GUISession { session }) {
            await GlobalDialogProbe.$shared.withValue(GlobalDialogProbe { pressed.all.isEmpty ? provider : after ?? provider }) {
                await DialogPressBoundary.$current.withValue(.init(provider: { _ in beforePress ?? provider }, press: { node, _, _ in pressed.add(node); return .pressed })) {
                    await DaemonRequestContext.$appleScriptRunner.withValue({ script in
                        if script.contains("set windowCount to count of windows") { return FakeEnumeration.sourceForm(listed) }
                        // The small query of one window. Safari counts the windows of all profiles.
                        guard smallQueryAnswers else { throw SafariBrowserError.processTimedOut(command: "osascript", seconds: 2) }
                        for (i, window) in listed.enumerated() where script.contains("set _id to id of window \(i + 1)\n") {
                            if let id = window.id { return "\(id)\u{1D}1" }
                        }
                        throw SafariBrowserError.appleScriptFailed("execution error: (-1719)")
                    }) {
                        let capture = JSCommandRoundTripTests.FDCapture(STDOUT_FILENO); capture.start()
                        do {
                            if command == "list" { try await DialogListCommand.parse(args).run() }
                            else { try await DialogDismissCommand.parse(["--button", "Continue"] + args).run() }
                        } catch { failure = (error as? ValidationError)?.message ?? error.localizedDescription }
                        out = capture.stop()
                    }
                }
            }
        }
        return (out, failure, pressed.all)
    }

    // spectra-scenario: scoped-dialog-inspection / A profile or a numbered window / what each option looks at
    func testAProfileOrANumberedWindowIsTheScopeOfEveryRead() async {
        for args in [["--profile", "Work"], ["--window", "2"], ["--window", "1", "--profile", "Work"], ["--window-id", "42", "--profile", "Work"]] {
            let list = await run("list", args)
            XCTAssertNil(list.error, "\(args)")
            XCTAssertEqual(list.out.hasPrefix("the windows of profile \"Work\"\n"), args == ["--profile", "Work"], list.out)
            XCTAssertTrue(list.out.contains("Source Body") && list.out.contains("dialog dismiss --window-id 42 --button"), "\(args): \(list.out)")
            let dismiss = await run("dismiss", args)
            XCTAssertNil(dismiss.error, "\(args)")
            XCTAssertEqual(dismiss.pressed, [7], "\(args)")
        }
        // Window 1 of all is Home's, and it is not looked at, also when it could be read and had the dialog.
        var both = windows()
        both.unreadableNodes = []
        both.nodes[8]!.children = [30]
        both.nodes[30] = .init(role: "AXSheet", children: [31])
        both.nodes[31] = .init(role: "AXButton", text: "Continue")
        let work = await run("dismiss", ["--window", "1", "--profile", "Work"], both)
        XCTAssertEqual(work.pressed, [7], "\(work)")
        let slow = await run("dismiss", ["--window", "2"], smallQueryAnswers: false)
        XCTAssertEqual(slow.pressed, [7], "\(slow)")
        for args in [[], ["--window", "1"], ["--profile", "Home"]] {
            for command in ["list", "dismiss"] {
                let all = await run(command, args)
                XCTAssertTrue(all.error?.contains("inspection could not inspect its scope") == true, "\(args): \(all)")
                XCTAssertEqual(all.pressed, [])
            }
        }
    }

    // spectra-scenario: scoped-dialog-inspection / A profile or a numbered window / nothing to look at
    func testAScopeWithoutAWindowIsAnErrorAndNotAnEmptyAnswer() async {
        for (args, says) in [(["--profile", "Play"], "No open Safari window is of profile \"Play\""), (["--window", "9"], "is window 9,"), (["--profile", "Work "], "is of profile \"Work \","),
                             (["--window", "3", "--profile", "Work"], "is window 3 of profile \"Work\""), (["--window-id", "99", "--profile", "Work"], "is window id 99 of profile \"Work\"")] {
            for command in ["list", "dismiss"] {
                let (out, error, pressed) = await run(command, args)
                XCTAssertTrue(error?.contains(says) == true, "\(args): \(error ?? "none")")
                XCTAssertEqual(out, "", "\(args)")
                XCTAssertEqual(pressed, [])
                for other in ["https://", ".example", "Home", "--url", "--tab-in-window", "--document"] { XCTAssertFalse(error?.contains(other) == true, "\(args): \(error ?? "")") }
            }
        }
        // One window of the profile has no id, or is not among the ones Accessibility shows: it was not looked at. No
        // other window is, in its place.
        let withoutID = listed + [.titledTabs(id: nil, profile: "Work", urls: [])], hidden = listed + [.titledTabs(id: 44, profile: "Work", urls: [])]
        var readable = windows() // so that a look at all windows would find the dialog
        readable.unreadableNodes = []
        for (args, listed) in [(["--profile", "Work"], withoutID), (["--profile", "Work"], hidden), (["--window", "3", "--profile", "Work"], withoutID)] {
            for command in ["list", "dismiss"] {
                let unread = await run(command, args, readable, listed: listed)
                XCTAssertTrue(unread.error?.contains("could not inspect its scope") == true, "\(args): \(unread)")
                XCTAssertEqual(unread.pressed, [])
            }
        }
    }

    // spectra-scenario: scoped-dialog-inspection / A profile or a numbered window / none and several in a profile
    func testWhatIsSaidAboutAProfile() async {
        var none = windows()
        none.nodes[1]!.children = []
        let empty = await run("list", ["--profile", "Work"], none)
        XCTAssertEqual(empty.out, "the windows of profile \"Work\"\nno blocking dialog found\n")
        let nothing = await run("dismiss", ["--profile", "Work"], none)
        XCTAssertTrue(nothing.error?.hasPrefix("no blocking dialog found in the windows of profile \"Work\".") == true, "\(nothing)")
        var two = windows()
        two.nodes[20]!.children = [21]
        two.nodes[21] = .init(role: "AXSheet", children: [22])
        two.nodes[22] = .init(role: "AXStaticText", text: "Second question")
        for command in ["list", "dismiss"] {
            let several = await run(command, ["--profile", "Work"], two)
            XCTAssertTrue(several.error?.contains("2 native dialog candidates were found in the windows of profile \"Work\"") == true, "\(several)")
            XCTAssertTrue(several.error?.contains("  [1] \"Source Body\"\n  [2] \"Second question\"\n") == true, "\(several)")
            XCTAssertEqual(several.pressed, [])
        }
    }

    /// A second dialog that opened between the look and the press: the same two messages, with and without a scope.
    // spectra-scenario: scoped-dialog-inspection / Two dialogs in the scope / a second one before the press
    func testASecondDialogBeforeThePressIsSaidWithTheScope() async throws {
        var two = windows()
        two.unreadableNodes = []
        two.nodes[20]!.children = [21]
        two.nodes[21] = .init(role: "AXSheet", children: [22])
        two.nodes[22] = .init(role: "AXStaticText", text: "Second question")
        var one = windows()
        one.unreadableNodes = []
        let scoped = await run("dismiss", ["--profile", "Work"], one, beforePress: two), all = await run("dismiss", [], one, beforePress: two)
        XCTAssertTrue(scoped.error?.contains("2 native dialog candidates were found in the windows of profile \"Work\"") == true, "\(scoped)")
        XCTAssertTrue(scoped.error?.contains("  [1] \"Source Body\"\n  [2] \"Second question\"\n") == true, "\(scoped)")
        XCTAssertTrue(all.error?.contains("2 native dialog candidates were found; refusing") == true, "\(all)")
        for text in ["Source Body", "Second question"] { XCTAssertFalse(all.error?.contains(text) == true, "\(all)") }
        XCTAssertEqual(scoped.pressed + all.pressed, [])
    }

    /// A dialog that was closed between the look and the press did not change: there is none.
    // spectra-scenario: scoped-dialog-inspection / The dialog is gone before the press / a dialog that is gone
    func testADialogThatIsGoneBeforeThePressIsReportedAsGone() async {
        var one = windows()
        one.unreadableNodes = []
        var gone = one
        gone.nodes[1]!.children = []
        for (args, says) in [(["--profile", "Work"], "no blocking dialog was found any more in the windows of profile \"Work\" — nothing was clicked"),
                             (["--window-id", "42"], "no blocking dialog was found any more in Safari window id 42 — nothing was clicked"),
                             ([], "no blocking dialog was found any more — nothing was clicked")] {
            let refused = await run("dismiss", args, one, beforePress: gone)
            XCTAssertTrue(refused.error?.contains(says) == true, "\(args): \(refused)")
            XCTAssertTrue(refused.error?.contains(DialogListCommand.undetectedDialogGuidance) == true, "\(args): \(refused)")
            for text in ["now reads", "no readable message", "Source Body", "dialog list"] { XCTAssertFalse(refused.error?.contains(text) == true, "\(args): \(refused)") }
            XCTAssertEqual(refused.pressed, [], "\(args)")
        }
    }

    /// Behind a locked screen a window that Safari does not give is not missing.
    // spectra-scenario: scoped-dialog-inspection / A profile or a numbered window / a locked screen
    func testALockedScreenIsReportedBeforeAMissingWindow() async {
        for args in [["--profile", "Play"], ["--window", "9"], ["--window", "9", "--profile", "Work"], ["--window-id", "42"], []] {
            for command in ["list", "dismiss"] {
                // The second one: another user is in front, or nobody is logged in.
                for (session, error) in [(["CGSSessionScreenIsLocked": true], SafariBrowserError.guiSessionLocked),
                                         ([kCGSessionOnConsoleKey as String: false], .guiSessionUnavailable), ([kCGSessionLoginDoneKey as String: false], .guiSessionUnavailable)] {
                    let refused = await run(command, args, session: session)
                    XCTAssertEqual(refused.error, error.localizedDescription, "\(command) \(args) \(session)")
                    XCTAssertEqual(refused.pressed, [])
                }
            }
        }
    }

    /// A profile has several windows, so the one that still has a dialog is named.
    // spectra-scenario: scoped-dialog-inspection / After the press / another window of the profile
    // spectra-scenario: scoped-dialog-inspection / After the press / what is said
    func testTheWindowThatHasADialogAfterThePressIsNamed() async {
        var after = windows()
        after.nodes[1]!.children = []
        after.nodes[20]!.children = [21]
        after.nodes[21] = .init(role: "AXSheet", children: [22])
        after.nodes[22] = .init(role: "AXStaticText", text: "Second question")
        let pressed = await run("dismiss", ["--profile", "Work"], after: after)
        XCTAssertEqual(pressed.pressed, [7], "\(pressed)")
        XCTAssertTrue(pressed.out.hasPrefix("Safari window id 42\n"), pressed.out)
        XCTAssertTrue(pressed.out.hasSuffix("pressed; a dialog is still present in Safari window id 43: \"Second question\"\n"), pressed.out)
        // The same dialog, but in the other window by the time of the press: it is not the one that was read.
        var moved = windows()
        moved.nodes[20]!.children = moved.nodes[1]!.children
        moved.nodes[1]!.children = []
        let refused = await run("dismiss", ["--profile", "Work"], beforePress: moved)
        XCTAssertEqual(refused.pressed, [], "\(refused)")
        XCTAssertTrue(refused.error?.contains("the dialog that is open now is in another Safari window than the one that was read") == true, "\(refused)")
        // None and two: all windows of the profile were looked at, and that is what is said.
        var none = after
        none.nodes[20]!.children = []
        let gone = await run("dismiss", ["--profile", "Work"], after: none)
        XCTAssertTrue(gone.out.hasSuffix("inspection scope: the windows of profile \"Work\"\npressed; no dialog remains\n"), gone.out)
        var two = after
        two.nodes[1]!.children = [23]
        two.nodes[23] = .init(role: "AXSheet")
        let several = await run("dismiss", ["--profile", "Work"], after: two)
        XCTAssertTrue(several.out.hasSuffix("pressed; more than one dialog is now present in the windows of profile \"Work\"; inspect Safari before another action\n"), several.out)
    }

    // spectra-scenario: scoped-dialog-inspection / Two dialogs in the scope / no text without a scope
    func testWithoutAScopeSeveralDialogsAreCountedAndNotQuoted() async {
        var two = windows()
        two.unreadableNodes = []
        two.nodes[8]!.children = [30]
        two.nodes[30] = .init(role: "AXSheet")
        for command in ["list", "dismiss"] {
            let several = await run(command, [], two)
            XCTAssertTrue(several.error?.contains("2 native dialog candidates were found; refusing") == true, "\(several)")
            XCTAssertTrue(several.error?.contains("`--profile`") == true, "\(several)")
            XCTAssertFalse(several.error?.contains("Source Body") == true, "\(several)")
        }
    }

    // spectra-scenario: scoped-dialog-inspection / A profile or a numbered window / the expected window is outside
    func testAnExpectedWindowHasToBeInTheScope() async {
        let expectation = ["--expect-window-id", "42", "--expect-message", "Source Body"]
        let inside = await run("dismiss", ["--profile", "Work"] + expectation)
        XCTAssertEqual(inside.pressed, [7], "\(inside)")
        var both = windows() // the other window of Work has one too, and is not looked at
        both.nodes[20]!.children = [21]
        both.nodes[21] = .init(role: "AXSheet")
        let narrowed = await run("dismiss", ["--profile", "Work"] + expectation, both)
        XCTAssertEqual(narrowed.pressed, [7], "\(narrowed)")
        for args in [["--profile", "Home"], ["--window", "1"]] {
            let outside = await run("dismiss", args + expectation)
            XCTAssertEqual(outside.error, DialogDismissCommand.expectationMismatch, "\(args)")
            XCTAssertEqual(outside.pressed, [])
        }
    }

    /// The id of the N-th window comes from one small query; nothing is enumerated for it.
    func testANumberedWindowIsReadWithoutListingTheOthers() async throws {
        let provider = windows()
        try await GUISession.$live.withValue(GUISession { [:] }) {
            try await GlobalDialogProbe.$shared.withValue(GlobalDialogProbe { provider }) {
                try await DaemonRequestContext.$appleScriptRunner.withValue({ script in
                    XCTAssertTrue(script.contains("id of window 2"), script)
                    return "42\u{1D}1"
                }) {
                    let scope = try await DialogScopeOptions.parse(["--window", "2"]).resolve()
                    XCTAssertEqual(scope, .window(42))
                }
            }
        }
    }

    /// Before Safari is asked anything: `parse` runs the checks.
    // spectra-scenario: scoped-dialog-inspection / Options that name no window / what is refused
    func testOptionsThatNameNoWindowAreRefused() {
        for (args, says) in [(["--window", "0"], "--window must be a positive number"), (["--window=-1"], "--window must be a positive number"),
                             (["--window-id", "0"], "--window-id must be a positive"), (["--window", "1", "--window-id", "42"], "exclude each other"),
                             (["--profile", ""], "--profile needs the name"), (["--profile", " "], "--profile needs the name"),
                             (["--profile", "a\u{1B}[2J"], "--profile needs the name"), (["--profile", "a\u{9B}b"], "--profile needs the name"), (["--profile", "a\u{7F}"], "--profile needs the name"), (["--url", "a"], "Unknown option '--url'")] {
            XCTAssertThrowsError(try DialogListCommand.parse(args), "\(args)") {
                XCTAssertTrue(DialogListCommand.message(for: $0).contains(says), "\(args): \(DialogListCommand.message(for: $0))")
            }
            XCTAssertThrowsError(try DialogDismissCommand.parse(["--button", "OK"] + args), "\(args)") {
                XCTAssertTrue(DialogDismissCommand.message(for: $0).contains(says), "\(args): \(DialogDismissCommand.message(for: $0))")
            }
        }
    }

    /// What says to run `dialog list` again says to give the options again: without them it can find another dialog.
    func testTheAdviceToListAgainNamesTheOptionsOfTheScope() {
        for error in [SafariBrowserError.dialogButtonNotFound(titled: "a", available: ["b"]), .dialogChangedBeforePress(nowMessage: "a", nowButtons: ["b"]),
                      .dialogPressUnconfirmed(axError: -25204, certainlyNotDelivered: false)] {
            XCTAssertTrue(error.localizedDescription.contains("dialog list`, with the same `--window-id`, `--window` or `--profile` if one was given"), error.localizedDescription)
        }
    }
}
