import Foundation
import os
import XCTest
@testable import SafariBrowser

/// #399: without Accessibility the dialog probe cannot see a page `alert`, and a call into the tab it holds
/// times out with only the Console.app / System Events hint. When the probe was unavailable for that reason,
/// the timeout now comes with a line saying a page dialog may be blocking the tab. The error itself is
/// unchanged.
final class DialogHintWithoutAccessibilityTests: XCTestCase, @unchecked Sendable {
    private let target = SafariBridge.TargetDocument.windowID(71)

    private final class Counter: @unchecked Sendable {
        private let lock = NSLock()
        private var value = 0
        func next() { lock.withLock { value += 1 } }
        var count: Int { lock.withLock { value } }
    }

    /// Runs `doJavaScript` against a Safari whose every script fails (a timeout unless `timeout` is false);
    /// returns what the request printed.
    private func failedCall(
        probe: @escaping @Sendable (BlockingDialogGate.WindowKey) -> BlockingDialogState,
        environment: [String: String] = [:],
        singleProbe: Bool = false,
        timeout: Bool = true,
        daemon: Bool = false,
        calls: Int = 1,
        windows: WindowDialogObservation? = nil,
        looks: Counter = Counter(),
        listed: [FakeEnumeration.Window]? = nil,
        call: @escaping @Sendable (SafariBridge.TargetDocument) async throws -> String = { try await SafariBridge.doJavaScript("1+1", target: $0) },
        file: StaticString = #filePath, line: UInt = #line
    ) async -> String {
        let context = DaemonRequestContext(probe: probe, environment: environment)
        let target = self.target
        let runner: DaemonRequestContext.AppleScriptRunner = { script in
            if let listed, script == SafariBridge.listAllWindowsScript { return FakeEnumeration.sourceForm(listed) }
            if daemon { throw DaemonClient.Error.requestOutcomeUnknown(DaemonClient.Error.timedOut) }
            if timeout { throw SafariBrowserError.processTimedOut(command: "fixture", seconds: 30) }
            throw SafariBrowserError.appleScriptFailed("execution error: fixture (-2700)")
        }
        do {
            var look: (@Sendable () -> WindowDialogObservation)?
            if let windows { look = { looks.next(); return windows } }
            _ = try await WindowDialogObservation.$provider.withValue(look) {
              try await DaemonRequestContext.$current.withValue(context) { () async throws -> String in
                try await DaemonRequestContext.$appleScriptRunner.withValue(runner) { () async throws -> String in
                    for _ in 1..<calls { _ = try? await SafariBridge.doJavaScript("1+1", target: target) }
                    if singleProbe {
                        return try await BlockingDialogGate.withSingleProbe { () async throws -> String in
                            try await SafariBridge.doJavaScript("1+1", target: target)
                        }
                    }
                    return try await call(target)
                }
              }
            }
            XCTFail("expected the original error", file: file, line: line)
        } catch SafariBrowserError.processTimedOut(let command, let seconds) {
            XCTAssertTrue(timeout, "a timeout from a call that did not time out", file: file, line: line)
            XCTAssertEqual(command, "fixture", file: file, line: line)
            XCTAssertEqual(seconds, 30, file: file, line: line)
        } catch let error as DaemonClient.Error {
            XCTAssertTrue(daemon && error.isTimeout, "\(error)", file: file, line: line)
        } catch SafariBrowserError.appleScriptFailed(let message) {
            XCTAssertFalse(timeout, "the timeout was replaced: \(message)", file: file, line: line)
        } catch {
            XCTFail("unexpected \(error)", file: file, line: line)
        }
        return context.diagnostics.joined()
    }

    // spectra-scenario: blocking-dialog-probe / Alert after a form submit, no Accessibility / a js call without Accessibility
    func testATimeoutWithoutAccessibilitySaysAPageDialogMayBeBlockingTheTab() async {
        let printed = await failedCall(probe: { _ in .accessibilityDenied })
        XCTAssertTrue(printed.contains("one in another Safari window can do the same"), printed)
        XCTAssertTrue(printed.contains("a page dialog (alert, confirm, prompt) may be blocking this tab"), printed)
        XCTAssertTrue(printed.contains("window id 71 did not answer"), printed)
        XCTAssertTrue(printed.contains("cannot be confirmed without Accessibility"), printed)
        XCTAssertTrue(printed.contains("safari-browser setup"), printed)
        XCTAssertEqual(printed.components(separatedBy: "may be blocking this tab").count - 1, 1, printed)
    }

    /// `js` runs inside `withSingleProbe`: the entry probe spends the one probe the invocation gets, so the
    /// check after the timeout does not probe again and answers `unprobed`. The denial seen at entry still
    /// counts.
    func testTheHintStillAppearsWhenTheCheckAfterTheTimeoutMayNotProbeAgain() async {
        let probes = Counter()
        let printed = await failedCall(probe: { _ in probes.next(); return .accessibilityDenied }, singleProbe: true)
        XCTAssertEqual(probes.count, 1, "the check after the timeout was expected to be limited")
        XCTAssertTrue(printed.contains("may be blocking this tab"), printed)
    }

    func testATimeoutWithAWorkingProbeThatSawNoDialogAddsNoHint() async {
        let printed = await failedCall(probe: { _ in .clear })
        XCTAssertFalse(printed.contains("may be blocking"), printed)
    }

    func testATimeoutWithTheProbeSwitchedOffAddsNoHint() async {
        let printed = await failedCall(probe: { _ in .accessibilityDenied },
                                         environment: [BlockingDialogGate.optOutVariable: "1"])
        XCTAssertFalse(printed.contains("may be blocking"), printed)
    }

    /// Only a timeout is the observed symptom of a held tab; another AppleScript error is passed on as it is.
    func testAnAppleScriptErrorThatIsNotATimeoutAddsNoHint() async {
        let printed = await failedCall(probe: { _ in .accessibilityDenied },
                                         timeout: false)
        XCTAssertFalse(printed.contains("may be blocking"), printed)
    }

    func testTheGateRemembersADenialOnlyUntilItIsReset() {
        let gate = BlockingDialogGate(probe: { _ in .accessibilityDenied }, stderr: { _ in }, environment: [:])
        XCTAssertFalse(gate.dialogCannotBeRuledOutForLackOfAccessibility(after: .unprobed))
        gate.check(.id(71))
        XCTAssertTrue(gate.dialogCannotBeRuledOutForLackOfAccessibility(after: .unprobed))
        XCTAssertTrue(gate.dialogCannotBeRuledOutForLackOfAccessibility(after: .accessibilityDenied))
        XCTAssertFalse(gate.dialogCannotBeRuledOutForLackOfAccessibility(after: .clear))
        gate.reset()
        XCTAssertFalse(gate.dialogCannotBeRuledOutForLackOfAccessibility(after: .unprobed))
    }

    // MARK: - #489: a dialog in another window

    func windows(withDialog ids: [Int], complete: Bool = true, listed: Set<Int> = [71, 202, 303]) -> WindowDialogObservation {
        var snapshot = DialogTreeSnapshot<Int>()
        snapshot.observedWindowIDs = listed
        snapshot.isComplete = complete
        snapshot.candidates = ids.map {
            CapturedDialog(windowID: $0, element: 1, dialog: .init(message: "SECRET", buttons: ["SECRET"]), buttons: [])
        }
        return WindowDialogObservation(snapshot: snapshot)
    }

    /// While a dialog is open in one window, a page of any other gives no answer. The line names the window by its id
    /// and nothing of the dialog, which can be in a window of another profile. `js` has used its one probe by then.
    // spectra-scenario: blocking-dialog-probe / A dialog in another window / what the line says
    func testATimeoutNamesTheWindowThatHasADialog() async {
        let line = "a dialog keeps the page of its own window from answering, and can keep the pages of all other Safari windows from it too"
        let cases: [(windows: WindowDialogObservation, says: [String])] = [
            (windows(withDialog: [202]), ["window id 71 did not answer", "a dialog is open in window id 202", line, "dialog list --window-id 202"]),
            (windows(withDialog: [303, 202, 202], complete: false), ["a dialog may be open in window id 202 and window id 303 (not every Safari window could be read)", line, "dialog list --window-id 202"]),
            // `js "confirm(…)"` opens one in its own window, and the one probe of `js` is used up by then.
            (windows(withDialog: [50, 71]), ["a dialog is open in window id 50 and window id 71", line, "dialog list --window-id 71"]),
            (windows(withDialog: [], complete: false), ["not every Safari window could be read: ", line, "safari-browser dialog list"]),
            (windows(withDialog: []), []), (.unavailable(reason: "locked"), []),
            (windows(withDialog: [202], listed: [202, 303]), ["a dialog may be open in window id 202 (not every Safari window could be read, and its own is not listed: it can be in a Space that is not shown now)", line, "dialog list --window-id 202"]),
            (windows(withDialog: [], listed: [202, 303]), ["did not answer, and not every Safari window could be read, and its own is not listed: it can be in a Space that is not shown now: a dialog", line, "safari-browser dialog list"]),
        ]
        for (windows, says) in cases {
            for (state, single) in [(BlockingDialogState.clear, false), (.clear, true), (.unprobed, false)] {
                let looks = Counter()
                let printed = await failedCall(probe: { _ in state }, singleProbe: single, calls: 3, windows: windows, looks: looks)
                for words in says { XCTAssertTrue(printed.contains(words), "\(state): \(printed)") }
                XCTAssertEqual(printed.components(separatedBy: line).count - 1, says.isEmpty ? 0 : 1, printed)
                XCTAssertFalse(printed.contains("SECRET"), printed)
                XCTAssertEqual(looks.count, 1, "one look for the whole command")
            }
        }
    }

    /// The daemon keeps the time of its own, and its error says that the script may have run: it stays, with the line.
    // spectra-scenario: blocking-dialog-probe / A dialog in another window / a timeout of the daemon
    func testATimeoutOfTheDaemonNamesTheWindowAsWell() async {
        var printed = await failedCall(probe: { _ in .clear }, daemon: true, windows: windows(withDialog: [202]))
        XCTAssertTrue(printed.contains("a dialog is open in window id 202"), printed)
        let checks = Counter() // the dialog opens after the check at the start
        printed = await failedCall(probe: { _ in checks.next(); return checks.count == 1 ? .clear : .present(.init(message: "Sure?", buttons: ["OK"])) }, daemon: true, windows: windows(withDialog: [202]))
        XCTAssertFalse(printed.contains("window id 202"), "the one in its own window explains it: \(printed)")
        XCTAssertTrue(printed.contains("BLOCKING DIALOG in window id 71") && printed.contains("Sure?"), "said as the check at the start says it: \(printed)")
    }

    /// The steps have no time limit of their own in the daemon, so only the wait for the whole script ends.
    // spectra-scenario: blocking-dialog-probe / A dialog in another window / a whole script in the daemon
    func testATimeoutOfAWholeScriptInTheDaemonNamesTheWindow() async throws {
        let timedOut = DaemonClient.Error.requestOutcomeUnknown(DaemonClient.Error.timedOut)
        let cases: [(DaemonClient.Error, WindowDialogObservation, String?)] = [
            (timedOut, windows(withDialog: [202]), "the script did not answer, and a dialog is open in window id 202:"),
            (timedOut, windows(withDialog: []), nil),
            (timedOut, .unavailable(reason: "denied"), "the script did not answer, and the dialog probe is unavailable (Accessibility not granted): a page dialog (alert, confirm, prompt) may be blocking a tab"),
            (.requestOutcomeUnknown("connection lost"), windows(withDialog: [202]), nil),
        ]
        for (error, windows, says) in cases {
            var notes = ""
            do {
                _ = try await WindowDialogObservation.$provider.withValue({ windows }) {
                    try await DaemonRequestContext.$current.withValue(DaemonRequestContext(probe: { _ in .clear }, environment: [:])) {
                        try await ExecCommand.parse([]).runViaDaemon(steps: [.init(cmd: "js", args: ["1"])], note: { notes += $0 }, send: { _, _ in throw error })
                    }
                }
                XCTFail("expected \(error)")
            } catch let thrown as DaemonClient.Error {
                XCTAssertEqual(thrown.description, error.description)
            }
            if let says { XCTAssertTrue(notes.contains(says), notes) } else { XCTAssertEqual(notes, "") }
            XCTAssertFalse(notes.contains("SECRET"), notes)
        }
    }

    /// `get text` runs no JavaScript, and `open` runs its own script.
    // spectra-scenario: blocking-dialog-probe / A dialog in another window / the text of a page, and a navigation
    func testReadingTheTextAndOpeningAPageNameTheWindowAsWell() async {
        let calls: [(String, @Sendable (SafariBridge.TargetDocument) async throws -> String)] = [
            ("get text", { try await SafariBridge.getCurrentText(target: $0) }),
            ("open", { try await SafariBridge.openURL("https://n.example/", target: $0); return "" }),
            // A window without an id to name it by has a script of its own.
            ("open, by position", { _ in try await SafariBridge.openURL("https://n.example/", target: .frontWindow); return "" }),
        ]
        for (name, call) in calls {
            for daemon in [false, true] {
                let printed = await failedCall(probe: { _ in .clear }, daemon: daemon, windows: windows(withDialog: [202]), call: call)
                XCTAssertTrue(printed.contains("a dialog is open in window id 202"), "\(name): \(printed)")
            }
        }
        // The navigation may have been sent, so the error stays the timeout also when the dialog is in the window itself.
        let byAddress: @Sendable (SafariBridge.TargetDocument) async throws -> String = { _ in
            try await SafariBridge.openURL("https://n.example/", target: .urlMatch(.contains("a.example"))); return ""
        }
        for call in [calls[1].1, byAddress] {
            let checks = Counter()
            let printed = await failedCall(probe: { _ in checks.next(); return checks.count == 1 ? .clear : .present(.init(message: "Sure?", buttons: ["OK"])) },
                                           windows: windows(withDialog: [71]), listed: [.titledTabs(id: 71, profile: "Work", urls: ["https://a.example/"])], call: call)
            XCTAssertTrue(printed.contains("BLOCKING DIALOG in window id 71"), printed)
        }
    }

    /// Windows of a dialog each, and one whose reads use all the time they are given.
    private struct Desktop: DialogProbeProvider {
        var windows: [Int], withDialog: Set<Int>, stuck: Int?
        /// Windows that report the id of another one.
        var sameIDAs: [Int: Int] = [:]
        /// The window whose list of children takes this many seconds, and is not read in less.
        var slow: (window: Int, seconds: Double)?
        /// A dialog that two windows list.
        var shared: (windows: Set<Int>, dialog: Int)?
        /// The window whose dialog is seen beside a part that cannot be read, and that does not answer the second time.
        var fades: (window: Int, looks: Counter)?
        /// A node that is no dialog, and that is read.
        static let group = -7777
        // A node is a window, or its sheet: the negative number.
        func windows(timeout: Float) throws -> [Int] { windows }
        func windowID(_ node: Int, timeout: Float) throws -> Int { sameIDAs[node] ?? node }
        func role(_ node: Int, timeout: Float) throws -> String {
            if node == -9999 { throw DialogProbeReadError.unavailable }
            if node == Self.group { return "AXGroup" }
            if node == stuck { Thread.sleep(forTimeInterval: Double(timeout)); throw DialogProbeReadError.unavailable }
            return node < 0 ? "AXSheet" : "AXWindow"
        }
        func subrole(_ node: Int, timeout: Float) throws -> String? { nil }
        func children(_ node: Int, timeout: Float) throws -> [Int] {
            if let slow, slow.window == node {
                Thread.sleep(forTimeInterval: min(slow.seconds, Double(timeout)))
                if Double(timeout) < slow.seconds { throw DialogProbeReadError.unavailable }
            }
            if let fades, fades.window == node {
                fades.looks.next()
                if fades.looks.count > 1 { throw DialogProbeReadError.unavailable }
                return [-node, -9999]
            }
            if let shared, shared.windows.contains(node) { return [shared.dialog] }
            return withDialog.contains(node) ? [-node] : []
        }
        func valueIsSettable(_ node: Int, timeout: Float) throws -> Bool? { false }
        func text(_ node: Int, timeout: Float) throws -> String? { nil }
        func buttonTitle(_ node: Int, timeout: Float) throws -> String? { nil }
        func cancelButton(_ node: Int, timeout: Float) throws -> Int? { nil }
    }

    /// The gate as the program makes it, with only the windows and the session of a test. A window that does not answer
    /// hides no dialog, before or behind it, and a check that still holds the worker is waited for.
    // spectra-scenario: blocking-dialog-probe / A dialog in another window / a window that does not answer
    func testTheLookItselfFindsTheDialogBesideAWindowThatDoesNotAnswer() {
        func line(_ windows: [Int], stuck: Int?, busyFor: TimeInterval = 0) -> String? {
            let worker = BoundedAXWorker()
            if busyFor > 0 { _ = worker.run(budget: 0.01, fallback: 0) { _ in Thread.sleep(forTimeInterval: busyFor); return 0 } }
            let desktop = Desktop(windows: windows, withDialog: [202], stuck: stuck)
            // The look asks the request for the switch of the probe, and the shell of the tests can have it set.
            return DaemonRequestContext.$current.withValue(DaemonRequestContext(probe: { _ in .clear }, environment: [:])) {
                GUISession.$live.withValue(GUISession { ["CGSSessionScreenIsLocked": false] }) {
                    GlobalDialogProbe.$shared.withValue(GlobalDialogProbe(worker: worker) { desktop }) {
                        BlockingDialogGate(environment: [:]).otherWindowLine(than: .id(71), after: .clear)
                    }
                }
            }
        }
        XCTAssertTrue(line([71, 202], stuck: nil)?.contains("a dialog is open in window id 202") == true)
        for order in [[71, 202, 303], [303, 71, 202]] {
            let said = line(order, stuck: 303)
            XCTAssertTrue(said?.contains("a dialog may be open in window id 202") == true, "\(order): \(said ?? "nothing")")
        }
        XCTAssertTrue(line([71, 202], stuck: nil, busyFor: 0.1)?.contains("a dialog is open in window id 202") == true)
        XCTAssertNil(line([71], stuck: nil))
        // The window of the target is one of Safari's: a list without it is not the list of all windows (#553).
        XCTAssertTrue(line([202], stuck: nil)?.contains("a dialog may be open in window id 202 (not every Safari window could be read, and its own is not listed: it can be in a Space that is not shown now)") == true)
        XCTAssertTrue(line([303], stuck: nil)?.contains("not every Safari window could be read") == true)
    }

    /// Without an id of the target nothing is known to be missing, and a look that was not made says nothing.
    func testAWindowIsMissingOnlyWhenItsIdIsKnownAndTheOthersWereRead() {
        for (key, seen, says) in [(BlockingDialogGate.WindowKey.id(5), windows(withDialog: []), true), (.id(71), windows(withDialog: []), false),
                                  (.front, windows(withDialog: []), false), (.id(5), .unavailable(reason: "locked"), false)] {
            XCTAssertEqual(BlockingDialogWarning.otherWindowLine(windowKey: key, observation: seen) != nil, says, "\(key)")
        }
    }

    /// With twenty windows the first one's share is 36 ms. One that needs more is looked at again with what is left.
    // spectra-scenario: blocking-dialog-probe / A dialog in another window / many windows, and a slow one
    // spectra-scenario: blocking-dialog-probe / A dialog in another window / a slow window and one that does not answer
    func testTheTimeThatIsLeftGoesToTheWindowsThatWereNotRead() {
        for place in [0, 19] {
            var ids = Array(1...19); ids.insert(202, at: place)
            for (seconds, complete) in [(0.2, true), (60, false)] {
                let desktop = Desktop(windows: ids, withDialog: [202, 7], stuck: nil, slow: (202, seconds))
                let seen = GlobalDialogProbe(worker: BoundedAXWorker()) { desktop }.lookForDialogs()
                XCTAssertEqual(seen.windowIDsWithDialog.sorted(), complete ? [7, 202] : [7], "\(place) \(seconds)")
                XCTAssertEqual(!seen.isIncomplete, complete, "\(place) \(seconds)")
                let said = BlockingDialogWarning.otherWindowLine(windowKey: .id(71), observation: seen)
                XCTAssertEqual(said?.contains("a dialog may be open in window id 7 (not every Safari window could be read)"), !complete, said ?? "nothing")
            }
            // One that does not answer takes no more than its share, the last one either, and leaves time for the slow one.
            for order in [[303, 202], [202, 303]] {
                var many = Array(1...18); many.insert(order[0], at: place == 0 ? 0 : 18); many.append(order[1])
                let desktop = Desktop(windows: many, withDialog: [202], stuck: 303, slow: (202, 0.2))
                XCTAssertEqual(GlobalDialogProbe(worker: BoundedAXWorker()) { desktop }.lookForDialogs().windowIDsWithDialog, [202], "\(order) \(place)")
            }
        }
    }

    /// A node that two windows list is one dialog, and which window has it is not known. Any other node says nothing.
    // spectra-scenario: blocking-dialog-probe / A dialog in another window / a dialog that two windows list
    func testADialogThatTwoWindowsListCountsOnce() {
        let desktop = Desktop(windows: [71, 202], withDialog: [], stuck: nil, shared: ([71, 202], -5))
        let seen = GlobalDialogProbe(worker: BoundedAXWorker()) { desktop }.lookForDialogs()
        XCTAssertEqual(seen.windowIDsWithDialog, [71])
        XCTAssertTrue(seen.isIncomplete)
        let plain = Desktop(windows: [71, 202], withDialog: [], stuck: nil, shared: ([71, 202], Desktop.group))
        let read = GlobalDialogProbe(worker: BoundedAXWorker()) { plain }.lookForDialogs()
        XCTAssertEqual(read.windowIDsWithDialog, [])
        XCTAssertFalse(read.isIncomplete)
    }

    /// Which of the two windows was read is not known then, and one of them may not have been.
    // spectra-scenario: blocking-dialog-probe / A dialog in another window / two windows with one id
    func testTwoWindowsWithOneIdAreNotAllWindows() {
        for (same, incomplete) in [([72: 71], true), ([:], false)] {
            let desktop = Desktop(windows: [71, 72], withDialog: [], stuck: nil, sameIDAs: same)
            XCTAssertEqual(GlobalDialogProbe(worker: BoundedAXWorker()) { desktop }.lookForDialogs().isIncomplete, incomplete)
        }
    }

    /// A window that reports itself as a dialog, with a toolbar or a tab bar that is read in only one of the two looks, a sheet that is
    /// read only in the first, and a part that cannot be read at all, so that there is a second look. That part can come
    /// first and use all the time that it is given.
    private struct CallsItselfADialog: DialogProbeProvider {
        let bar: (role: String, subrole: String?), readIn: Int, sheet: Bool, slow: Bool, looks = Counter()
        func windows(timeout: Float) throws -> [Int] { [202] }
        func windowID(_ node: Int, timeout: Float) throws -> Int { looks.next(); return node }
        func role(_ node: Int, timeout: Float) throws -> String {
            switch node {
            case 202: return "AXWindow"
            case 1 where looks.count == readIn: return bar.role
            case 2 where looks.count == 1: return "AXSheet"
            case 3 where slow: Thread.sleep(forTimeInterval: Double(timeout)); throw DialogProbeReadError.unavailable
            default: throw DialogProbeReadError.unavailable
            }
        }
        func subrole(_ node: Int, timeout: Float) throws -> String? { node == 202 ? "AXDialog" : node == 1 ? bar.subrole : nil }
        func children(_ node: Int, timeout: Float) throws -> [Int] { node == 202 ? (slow ? [3] : []) + (sheet ? [2, 1, 3] : [1, 3]) : [] }
        func valueIsSettable(_ node: Int, timeout: Float) throws -> Bool? { false }
        func text(_ node: Int, timeout: Float) throws -> String? { nil }
        func buttonTitle(_ node: Int, timeout: Float) throws -> String? { nil }
        func cancelButton(_ node: Int, timeout: Float) throws -> Int? { nil }
    }

    /// Its toolbar or its tab bar shows that it is a browser window, in whichever look it was read; only a sheet inside it is
    /// a dialog.
    // spectra-scenario: blocking-dialog-probe / A dialog in another window / a page window that calls itself a dialog
    func testAPageWindowThatCallsItselfADialogIsNotNamed() {
        for bar in [("AXToolbar", nil), ("AXOpaqueProviderGroup", "AXOpaqueProviderList")] as [(String, String?)] {
            for (readIn, sheet, slow, named) in [(1, false, false, []), (2, false, false, []), (1, true, false, [202]), (2, true, false, [202]),
                                                 (0, false, false, [202]), (1, false, true, []), (1, true, true, [202])] {
                let window = CallsItselfADialog(bar: bar, readIn: readIn, sheet: sheet, slow: slow)
                let seen = GlobalDialogProbe(worker: BoundedAXWorker()) { window }.lookForDialogs()
                XCTAssertEqual(seen.windowIDsWithDialog, named, "\(bar.0) in look \(readIn), sheet \(sheet), slow \(slow)")
                XCTAssertTrue(seen.isIncomplete)
                XCTAssertEqual(window.looks.count, 2, "looked at twice")
            }
        }
    }

    /// Such a page window hides no dialog: one that calls itself a dialog and has no toolbar is still named (#570).
    // spectra-scenario: blocking-dialog-probe / A dialog in another window / a page window that calls itself a dialog
    func testADialogBesideAPageWindowThatCallsItselfOneIsNamed() {
        /// Window 202 has a toolbar, window 303 has not.
        struct Both: DialogProbeProvider {
            func windows(timeout: Float) throws -> [Int] { [202, 303] }
            func windowID(_ node: Int, timeout: Float) throws -> Int { node }
            func role(_ node: Int, timeout: Float) throws -> String { node == 1 ? "AXToolbar" : node == 2 ? "AXButton" : "AXWindow" }
            func subrole(_ node: Int, timeout: Float) throws -> String? { node > 200 ? "AXDialog" : nil }
            func children(_ node: Int, timeout: Float) throws -> [Int] { node == 202 ? [1] : node == 303 ? [2] : [] }
            func valueIsSettable(_ node: Int, timeout: Float) throws -> Bool? { false }
            func text(_ node: Int, timeout: Float) throws -> String? { nil }
            func buttonTitle(_ node: Int, timeout: Float) throws -> String? { nil }
            func cancelButton(_ node: Int, timeout: Float) throws -> Int? { nil }
        }
        var seen = GlobalDialogProbe(worker: BoundedAXWorker()) { Both() }.lookForDialogs()
        for _ in 0..<20 where seen.isIncomplete { seen = GlobalDialogProbe(worker: BoundedAXWorker()) { Both() }.lookForDialogs() }   // a busy machine
        XCTAssertEqual(seen.windowIDsWithDialog, [303])
    }

    /// The look ends by itself, while the check that was made before it still holds the reader.
    // spectra-scenario: blocking-dialog-probe / A dialog in another window / a reader that stays busy
    func testTheLookEndsWhileTheReaderStaysBusy() {
        /// How many seconds it took.
        func look() -> Double {
            let worker = BoundedAXWorker(), done = DispatchSemaphore(value: 0), begun = DispatchSemaphore(value: 0)
            defer { done.signal() }
            // Work that is not begun within its time is not begun at all, and leaves the reader free.
            repeat { _ = worker.run(budget: 0.05, fallback: 0) { _ in begun.signal(); done.wait(); return 0 } } while begun.wait(timeout: .now()) != .success
            let desktop = Desktop(windows: [71], withDialog: [], stuck: nil), start = DispatchTime.now(), end = OSAllocatedUnfairLock(initialState: start)
            let ended = expectation(description: "the look ended")
            DispatchQueue.global().async {
                let seen = GlobalDialogProbe(worker: worker) { desktop }.lookForDialogs()
                end.withLock { $0 = DispatchTime.now() }
                XCTAssertTrue(seen.isIncomplete)
                XCTAssertFalse(worker.isQuiescent, "the check before it still runs")
                ended.fulfill()
            }
            wait(for: [ended], timeout: 20)
            return Double(end.withLock { $0.uptimeNanoseconds } - start.uptimeNanoseconds) / 1_000_000_000
        }
        // On a busy machine one of them can take longer than the 0.8 seconds for a reason of its own.
        var took: [Double] = []
        repeat { took.append(look()) } while took.last! > 2 && took.count < 4
        XCTAssertGreaterThanOrEqual(took.min()!, 0.7, "it is waited for: \(took)")
        XCTAssertLessThanOrEqual(took.min()!, 2, "\(took)")
    }

    /// `get source` runs nothing in the page, so no other window is looked at, also not after its check of the address for a
    /// regular expression (#553). The window of the tab is, as after any other step that times out.
    // spectra-scenario: blocking-dialog-probe / A dialog in another window / when nothing is looked at
    func testGetSourceLooksAtNoWindow() async throws {
        let matcher = SafariBridge.UrlMatcher.regex(try NSRegularExpression(pattern: "a\\.example"))
        let listed: [FakeEnumeration.Window] = [.titledTabs(id: 71, profile: "Work", urls: ["https://a.example/"])]
        for (reads, expected) in [("source", 0), ("text", 1)] {
            let looks = Counter()
            let printed = await failedCall(probe: { _ in .clear }, windows: windows(withDialog: [202]), looks: looks, listed: listed, call: { _ in
                reads == "source" ? try await SafariBridge.getCurrentSource(target: .urlMatch(matcher)) : try await SafariBridge.getCurrentText(target: .urlMatch(matcher))
            })
            XCTAssertEqual(looks.count, expected, "\(reads): \(printed)")
            XCTAssertEqual(printed.contains("window id 202"), expected > 0, "\(reads): \(printed)")
        }
        let source: @Sendable (SafariBridge.TargetDocument) async throws -> String = { _ in try await SafariBridge.getCurrentSource(target: .urlMatch(matcher)) }
        let printed = await failedCall(probe: { _ in .accessibilityDenied }, windows: windows(withDialog: [202]), listed: listed, call: source)
        XCTAssertTrue(printed.contains("may be blocking this tab"), printed)
        let checks = Counter(), context = DaemonRequestContext(probe: { _ in
            checks.next(); return checks.count == 1 ? .clear : .present(.init(message: "Sure?", buttons: ["OK"]))
        }, environment: [:])
        do {
            _ = try await DaemonRequestContext.$current.withValue(context) {
                try await DaemonRequestContext.$appleScriptRunner.withValue({ script in
                    guard script == SafariBridge.listAllWindowsScript else { throw SafariBrowserError.processTimedOut(command: "fixture", seconds: 30) }
                    return FakeEnumeration.sourceForm(listed)
                }) { try await source(.frontWindow) }
            }
            XCTFail("it timed out")
        } catch { XCTAssertTrue("\(error)".contains("Sure?"), "\(error)") }
    }

    /// What the first look saw stays, when the second one sees less.
    // spectra-scenario: blocking-dialog-probe / A dialog in another window / a window that stops answering
    func testADialogThatWasSeenStaysWhenItsWindowStopsAnswering() {
        let looks = Counter()
        let desktop = Desktop(windows: [71, 202], withDialog: [], stuck: nil, fades: (202, looks))
        let seen = GlobalDialogProbe(worker: BoundedAXWorker()) { desktop }.lookForDialogs()
        XCTAssertEqual(looks.count, 2, "looked at twice")
        XCTAssertEqual(seen.windowIDsWithDialog, [202])
        let said = BlockingDialogWarning.otherWindowLine(windowKey: .id(71), observation: seen)
        XCTAssertTrue(said?.contains("a dialog may be open in window id 202 (not every Safari window could be read)") == true, said ?? "nothing")
    }

    // spectra-scenario: blocking-dialog-probe / A dialog in another window / when nothing is looked at
    func testTheOtherWindowsAreLookedAtOnlyWhenNothingElseExplainsATimeout() async {
        for (state, environment, timeout) in [(BlockingDialogState.clear, [:], false), (.accessibilityDenied, [:], true),
                                              (.clear, [BlockingDialogGate.optOutVariable: "1"], true)] {
            let looks = Counter()
            let printed = await failedCall(probe: { _ in state }, environment: environment, timeout: timeout, windows: windows(withDialog: [202]), looks: looks)
            XCTAssertEqual(looks.count, 0, printed)
            XCTAssertFalse(printed.contains("window id 202"), printed)
        }
        let printed = await failedCall(probe: { _ in .accessibilityDenied })
        XCTAssertTrue(printed.contains("one in another Safari window can do the same"), printed)
    }

    func testTheHintIsOneLine() {
        let line = BlockingDialogWarning.possibleDialogLine(windowKey: .front)
        XCTAssertFalse(line.contains("\n"), line)
        XCTAssertTrue(line.hasPrefix("⚠ front window did not answer"), line)
    }
}
