import Foundation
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
        calls: Int = 1,
        windows: WindowDialogObservation? = nil,
        looks: Counter = Counter(),
        file: StaticString = #filePath, line: UInt = #line
    ) async -> String {
        let context = DaemonRequestContext(probe: probe, environment: environment)
        let target = self.target
        let runner: DaemonRequestContext.AppleScriptRunner = { _ in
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
                    return try await SafariBridge.doJavaScript("1+1", target: target)
                }
              }
            }
            XCTFail("expected the original error", file: file, line: line)
        } catch SafariBrowserError.processTimedOut(let command, let seconds) {
            XCTAssertTrue(timeout, "a timeout from a call that did not time out", file: file, line: line)
            XCTAssertEqual(command, "fixture", file: file, line: line)
            XCTAssertEqual(seconds, 30, file: file, line: line)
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

    private func windows(withDialog ids: [Int], complete: Bool = true) -> WindowDialogObservation {
        var snapshot = DialogTreeSnapshot<Int>()
        snapshot.observedWindowIDs = [71, 202, 303]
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
        let line = "a dialog in one Safari window can keep the pages of all the others from answering"
        let cases: [(windows: WindowDialogObservation, says: [String])] = [
            (windows(withDialog: [202]), ["window id 71 did not answer", "open in window id 202", line, "dialog list --window-id 202"]),
            (windows(withDialog: [303, 202, 202], complete: false), ["open in window id 202 and window id 303", line, "dialog list --window-id 202"]),
            (windows(withDialog: [], complete: false), ["not every Safari window could be read", line, "safari-browser dialog list"]),
            (windows(withDialog: []), []), (.unavailable(reason: "locked"), []),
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
