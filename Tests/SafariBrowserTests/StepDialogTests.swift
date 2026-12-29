import Foundation
import XCTest
@testable import SafariBrowser

/// #493: the dialog that a step of a script may answer.
final class StepDialogTests: XCTestCase {
    typealias Provider = DialogTreeScannerTests.Provider
    private static let heading = "來自「https://forms.example」：", question = "確定送出？"

    /// Safari with its windows, the dialogs that the step opens, and the step itself, which ends only when they are answered.
    private final class Page: StepDispatcher, @unchecked Sendable {
        struct Dialog { var window = 4711, texts = [StepDialogTests.heading, StepDialogTests.question], buttons = ["取消", "好"], readable = true, field = false }
        private let lock = NSLock()
        private var open: [Dialog] = [], pressed: [String] = [], ran: [String] = [], words: [String] = [], direct: [Bool] = [], isStopped = false, looked = 0, failed: SafariBrowserError?
        /// What the step opens, one after the other. The page stands still until each is answered.
        var opens: [Dialog] = [.init()]
        /// Whether the command of the step ends before the dialog comes, as with a timer of the page.
        var later = false
        /// How many looks after the press still see the dialog.
        var lingers = 0
        var fails: SafariBrowserError?
        /// Whether what the step opens is there when it fails.
        var failsWithDialog = false
        /// How many times Safari does not say which tab the window shows, once the command runs.
        var silences = 0
        /// What the page has instead of the dialog, look by look; nil is no dialog.
        var instead: [Dialog?] = []
        /// How the step ends after the press, and what the window shows then.
        var failsAfterPress: SafariBrowserError?, shownAfterPress: Int?
        /// The tab that the window shows once the command runs.
        var shownThen: Int?, anchorErrorThen: SafariBrowserError?
        /// The step ends with this error at the read just before the press.
        var failsAtPress: SafariBrowserError?
        /// The dialog is gone by the read just before the press.
        var goneAtPress = false
        /// What the read just before the press finds instead.
        var beforePress: Dialog?
        var outcome = SafariBridge.DialogPressOutcome.pressed
        var pinned = PinFakeSafari()

        var presses: [String] { lock.withLock { pressed } }
        var calls: [String] { lock.withLock { ran } }
        /// Whether each command kept away from the daemon.
        var kept: [Bool] { lock.withLock { direct } }
        /// Whether the command that no dialog came for was told to stop.
        var wasStopped: Bool { lock.withLock { isStopped } }
        /// The command goes on until it is stopped.
        var goesOn = false
        /// Without the target of the run.
        var own: [String] { lock.withLock { words } }
        func put(_ dialog: Dialog) { lock.withLock { open.append(dialog) } }

        private func provider(_ dialog: Dialog?) -> Provider {
            var nodes: [Int: DialogTreeScannerTests.Node] = [:], roots: [Int] = []
            for (index, id) in [4711, 5822, 6933].enumerated() {
                let window = (index + 1) * 100
                roots.append(window)
                var children: [Int] = []
                if let dialog, dialog.window == id {
                    children = [window + 1]
                    var inside: [Int] = []
                    for (n, text) in dialog.texts.enumerated() {
                        inside.append(window + 10 + n)
                        nodes[window + 10 + n] = .init(role: "AXStaticText", text: text)
                    }
                    if dialog.field {
                        inside.append(window + 40)
                        nodes[window + 40] = .init(role: "AXTextField")
                    }
                    for (n, title) in dialog.buttons.enumerated() {
                        inside.append(window + 50 + n)
                        nodes[window + 50 + n] = .init(role: "AXButton", title: title)
                    }
                    nodes[window + 1] = .init(subrole: "AXDialog", children: inside)
                }
                nodes[window] = .init(role: "AXWindow", children: children, id: id)
            }
            var provider = Provider(roots: roots, nodes: nodes)
            if let dialog, !dialog.readable { provider.unreadableNodes = [([4711, 5822, 6933].firstIndex(of: dialog.window)! + 1) * 100 + 10] }
            return provider
        }

        private func look() -> Provider {
            lock.withLock {
                looked += 1
                // The first look is the one before the step.
                if !ran.isEmpty, !instead.isEmpty { return provider(instead.removeFirst()) }
                return provider(open.first)
            }
        }

        private func press(_ node: Int) -> SafariBridge.DialogPressOutcome {
            lock.withLock {
                guard let dialog = open.first else { return .noDialogFound }
                pressed.append(dialog.buttons[node % 100 - 50])
                guard case .pressed = outcome else { return outcome }
                let gone = looked + lingers
                if lingers == 0 { open.removeFirst() } else {
                    Task { [self] in
                        while lock.withLock({ looked < gone }) { try await Task.sleep(for: .milliseconds(5)) }
                        lock.withLock { _ = open.removeFirst() }
                    }
                }
                return .pressed
            }
        }

        func dispatch(cmd: String, args: [String], sharedTargetArgs: [String]) async throws -> String {
            // Before `ran`, which lets the looks see what comes instead.
            if cmd.hasPrefix("click"), ran.isEmpty { pinned.anchorSilences = silences }
            lock.withLock {
                ran.append(CommandDispatch.invocation(cmd: cmd, args: args, sharedTargetArgs: sharedTargetArgs).joined(separator: " "))
                words.append(([cmd] + args).joined(separator: " "))
                direct.append(CommandDispatch.avoidsDaemon)
            }
            guard cmd.hasPrefix("click") else { return "x" }
            if goesOn {
                do { try await Task.sleep(for: .seconds(20)) } catch { lock.withLock { isStopped = true }; throw error }
            }
            if let shownThen { pinned.shownTab = shownThen }
            if let anchorErrorThen { pinned.anchorError = anchorErrorThen }
            if let fails {
                if failsWithDialog { opens.forEach(put) }
                throw fails
            }
            if later {
                Task { try await Task.sleep(for: .milliseconds(60)); opens.forEach(put) }
                return "clicked"
            }
            for dialog in opens {
                let count = presses.count
                put(dialog)
                while presses.count == count {
                    if let error = lock.withLock({ failed }) { throw error }
                    try await Task.sleep(for: .milliseconds(5))
                }
            }
            if let shownAfterPress { pinned.shownTab = shownAfterPress }
            if let failsAfterPress { throw failsAfterPress }
            return "clicked"
        }

        /// Runs a click with a dialog and one more step.
        func run(_ dialog: String = StepDialogTests.meant, _ args: String = ##""#send", "--window-id", "4711""##, target: [String] = [],
                 onError: String = "continue", secrets: ScriptSecrets = ScriptSecrets([]), values: [String: String] = [:]) async throws -> [StepResult] {
            let steps = try ScriptInterpreter.parseScript(
                source: #"[{"cmd": "click", "args": [\#(args)], "onError": "\#(onError)", "dialog": \#(dialog)}, {"cmd": "get url", "args": ["--window-id", "4711"]}]"#, maxSteps: 9)
            let boundary = DialogPressBoundary(provider: { [self] _ in
                if let failsAtPress {
                    lock.withLock { failed = failsAtPress }
                    Thread.sleep(forTimeInterval: 0.3)
                }
                if goneAtPress { lock.withLock { open.removeAll() } }
                return beforePress.map { self.provider($0) } ?? look()
            }, press: { node, _, _ in self.press(node) })
            return try await pinned.drive {
                try await GUISession.$live.withValue(GUISession { [:] }) {
                    try await GlobalDialogProbe.$shared.withValue(GlobalDialogProbe { self.look() }) {
                        try await DialogPressBoundary.$current.withValue(boundary) {
                            try await ScriptInterpreter(dispatcher: self, values: values, redact: secrets.redacted)
                                .runSteps(steps, target: try TargetOptions.parse(target))
                        }
                    }
                }
            }
        }
    }

    private static func dialog(from: String = "https://forms.example", _ message: String = question, _ button: String = "好", within: Int = 1500) -> String {
        #"{"from": "\#(from)", "message": "\#(message)", "button": "\#(button)", "within": \#(within)}"#
    }
    private static let meant = dialog()

    // MARK: What is pressed

    // spectra-scenario: script-exec / A dialog of a step / what is pressed
    func testTheButtonIsPressedWhileTheStepRunsAndTheNextStepFollows() async throws {
        for later in [false, true] {
            let page = Page()
            page.later = later
            let results = try await page.run()
            XCTAssertEqual(results.map(\.status), [.ok, .ok], "\(results)")
            XCTAssertEqual(results.first?.value, "clicked")
            XCTAssertEqual(page.presses, ["好"])
            XCTAssertEqual(page.calls.count, 2)
            XCTAssertEqual(page.kept, [true, false], "the daemon would stand still with the click, and with it the questions to Safari")
        }
    }

    // spectra-scenario: script-exec / A dialog of a step / a command that has not ended
    func testACommandThatHasNotEndedIsStoppedWithTheRun() async throws {
        let page = Page()
        page.goesOn = true
        let results = try await page.run(Self.dialog(within: 300))
        XCTAssertEqual(results.map(\.errorCode), ["dialogNotPressed"])
        XCTAssertTrue(results[0].errorMessage?.contains("no dialog came within 300 ms") == true && results[0].errorMessage?.contains("was stopped") == true, "\(results)")
        for _ in 0..<200 where !page.wasStopped { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(page.wasStopped, "it would click after the run is over")
    }

    // spectra-scenario: script-exec / A dialog of a step / one of the three is another
    func testNothingIsPressedWhenOneOfTheThreeIsAnother() async throws {
        let others: [(String, Page.Dialog)] = [
            ("another text", .init(texts: [Self.heading, "確定刪除？"])),
            ("more in front of the text", .init(texts: [Self.heading, "全部刪除。確定送出？"])),
            ("more behind it", .init(texts: [Self.heading, "確定送出？ "])),
            ("another address", .init(texts: ["來自「https://forms.example.org」：", Self.question])),
            ("the address in what the page says", .init(texts: ["來自「https://evil.example」：", "「https://forms.example」：" + Self.question])),
            ("both addresses in the heading", .init(texts: ["來自「https://evil.example」： https://forms.example", Self.question])),
            ("another port", .init(texts: ["來自「https://forms.example:8443」：", Self.question])),
            ("no heading", .init(texts: [Self.question])),
            ("a third text", .init(texts: [Self.heading, Self.question, "另外"])),
            ("no such button", .init(buttons: ["取消", "好的"])),
            ("two of them", .init(buttons: ["好", "好"])),
            ("a field to write in", .init(field: true)),
        ]
        for (name, dialog) in others {
            let page = Page()
            page.opens = [dialog]
            let results = try await page.run()
            XCTAssertEqual(results.map(\.errorCode), ["dialogNotPressed"], name)
            XCTAssertEqual(page.presses, [], name)
            XCTAssertEqual(page.calls.count, 1, "\(name): nothing runs after it, whatever onError says")
        }
        let page = Page()
        page.opens = [others[0].1]
        let message = try await page.run().first?.errorMessage ?? ""
        for part in ["確定刪除？", "https://forms.example", "取消", "still open"] { XCTAssertTrue(message.contains(part), message) }
    }

    /// The heading is in the language of Safari; only the address in it counts.
    func testTheHeadingCanBeInAnyLanguage() throws {
        let raw = AnyCodableTests.object(Self.meant)
        let meant = try StepDialog(raw, of: "click #a")
        for (heading, fits) in [("From “https://forms.example”:", true), ("https://forms.example says", true), ("From:https://forms.example:", true), ("https://forms.example:：", true), ("From [https://forms.example]:", true), ("Witryna „https://forms.example” wyświetla komunikat:", true), ("Von „https://forms.example“:", true), ("Från ”https://forms.example”:", true), ("„https://forms.example”x“:", false), ("來自【https://forms.example】", true), ("來自：https://forms.example", true), ("１https://forms.example:", false), ("(https://forms.example)", true), ("From “https://forms.example)”:", false), ("From “https://forms.example”.other”:", false), ("(https://forms.example).other", false), ("https://forms.example):", false), ("來自「https://forms.example」」：", false), ("https://forms.example:", true), ("「https://forms.example」の内容:", true),
                                ("來自https://forms.example：", true), ("https://forms.example:8443", false), ("https://forms.example例", false), ("https://forms.example/a", false),
                                ("xhttps://forms.example", false), ("From “https://forms.example;other”:", false), ("From “https://forms.example).other.example”:", false), ("From “https://forms.example”: a", true), ("https://forms.example~other", false),
                                ("From “https://forms.example?mode=delete”:", false), ("https://forms.example#a", false), ("https://forms.example:x", false), ("/https://forms.example", false), ("https://a.https://forms.example", false), ("https://forms.example https://other.example", false), ("From “https://forms.example” https://other.example", false), ("", false)] {
            XCTAssertEqual(meant.button(on: .init(message: "", buttons: ["取消", "好"], parts: [heading, Self.question])), fits ? 1 : nil, heading)
        }
        for (heading, address) in [("From [http://[::1]:8080]:", "http://[::1]:8080"), ("From [http://[::1]]:", "http://[::1]"), ("From “http://[::1]”:", "http://[::1]"), ("From http://[::1]:", "http://[::1]"), ("https://forms.example\u{200B}.other says", "https://forms.example\u{200B}.other"), ("https://forms.example\u{3000}says", "https://forms.example")] {
            XCTAssertEqual(StepDialog.address(in: heading), address)
        }
        // The mark of the heading is not a part of what the script has.
        XCTAssertNil(StepDialog(from: "https://forms.example」", message: Self.question, button: "好").button(on: .init(message: "", buttons: ["好"], parts: [Self.heading, Self.question])))
        // Two spellings of a letter are two texts, and only line breaks at the ends are not compared.
        let accent = StepDialog(from: "https://a.example", message: "caf\u{E9}", button: "OK")
        for (text, fits) in [("caf\u{E9}", true), ("caf\u{E9}\n", true), ("cafe\u{301}", false), (" caf\u{E9}", false)] {
            XCTAssertEqual(accent.button(on: .init(message: "", buttons: ["OK"], parts: ["From “https://a.example”:", text])), fits ? 0 : nil, text)
        }
    }

    // spectra-scenario: script-exec / A dialog of a step / when nothing is pressed
    func testWhatEndsTheRunWithoutAPress() async throws {
        let none = Page()
        none.opens = []
        let missing = try await none.run(Self.dialog(within: 300))
        XCTAssertEqual(missing.map(\.errorCode), ["dialogNotPressed"])
        XCTAssertTrue(missing[0].errorMessage?.contains("no dialog came within 300 ms") == true, "\(missing)")

        // The dialog of another window is not that of the step.
        let neighbour = Page()
        neighbour.opens = [.init(window: 5822)]
        let elsewhere = try await neighbour.run(Self.dialog(within: 300))
        XCTAssertEqual(elsewhere.map(\.errorCode), ["dialogNotPressed"])
        XCTAssertEqual(neighbour.presses, [])

        // One that is there before the step.
        let early = Page()
        early.put(.init())
        let before = try await early.run()
        XCTAssertEqual(before.map(\.errorCode), ["dialogNotPressed"])
        XCTAssertTrue(before[0].errorMessage?.contains("was not run") == true, "\(before)")
        XCTAssertEqual([early.calls.count, early.presses.count], [0, 0])

        let unreadable = Page()
        unreadable.opens = [.init(readable: false)]
        let half = try await unreadable.run(Self.dialog(within: 300))
        XCTAssertEqual(half.map(\.errorCode), ["dialogNotPressed"])
        XCTAssertTrue(half[0].errorMessage?.contains("looked at whole") == true, "\(half)")
        XCTAssertEqual(unreadable.presses, [])
    }

    // spectra-scenario: script-exec / A dialog of a step / a tab that its window does not show
    func testAStepWhoseTabIsNotShownIsNotRun() async throws {
        let page = Page()
        let results = try await page.run(Self.meant, ##""#send", "--url", "home.example/2""##)
        XCTAssertEqual(results.map(\.errorCode), ["dialogNotPressed"])
        XCTAssertTrue(results[0].errorMessage?.contains("shows another tab") == true, "\(results)")
        XCTAssertEqual(page.calls, [])
    }

    // spectra-scenario: script-exec / A dialog of a step / the window of the step
    func testTheWindowIsThatOfTheStep() async throws {
        for (args, target, window) in [(##""#send", "--url", "work.example/b1""##, [], 6933), (##""#send""##, ["--window-id", "5822"], 5822),
                                       (##""#send", "--profile", "Work""##, ["--window-id", "4711"], 5822)] {
            let page = Page()
            page.opens = [.init(window: window)]
            let results = try await page.run(Self.meant, args, target: target)
            XCTAssertEqual(results.map(\.status), [.ok, .ok], "\(args) \(results)")
        }
    }

    // spectra-scenario: script-exec / A dialog of a step / after the press
    func testASecondDialogIsNotAnswered() async throws {
        let twice = Page()
        twice.opens = [.init(), .init()]
        let results = try await twice.run()
        XCTAssertEqual(results.map(\.errorCode), ["dialogNotOver"])
        XCTAssertEqual(twice.presses, ["好"])

        let slow = Page()
        slow.lingers = 3
        let lingering = try await slow.run()
        XCTAssertEqual(lingering.map(\.status), [.ok, .ok], "\(lingering)")
        XCTAssertEqual(slow.presses, ["好"], "a dialog that is on its way out is not pressed twice")

        // One that is still there after that is not on its way out.
        let stays = Page()
        stays.lingers = 40
        let staying = try await stays.run()
        XCTAssertEqual(staying.map(\.errorCode), ["dialogNotOver"], "\(staying)")
        XCTAssertEqual(stays.presses, ["好"])

        // Neither is one that comes after a look that saw none, also when it says the same.
        let again = Page()
        again.opens = [.init(), .init()]
        again.instead = [.init(), .init(), nil]
        let start = ContinuousClock.now, back = try await again.run()
        XCTAssertEqual(back.map(\.errorCode), ["dialogNotOver"], "\(back)")
        XCTAssertLessThan(ContinuousClock.now - start, .seconds(3), "it is not waited for")

        // One that says something else is a second one, whenever it is seen.
        let changed = Page()
        changed.opens = [.init(), .init(texts: [Self.heading, "真的？"])]
        let began = ContinuousClock.now
        let second = try await changed.run()
        XCTAssertEqual(second.map(\.errorCode), ["dialogNotOver"])
        XCTAssertLessThan(ContinuousClock.now - began, .seconds(3), "it is not taken for the first one on its way out")

        // Half of another one is not the rest of the first, and neither is one with a field.
        for next in [Page.Dialog(texts: ["真的？"], buttons: ["取消"]), .init(field: true), .init(buttons: ["好"]), .init(texts: [Self.heading, Self.heading]),
                     .init(texts: [Self.heading, Self.question, Self.question], buttons: []), .init(texts: [Self.heading], buttons: ["好", "好"]), .init(texts: [Self.heading], buttons: ["好"])] {
            let half = Page()
            half.opens = [.init(), next]
            // No look between the two: only what it says tells that it is another one.
            half.instead = [.init(), .init(), next]
            let start = ContinuousClock.now, ended = try await half.run()
            XCTAssertEqual(ended.map(\.errorCode), ["dialogNotOver"], "\(ended)")
            XCTAssertLessThan(ContinuousClock.now - start, .seconds(3))
        }

        let refused = Page()
        refused.outcome = .pressUnconfirmed(axError: -25202, certainlyNotDelivered: true)
        let untaken = try await refused.run()
        XCTAssertEqual(untaken.map(\.errorCode), ["dialogNotPressed"])
        XCTAssertEqual(refused.presses, ["好"], "it is tried once")
        XCTAssertTrue(untaken[0].errorMessage?.contains(Self.question) == true, "\(untaken)")

        let silent = Page()
        silent.outcome = .pressUnconfirmed(axError: -25204, certainlyNotDelivered: false)
        let unsure = try await silent.run()
        XCTAssertEqual(unsure.map(\.errorCode), ["dialogNotOver"])
        XCTAssertEqual(silent.presses, ["好"])
        XCTAssertTrue(unsure[0].errorMessage?.contains(Self.question) == true, "\(unsure)")
    }

    /// The page can put up another dialog between the look and the press.
    func testTheDialogIsJudgedAgainJustBeforeThePress() async throws {
        let page = Page()
        page.beforePress = .init(texts: [Self.heading, "確定刪除？"])
        let results = try await page.run(Self.dialog(within: 400))
        XCTAssertEqual(results.map(\.errorCode), ["dialogNotPressed"])
        XCTAssertEqual(page.presses, [])
        // The very same, but in another window: it is that of another page.
        let elsewhere = Page()
        elsewhere.beforePress = .init(window: 5822)
        let away = try await elsewhere.run(Self.dialog(within: 400))
        XCTAssertEqual(away.map(\.errorCode), ["dialogNotPressed"])
        XCTAssertEqual(elsewhere.presses, [])
        // Not all of a dialog yet, but with another heading.
        let half = Page()
        half.beforePress = .init(texts: ["來自「https://other.example」："], buttons: [])
        let halves = try await half.run(Self.dialog(within: 400))
        XCTAssertEqual(halves.map(\.errorCode), ["dialogNotPressed"])
        XCTAssertTrue(halves[0].errorMessage?.contains("not the one of the script") == true, "\(halves)")
        // The same one with a part missing is looked at again.
        let fading = Page()
        fading.beforePress = .init(buttons: [])
        let faded = try await fading.run(Self.dialog(within: 400))
        XCTAssertTrue(faded[0].errorMessage?.contains("could not be answered within 400 ms") == true, "\(faded)")
        XCTAssertEqual(fading.presses, [])
        // Also when it would do for the script: it is not the one that was looked at.
        let other = Page()
        other.beforePress = .init(buttons: ["好"])
        let changed = try await other.run(Self.dialog(within: 400))
        XCTAssertEqual(changed.map(\.errorCode), ["dialogNotPressed"])
        XCTAssertEqual(other.presses, [])
    }

    // spectra-scenario: script-exec / A dialog of a step / another tab by then
    func testNothingIsPressedWhenTheWindowShowsAnotherTabByThen() async throws {
        for (shown, error, part) in [(2, nil, "shows another tab by now"), (1, SafariBrowserError.appleScriptFailed("x"), "could not be answered within 400 ms")] {
            let page = Page()
            (page.shownThen, page.anchorErrorThen) = (shown, error)
            let results = try await page.run(Self.dialog(within: 400))
            XCTAssertEqual(results.map(\.errorCode), ["dialogNotPressed"])
            XCTAssertTrue(results[0].errorMessage?.contains(part) == true, "\(results)")
            XCTAssertEqual(page.presses, [])
        }
        // Before the command it does not run at all.
        for (shown, error, part) in [(2, nil, "shows another tab by now"), (1, SafariBrowserError.appleScriptFailed("x"), "did not say which tab")] {
            let page = Page()
            (page.pinned.shownTab, page.pinned.anchorError) = (shown, error)
            let results = try await page.run()
            XCTAssertEqual(results.map(\.errorCode), ["dialogNotPressed"])
            XCTAssertTrue(results[0].errorMessage?.contains(part) == true && results[0].errorMessage?.contains("was not run") == true, "\(results)")
            XCTAssertEqual(page.calls, [])
        }
    }

    /// The dialog that is pressed is the first right one that was seen, also when the press has to wait.
    func testAnotherDialogInTheMeantimeIsNotPressed() async throws {
        let half = Page.Dialog(texts: [Self.heading, "確定刪除？"], buttons: []), noButtons = Page.Dialog(buttons: [])
        // Also when the first was not seen whole.
        for (seen, silences, part) in [([Page.Dialog(), Page.Dialog(buttons: ["好"])], 1, "not the one of the script"), ([Page.Dialog(), nil], 1, "was gone"),
                                       ([half, nil], 0, "was gone"), ([noButtons, nil], 0, "was gone"), ([half], 0, "not the one of the script")] as [([Page.Dialog?], Int, String)] {
            let page = Page()
            (page.instead, page.silences) = (seen, silences)
            let results = try await page.run()
            XCTAssertEqual(results.map(\.errorCode), ["dialogNotPressed"], "\(results)")
            XCTAssertTrue(results[0].errorMessage?.contains(part) == true, "\(results)")
            XCTAssertEqual(page.presses, [])
        }
        let same = Page()
        (same.instead, same.silences) = ([.init(texts: [Self.heading], buttons: []), noButtons, .init(), noButtons], 1)
        let results = try await same.run()
        XCTAssertEqual(results.map(\.status), [.ok, .ok], "\(results)")
        XCTAssertEqual(same.presses, ["好"])
    }

    /// The step can fail between the look and the press.
    func testAStepThatFailsJustBeforeThePress() async throws {
        let open = Page()
        open.failsAtPress = .timeout(seconds: 30)
        let results = try await open.run()
        XCTAssertEqual(results.map(\.errorCode), ["dialogNotPressed"], "\(results)")
        XCTAssertTrue(results[0].errorMessage?.contains("the step failed") == true, "\(results)")
        XCTAssertEqual(open.presses, [])
        let closed = Page()
        closed.goneAtPress = true
        let none = try await closed.run()
        XCTAssertTrue(none[0].errorMessage?.contains("was gone") == true && none[0].errorMessage?.contains(Self.question) == true, "\(none)")
        // With no dialog left, the error is that of the step.
        let gone = Page()
        (gone.failsAtPress, gone.goneAtPress) = (.elementNotFound("#send"), true)
        let own = try await gone.run()
        XCTAssertEqual(own.map(\.errorCode), ["elementNotFound", nil], "\(own)")
    }

    /// Another dialog that has all its parts ends the run, also when the right one stands there a moment later.
    func testADialogThatIsAnotherEndsTheRunAtOnce() async throws {
        let wrong = Page()
        wrong.instead = [.init(texts: [Self.heading, "確定刪除？"])]
        let results = try await wrong.run()
        XCTAssertEqual(results.map(\.errorCode), ["dialogNotPressed"])
        XCTAssertEqual(wrong.presses, [])
        // A field rules it out, whatever else is still missing.
        let field = Page()
        field.instead = [.init(texts: [Self.heading], buttons: [], field: true)]
        let prompt = try await field.run()
        XCTAssertEqual(prompt.map(\.errorCode), ["dialogNotPressed"], "\(prompt)")
        // One that is only half there is looked at again.
        let half = Page()
        half.instead = [.init(texts: [Self.heading], buttons: []), .init(texts: [Self.heading], buttons: [])]
        let whole = try await half.run()
        XCTAssertEqual(whole.map(\.status), [.ok, .ok], "\(whole)")
        XCTAssertEqual(half.presses, ["好"])
    }

    // spectra-scenario: script-exec / A dialog of a step / a step that fails while a dialog is open
    func testAStepThatFailsWithADialogOpenEndsTheRun() async throws {
        for dialog in [Page.Dialog(), .init(texts: [Self.heading, "確定刪除？"])] {
            let page = Page()
            (page.fails, page.failsWithDialog, page.opens) = (.timeout(seconds: 30), true, [dialog])
            let results = try await page.run()
            XCTAssertEqual(results.map(\.errorCode), ["dialogNotPressed"], "\(results)")
            XCTAssertTrue(results.first?.errorMessage?.contains("the step failed") == true, "\(results)")
            XCTAssertEqual(page.presses, [])
        }
    }

    // spectra-scenario: script-exec / A dialog of a step / the same tab for both
    func testTheCommandGetsTheTabThatIsLookedAt() async throws {
        for (args, target, call) in [(##""#send""##, ["--window", "1"], "click --window-id 4711 --tab-in-window 1 "),
                                     (##""#send", "--url", "work.example/b1", "--first-match""##, [], "click #send --url work.example/b1 --first-match"),
                                     (##""#send""##, ["--url", "work.example/b1"], "click #send --url work.example/b1"),
                                     (##""--profile", "Work", "#send""##, [], "click --window-id 5822 --tab-in-window 1 ")] {
            let page = Page()
            page.opens = []
            _ = try await page.run(Self.dialog(within: 300), args, target: target)
            let first = try XCTUnwrap(page.calls.first)
            XCTAssertTrue(first.hasPrefix(call), first)
            XCTAssertEqual(first.contains(" --profile=Work"), args.contains("Work"), first)
            XCTAssertTrue(first.contains(" #send"), first)
        }
        // The value that is missing here is not made up for by taking the target out.
        let wrong = Page()
        (wrong.fails, wrong.failsWithDialog) = (.appleScriptFailed("usage"), true)
        let results = try await wrong.run(Self.meant, ##""--file", "--window-id", "4711", "#send""##)
        XCTAssertEqual(wrong.own.first, "click --file --window-id 4711 #send", "as written, so that it fails by itself")
        XCTAssertEqual(results.map(\.errorCode), ["appleScriptFailed", nil], "an error as without a dialog: \(results)")
        XCTAssertEqual(wrong.presses, [], "a dialog that comes meanwhile is not that of the command")
        let help = Page()
        help.opens = []
        // A timer of the page brings the very dialog, which is not that of the command.
        help.later = true
        let told = try await help.run(Self.meant, ##""--help""##)
        XCTAssertEqual(help.presses, [])
        XCTAssertEqual(told.map(\.errorCode), ["dialogNotPressed"], "it is no error, but there was no dialog either: \(told)")
        XCTAssertTrue(told[0].errorMessage?.contains("only told about itself") == true, "\(told)")
        // What the step says of its target stays a word of the step: there, and only there, a secret in it is seen.
        let secret = Page()
        secret.opens = []
        _ = try await secret.run(Self.dialog(within: 300), ##""#send", "--url", "work.example/b1""##, target: ["--window-id", "4711"])
        XCTAssertEqual(secret.own.first, "click #send --url work.example/b1")
        let split = CommandDispatch.withoutTarget(cmd: "fill --url", args: ["a.example", "#a", "--window=2", "--", "--url", "x"])
        XCTAssertEqual([split.cmd] + split.args, ["fill", "#a", "--", "--url", "x"])
    }

    // spectra-scenario: script-exec / A dialog of a step / a target that is not found
    func testATargetThatIsNotFoundEndsTheRun() async throws {
        for args in [##""#send", "--url", "nowhere.example""##, ##""#send", "--url", "example""##] {
            let page = Page(), results = try await page.run(Self.meant, args)
            XCTAssertEqual(results.map(\.errorCode), ["dialogNotPressed"], "\(results)")
            XCTAssertTrue(results.first?.errorMessage?.contains("was not run") == true, "\(results)")
            XCTAssertEqual(page.calls, [])
        }
        // Without a target it is not known whether the page is meant that was opened in the background (#494).
        let notes = FileManager.default.temporaryDirectory.appendingPathComponent("notes-\(UUID().uuidString).json").path
        defer { [notes, notes + ".lock"].forEach { try? FileManager.default.removeItem(atPath: $0) } }
        try await BackgroundTabs.$file.withValue(notes) {
            XCTAssertTrue(BackgroundTabs.add(.init(window: 5822, tab: 2)))
            let page = Page(), results = try await page.run(Self.meant, ##""#send""##)
            XCTAssertEqual(results.map(\.errorCode), ["dialogNotPressed"], "\(results)")
            XCTAssertEqual(page.calls, [])
        }
        let secret = try await Page().run(Self.meant, ##""#send", "--url", "nowhere.example""##, secrets: ScriptSecrets(["nowhere"]))
        XCTAssertTrue(secret[0].errorMessage?.contains("nowhere") == false, "\(secret)")
    }

    // spectra-scenario: script-exec / A dialog of a step / a step that fails and a tab that is not shown
    func testAStepThatFailsInATabThatIsNotShownEndsTheRun() async throws {
        for pressed in [false, true] {
            let page = Page()
            if pressed { (page.failsAfterPress, page.shownAfterPress) = (.timeout(seconds: 30), 2) } else { (page.fails, page.shownThen) = (.timeout(seconds: 30), 2) }
            let results = try await page.run()
            XCTAssertEqual(results.map(\.errorCode), [pressed ? "dialogNotOver" : "dialogNotPressed"], "\(results)")
            XCTAssertTrue(results[0].errorMessage?.contains("is not known to show its tab any more") == true, "\(results)")
        }
    }

    // spectra-scenario: script-exec / A dialog of a step / a step that fails before its dialog
    func testTheErrorOfTheStepIsThatOfTheStep() async throws {
        let page = Page()
        page.fails = .elementNotFound("#send")
        let results = try await page.run()
        XCTAssertEqual(results.map(\.errorCode), ["elementNotFound", nil])
        XCTAssertEqual(page.presses, [])
    }

    // MARK: What the script says

    // spectra-scenario: script-exec / A dialog of a step / what is refused before the run
    func testADialogThatCannotBeMeantIsRefused() throws {
        func refusal(_ step: String) -> String? {
            do { _ = try ScriptInterpreter.parseScript(source: "[\(step)]", maxSteps: 9); return nil } catch { return (error as? ScriptParseError)?.message ?? "\(error)" }
        }
        func click(_ dialog: String) -> String { ##"{"cmd": "click", "args": ["#a"], "dialog": \##(dialog)}"## }
        XCTAssertNil(refusal(click(Self.meant)))
        for from in ["http://127.0.0.1:8080", "http://[::1]:8080", "https://例.example"] { XCTAssertNil(refusal(click(Self.dialog(from: from))), from) }
        XCTAssertNil(refusal(click(Self.dialog(from: "$site", "$text"))), "a reference is looked at when it has its value")
        for from in ["", "forms.example", "https://forms.example/", "https://forms.example/a", "https://", "HTTPS://forms.example", "https://a b", #"https://a\\b"#, "https://a.example:123456", "https://[:::]", "https://[.]", "https://bad%zz.example", "https://a\u{200B}"] {
            XCTAssertTrue(refusal(click(Self.dialog(from: from)))?.contains("'from'") == true, from)
        }
        for (dialog, part) in [(Self.dialog(""), "'message'"), (Self.dialog(" "), "'message'"), (Self.dialog("\u{200D}"), "'message'"), (Self.dialog("\u{2800}"), "'message'"), (Self.dialog("x", "\u{2060}"), "'button'"), (Self.dialog(from: "http://127.0.0.1:99999"), "port"), (Self.dialog("x", " "), "'button'"), (#"{"from": "https://a.example", "button": "OK"}"#, "needs 'from'"),
                               (Self.dialog(within: 0), "'within'"), (Self.dialog(from: "forms.example", "$text"), "'from'"), (Self.dialog(from: "$site", "x", " "), "'button'"), (#"{"from": "https://a.example", "message": "x", "button": "OK", "text": "y"}"#, "no key 'text'"), (#""OK""#, "an object")] {
            XCTAssertTrue(refusal(click(dialog))?.contains(part) == true, "\(dialog): \(refusal(click(dialog)) ?? "nil")")
        }
        for command in ["get url", "documents", "wait", "storage local clear", "snapshot"] {
            XCTAssertTrue(refusal(#"{"cmd": "\#(command)", "dialog": \#(Self.meant)}"#)?.contains("click, fill, js, press, type") == true, command)
        }
    }

    // spectra-scenario: script-exec / A dialog of a step / values in it
    func testTheThreeCanHaveValues() async throws {
        let page = Page()
        page.opens = [.init(texts: [Self.heading, "送出 7 號？"])]
        let good = try await page.run(Self.dialog(from: "$site", "送出 $n 號？", "$yes"), values: ["site": "https://forms.example", "n": "7", "yes": "好"])
        XCTAssertEqual(good.map(\.status), [.ok, .ok], "\(good)")
        for values in [["n": "7"], ["site": "forms.example", "n": "7"], ["site": "https://forms.example"]] {
            let other = Page(), results = try await other.run(Self.dialog(from: "$site", "送出 $n 號？"), values: values)
            XCTAssertEqual(results.map(\.errorCode), ["dialogNotPressed"], "\(values)")
            XCTAssertEqual(other.calls, [], "\(values)")
        }
        // A name can have a secret in it.
        let unknown = try await Page().run(Self.dialog("$hunter22"), secrets: ScriptSecrets(["hunter22"]))
        XCTAssertTrue(unknown[0].errorMessage?.contains("(secret)") == true && unknown[0].errorMessage?.contains("hunter22") == false, "\(unknown)")
        // A secret is not in the message.
        let secret = Page()
        secret.opens = [.init(texts: [Self.heading, "密碼 hunter22？"])]
        let shown = try await secret.run(secrets: ScriptSecrets(["hunter22"]))
        XCTAssertTrue(shown[0].errorMessage?.contains("(secret)") == true && shown[0].errorMessage?.contains("hunter22") == false, "\(shown)")
        // Nor is one that the command says when it fails, before a press and after one.
        let failing = Page(), late = Page()
        (failing.fails, failing.failsWithDialog) = (.appleScriptFailed("no hunter22"), true)
        (late.failsAfterPress, late.shownAfterPress) = (.appleScriptFailed("no hunter22"), 2)
        for page in [failing, late] {
            let said = try await page.run(secrets: ScriptSecrets(["hunter22"]))[0].errorMessage ?? ""
            XCTAssertTrue(said.contains("no (secret)") && !said.contains("hunter22"), said)
        }
    }

    func testANamedScriptKnowsTheNamesInADialog() async throws {
        func script(_ from: String) -> Data {
            Data(##"{"params": {"site": {}}, "steps": [{"cmd": "click", "args": ["#a"], "dialog": {"from": "\##(from)", "message": "x", "button": "OK"}}]}"##.utf8)
        }
        XCTAssertThrowsError(try NamedScript(script("$sitte"))) { XCTAssertTrue("\($0)".contains("sitte"), "\($0)") }
        let named = try NamedScript(script("$site"))
        let bad = try named.values(arguments: ["site=forms.example"], fromEnvironment: [], environment: [:])
        do { try await named.check(bad); XCTFail("found only when the step runs") } catch { XCTAssertTrue(error.localizedDescription.contains("'from'"), "\(error)") }
        try await named.check(try named.values(arguments: ["site=https://forms.example"], fromEnvironment: [], environment: [:]))
        // One that waits for the result of a step does not hide the others.
        let captured = try NamedScript(Data(##"{"params": {"site": {}}, "steps": [{"cmd": "get title", "var": "t"}, {"cmd": "click", "args": ["#a"], "dialog": {"from": "$site", "message": "$t", "button": "OK"}}]}"##.utf8))
        do { try await captured.check(try captured.values(arguments: ["site=forms.example"], fromEnvironment: [], environment: [:])); XCTFail("found only when the step runs") } catch { XCTAssertTrue(error.localizedDescription.contains("'from'"), "\(error)") }
        XCTAssertTrue(ScriptCommand.Run.stopped([.init(cmd: "click", onError: .continue)], [.error(step: 0, code: "dialogNotPressed", message: "")]))
        XCTAssertTrue(ScriptCommand.Run.stopped([.init(cmd: "click", onError: .continue)], [.error(step: 0, code: "dialogNotOver", message: "")]))
    }

    // spectra-scenario: script-exec / A dialog of a step / the daemon
    func testAScriptWithADialogDoesNotGoToTheDaemon() throws {
        for (step, route) in [(##"{"cmd": "click", "args": ["#a"]}"##, "daemon"), (##"{"cmd": "click", "args": ["#a"], "dialog": \##(Self.meant)}"##, "subprocess")] {
            let taken = ExecCommand.route(source: "[\(step)]", maxSteps: 9, pacingEnabled: false, daemonOptedIn: true)
            XCTAssertEqual(taken == .subprocess ? "subprocess" : "daemon", route)
        }
        let step = try XCTUnwrap(ScriptInterpreter.parseScript(source: ##"[{"cmd": "click", "args": ["#a"], "dialog": \##(Self.meant)}]"##, maxSteps: 9).first)
        let again = try JSONDecoder().decode(ScriptStep.self, from: JSONSerialization.data(withJSONObject: step.toDictionary()))
        XCTAssertEqual(again, step)
    }
}

private enum AnyCodableTests {
    static func object(_ json: String) -> AnyCodable { try! JSONDecoder().decode(AnyCodable.self, from: Data(json.utf8)) }
}
