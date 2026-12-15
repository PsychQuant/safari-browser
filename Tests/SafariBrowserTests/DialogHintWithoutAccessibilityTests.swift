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
        file: StaticString = #filePath, line: UInt = #line
    ) async -> String {
        let context = DaemonRequestContext(probe: probe, environment: environment)
        let target = self.target
        let runner: DaemonRequestContext.AppleScriptRunner = { _ in
            if timeout { throw SafariBrowserError.processTimedOut(command: "fixture", seconds: 30) }
            throw SafariBrowserError.appleScriptFailed("execution error: fixture (-2700)")
        }
        do {
            _ = try await DaemonRequestContext.$current.withValue(context) { () async throws -> String in
                try await DaemonRequestContext.$appleScriptRunner.withValue(runner) { () async throws -> String in
                    if singleProbe {
                        return try await BlockingDialogGate.withSingleProbe { () async throws -> String in
                            try await SafariBridge.doJavaScript("1+1", target: target)
                        }
                    }
                    return try await SafariBridge.doJavaScript("1+1", target: target)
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

    func testATimeoutWithoutAccessibilitySaysAPageDialogMayBeBlockingTheTab() async {
        let printed = await failedCall(probe: { _ in .accessibilityDenied })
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

    func testTheHintIsOneLine() {
        let line = BlockingDialogWarning.possibleDialogLine(windowKey: .front)
        XCTAssertFalse(line.contains("\n"), line)
        XCTAssertTrue(line.hasPrefix("⚠ front window did not answer"), line)
    }
}
