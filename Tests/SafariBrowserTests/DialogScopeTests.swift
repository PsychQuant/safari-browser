import ArgumentParser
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
    private func run(_ command: String, _ args: [String], _ provider: Provider? = nil, listed: [FakeEnumeration.Window]? = nil) async -> (out: String, error: String?, pressed: [Int]) {
        let provider = provider ?? windows(), listed = listed ?? self.listed, pressed = Pressed()
        var out = "", failure: String?
        await GUISession.$live.withValue(GUISession { [:] }) {
            await GlobalDialogProbe.$shared.withValue(GlobalDialogProbe { provider }) {
                await DialogPressBoundary.$current.withValue(.init(provider: { _ in provider }, press: { node, _, _ in pressed.add(node); return .pressed })) {
                    await DaemonRequestContext.$appleScriptRunner.withValue({ script in
                        if script.contains("set windowCount to count of windows") { return FakeEnumeration.sourceForm(listed) }
                        throw SafariBrowserError.processTimedOut(command: "osascript", seconds: 2) // the small query of one window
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
            XCTAssertTrue(list.out.contains("Source Body") && list.out.contains("dialog dismiss --window-id 42 --button"), "\(args): \(list.out)")
            let dismiss = await run("dismiss", args)
            XCTAssertNil(dismiss.error, "\(args)")
            XCTAssertEqual(dismiss.pressed, [7], "\(args)")
        }
        for (args, command) in [([], "list"), ([], "dismiss"), (["--window", "1"], "list"), (["--profile", "Home"], "dismiss")] as [([String], String)] {
            let all = await run(command, args)
            XCTAssertTrue(all.error?.contains("inspection could not inspect its scope") == true, "\(args): \(all)")
            XCTAssertEqual(all.pressed, [])
        }
    }

    // spectra-scenario: scoped-dialog-inspection / A profile or a numbered window / nothing to look at
    func testAScopeWithoutAWindowIsAnErrorAndNotAnEmptyAnswer() async {
        for (args, says) in [(["--profile", "Play"], "(no window of profile \"Play\" is open)"), (["--window", "9"], "window 9"),
                             (["--window", "3", "--profile", "Work"], "window 3"), (["--window-id", "99", "--profile", "Work"], "window id 99")] {
            for command in ["list", "dismiss"] {
                let (out, error, pressed) = await run(command, args)
                XCTAssertTrue(error?.contains(says) == true, "\(args): \(error ?? "none")")
                XCTAssertEqual(out, "", "\(args)")
                XCTAssertEqual(pressed, [])
                if args.contains("--profile") { XCTAssertFalse(error?.contains("private.example") == true || error?.contains("Home") == true, "\(args): \(error ?? "")") }
            }
        }
        // One window of the profile has no id, or is not among the ones Accessibility shows: it was not looked at.
        let unread = await run("list", ["--profile", "Work"], listed: listed + [.titledTabs(id: nil, profile: "Work", urls: [])])
        XCTAssertTrue(unread.error?.contains("could not inspect its scope") == true, "\(unread)")
        let hidden = await run("list", ["--profile", "Work"], listed: listed + [.titledTabs(id: 44, profile: "Work", urls: [])])
        XCTAssertTrue(hidden.error?.contains("could not inspect its scope") == true, "\(hidden)")
    }

    // spectra-scenario: scoped-dialog-inspection / A profile or a numbered window / none and several in a profile
    func testWhatIsSaidAboutAProfile() async {
        var none = windows()
        none.nodes[1]!.children = []
        let empty = await run("list", ["--profile", "Work"], none)
        XCTAssertEqual(empty.out, "the windows of profile \"Work\"\nno blocking dialog found\n")
        var two = windows()
        two.nodes[20]!.children = [21]
        two.nodes[21] = .init(role: "AXSheet")
        for command in ["list", "dismiss"] {
            let several = await run(command, ["--profile", "Work"], two)
            XCTAssertTrue(several.error?.contains("2 native dialog candidates were found in the windows of profile \"Work\"") == true, "\(several)")
            XCTAssertTrue(several.error?.contains("Source Body") == true, "\(several)")
            XCTAssertEqual(several.pressed, [])
        }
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

    func testOptionsThatNameNoWindowAreRefused() {
        for args in [["--window", "0"], ["--window=-1"], ["--window", "1", "--window-id", "42"], ["--profile", " "], ["--url", "a"]] {
            XCTAssertThrowsError(try DialogListCommand.parse(args), "\(args)")
            XCTAssertThrowsError(try DialogDismissCommand.parse(["--button", "OK"] + args), "\(args)")
        }
    }
}
