import Foundation
import XCTest
@testable import SafariBrowser

/// Execute the generated decision/confirmation fragment with only its external
/// observations, clock and AX actions replaced. No Safari or clipboard access.
final class NativeUploadReadinessTests: XCTestCase {
    struct Result {
        let status: String
        let confirmations: Int
        let selections: Int
        let receipts: Int
        let sleeps: Int
        let waitedMilliseconds: Int
        let receipt: String
    }

    private func runFixture(states: [String], deliveredAt: Int = 0,
                            panel: Bool = true, timeout: Double = 0.15,
                            faultAfterWait: String = "", ownerFailureAtRead: Int = 0,
                            ownerFailure: String = "owner changed", receiptOutcome: String = "OK", slowPanels: ClosedRange<Int> = 0...0, slowSelections: ClosedRange<Int> = 0...0, unreadPresses: Int = 0, unreadPressTime: Double = 0, pressRefused: Bool = false) async throws -> Result {
        let source = NativeUploadScript.make(selector: "#owned", path: "/tmp/owned.txt",
            fileSize: 5, modificationTimeMilliseconds: 123000, clipboardChangeCount: 42,
            timeout: 8, nonce: "owned-readiness", windowID: 1)
        let begin = try XCTUnwrap(source.range(of: "-- Paste can accept directly"))
        let end = try XCTUnwrap(source.range(of: "-- Nothing is pressed from here on", range: begin.upperBound..<source.endIndex))
        let refuse = try XCTUnwrap(source.range(of: "on refuseUploadResult(uploadResult)")), refuseEnd = try XCTUnwrap(source.range(of: "end refuseUploadResult"))
        var fragment = String(source[begin.lowerBound..<end.lowerBound])
        fragment = fragment
            .replacingOccurrences(of: "my lookAt(\"button\")", with: "\"Open\"")
            .replacingOccurrences(of: "(current application's SBNativeUploadBridge's pressButton:confirmationTitle readAt:lastRoundStart) as text",
                                  with: "my recordConfirmation(confirmationTitle, lastRoundStart)")
            .replacingOccurrences(of: "((current application's NSProcessInfo's processInfo()'s systemUptime()) as real)",
                                  with: "mockTime")
        let delay = try NSRegularExpression(pattern: #"(?m)^(\s*)delay (.+)$"#)
        fragment = delay.stringByReplacingMatches(in: fragment,
            range: NSRange(fragment.startIndex..., in: fragment), withTemplate: "$1my fixtureDelay($2)")
        guard !fragment.contains("tell application"), !fragment.contains("sheet 1"),
              !fragment.contains("current application's"), !fragment.contains("perform action"),
              !fragment.contains("keystroke") else {
            throw NSError(domain: "ReadinessFixture", code: 2,
                          userInfo: [NSLocalizedDescriptionKey: "Unadapted external action or observation"])
        }
        let literals = states.map { "\"\($0)\"" }.joined(separator: ", ")
        let isolated = """
        property mockTime : 0.0
        property uploadEndTime : \(timeout)
        property uploadUnclearLimit : 0.25
        property uploadFreshLimit : 2
        property uploadLookLimit : 0.75
        property panelLooks : 0
        property presses : 0
        property fixturePanel : \(panel ? "true" : "false")
        property nativeStates : {\(literals)}
        property selections : 0
        property receipts : 0
        property sleeps : 0
        property confirmations : 0
        property outcome : "ok"
        property ownerIsValid : true
        property selectionResult : "PENDING"
        on checkUploadDeadline()
            if mockTime >= uploadEndTime then error "deadline"
        end checkUploadDeadline
        on checkUploadClipboard()
            if mockTime > 0 and "\(faultAfterWait)" is not "" then error "\(faultAfterWait)"
        end checkUploadClipboard
        on verifyUploadCompletionTarget()
            if not ownerIsValid and ("\(ownerFailure)" is "tab changed" or "\(ownerFailure)" is "front window changed") then error "\(ownerFailure)"
            my checkUploadDeadline()
            my checkUploadClipboard()
        end verifyUploadCompletionTarget
        on verifyUploadPanel()
            if not ownerIsValid then error "\(ownerFailure)"
            set panelLooks to panelLooks + 1
            if panelLooks >= \(slowPanels.lowerBound) and panelLooks <= \(slowPanels.upperBound) then set mockTime to mockTime + 2.5
            my checkUploadDeadline()
            my checkUploadClipboard()
        end verifyUploadPanel
        \(source[refuse.lowerBound..<refuseEnd.upperBound])
        on readUploadCompletion()
            set receipts to receipts + 1
            if \(deliveredAt) > 0 and receipts >= \(deliveredAt) then return "\(receiptOutcome)"
            return "PENDING"
        end readUploadCompletion
        on readUploadSelection()
            set selections to selections + 1
            if selections >= \(slowSelections.lowerBound) and selections <= \(slowSelections.upperBound) then set mockTime to mockTime + 0.8
            if selections is \(ownerFailureAtRead) then set ownerIsValid to false
            if selections > (count nativeStates) then return last item of nativeStates
            return item selections of nativeStates
        end readUploadSelection
        on recordConfirmation(t, readAt)
            my checkUploadDeadline()
            my checkUploadClipboard()
            if \(pressRefused) then return "REFUSED"
            if mockTime - readAt > uploadFreshLimit then return "OLD"
            set presses to presses + 1
            if presses <= \(unreadPresses) then
                set mockTime to mockTime + \(unreadPressTime)
                return "UNREAD"
            end if
            set confirmations to confirmations + 1
            return "PRESSED"
        end recordConfirmation
        on uploadSheetCount()
            if fixturePanel then return 1
            return 0
        end uploadSheetCount
        on fixtureDelay(delaySeconds)
            set sleeps to sleeps + 1
            delay delaySeconds
            set mockTime to mockTime + delaySeconds
        end fixtureDelay
        try
            \(fragment)
        on error messageText
            set outcome to messageText
        end try
        return outcome & "|" & confirmations & "|" & selections & "|" & receipts & "|" & sleeps & "|" & ((mockTime * 1000) as integer) & "|" & selectionResult
        """
        let started = ProcessInfo.processInfo.systemUptime
        let raw = try await SafariBridge.runShell("/usr/bin/osascript", ["-e", isolated], timeout: 3)
        let elapsed = ProcessInfo.processInfo.systemUptime - started
        let fields = raw.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
        guard fields.count == 7,
              let confirmations = Int(fields[1]), let selections = Int(fields[2]),
              let receipts = Int(fields[3]), let sleeps = Int(fields[4]), let waited = Int(fields[5]) else {
            throw NSError(domain: "ReadinessFixture", code: 1, userInfo: [NSLocalizedDescriptionKey: raw])
        }
        print("readiness-fixture states=\(states.joined(separator: ",")) deliveredAt=\(deliveredAt) panel=\(panel) fault=\(faultAfterWait) ownerRead=\(ownerFailureAtRead) ownerFailure=\(ownerFailure) receiptOutcome=\(receiptOutcome) result=\(raw) wallSeconds=\(elapsed)")
        return Result(status: fields[0], confirmations: confirmations, selections: selections,
                      receipts: receipts, sleeps: sleeps, waitedMilliseconds: waited, receipt: fields[6])
    }

    // spectra-scenario: file-upload / Immediate selected path or completed delivery
    func testImmediateReadinessAvoidsSettleWaitWithoutExtraSelectionRead() async throws {
        for _ in 0..<5 {
            let selected = try await runFixture(states: ["MATCH"])
            XCTAssertEqual(selected.status, "ok")
            XCTAssertEqual(selected.confirmations, 1)
            XCTAssertEqual(selected.selections, 2)
            XCTAssertEqual(selected.sleeps, 0)
            let delivered = try await runFixture(states: ["UNAVAILABLE"], deliveredAt: 1)
            XCTAssertEqual(delivered.status, "ok")
            XCTAssertEqual(delivered.confirmations, 0)
            XCTAssertEqual(delivered.selections, 0)
            XCTAssertEqual(delivered.sleeps, 0)
        }
    }

    // spectra-scenario: file-upload / Safari stops for a moment in the last check / another file in that time
    /// Safari can stop for a moment in the last check, and the person can choose another file in that time. So what was read
    /// is read again when it is older than two seconds. The looks at the panel: two while it waits for the file, then two in each round.
    // spectra-scenario: file-upload / Safari stops for a moment in the last check
    func testWhatWasReadBeforeThePressIsNotOld() async throws {
        let again = try await runFixture(states: ["MATCH"], timeout: 60, slowPanels: 4...4)
        XCTAssertEqual(again.status, "ok"); XCTAssertEqual(again.confirmations, 1); XCTAssertEqual(again.selections, 3)
        let other = try await runFixture(states: ["MATCH", "MATCH", "UNAVAILABLE"], timeout: 60, slowPanels: 4...4)
        XCTAssertTrue(other.status.contains("selection changed or could not be read before confirmation"), other.status); XCTAssertEqual(other.confirmations, 0)
        let before = try await runFixture(states: ["MATCH"], timeout: 60, slowPanels: 3...3)
        XCTAssertEqual(before.status, "ok"); XCTAssertEqual(before.selections, 2, "the first look at the panel is made again after the selection")
        let slow = try await runFixture(states: ["MATCH"], timeout: 60, slowPanels: 3...99)
        XCTAssertTrue(slow.status.contains("answered too slowly"), slow.status); XCTAssertEqual(slow.confirmations, 0); XCTAssertEqual(slow.selections, 6)
    }

    /// A look that Safari did not answer in its time says nothing: everything is read again. One that it answered counts.
    // spectra-scenario: file-upload / Safari stops for a moment in the last check
    func testALastLookThatWasNotAnsweredIsMadeAgain() async throws {
        let selection = try await runFixture(states: ["MATCH", "UNAVAILABLE", "MATCH"], timeout: 60, slowSelections: 2...2)
        XCTAssertEqual(selection.status, "ok"); XCTAssertEqual(selection.confirmations, 1); XCTAssertEqual(selection.selections, 3)
        let answered = try await runFixture(states: ["MATCH", "PENDING", "MATCH"], timeout: 60, slowSelections: 2...2)
        XCTAssertTrue(answered.status.contains("selection changed or could not be read before confirmation"), answered.status); XCTAssertEqual(answered.confirmations, 0)
        let button = try await runFixture(states: ["MATCH"], timeout: 60, unreadPresses: 2)
        XCTAssertEqual(button.status, "ok"); XCTAssertEqual(button.confirmations, 1); XCTAssertEqual(button.selections, 4)
        for never in [try await runFixture(states: ["MATCH"], timeout: 60, unreadPresses: 99), try await runFixture(states: ["MATCH", "UNAVAILABLE"], timeout: 60, slowSelections: 2...99)] {
            XCTAssertTrue(never.status.contains("answered too slowly"), never.status); XCTAssertEqual(never.confirmations, 0); XCTAssertEqual(never.selections, 6)
        }
        // The time of the upload is over in the last round: that is the reason, and not that Safari was slow.
        let late = try await runFixture(states: ["MATCH"], timeout: 5, unreadPresses: 99, unreadPressTime: 1)
        XCTAssertTrue(late.status.contains("deadline"), late.status); XCTAssertEqual(late.confirmations, 0); XCTAssertEqual(late.selections, 6)
    }

    /// The reader looks for the button, the time and the clipboard again right before the press, and can say no (#169).
    // spectra-scenario: file-upload / The button of the file dialog / the press
    func testAPressThatIsRefusedStopsTheUpload() async throws {
        let result = try await runFixture(states: ["MATCH"], pressRefused: true)
        XCTAssertTrue(result.status.contains("confirmation guard refused"), result.status); XCTAssertEqual(result.confirmations, 0)
    }

    // spectra-scenario: file-upload / Empty readable selection becomes ready
    func testPendingSelectionBecomesReadyWithoutRepeatingFileActions() async throws {
        let result = try await runFixture(states: ["PENDING", "MATCH", "MATCH"])
        XCTAssertEqual(result.status, "ok")
        XCTAssertEqual(result.confirmations, 1)
        XCTAssertEqual(result.selections, 3)
        XCTAssertEqual(result.sleeps, 1)
        XCTAssertEqual(result.waitedMilliseconds, 100)
    }

    // spectra-scenario: file-upload / Selection changes before confirmation
    func testAChangedFinalSelectionRefusesWithoutWaiting() async throws {
        for states in [["MATCH", "UNAVAILABLE"], ["MATCH", "PENDING"]] {
            let result = try await runFixture(states: states)
            XCTAssertNotEqual(result.status, "ok")
            XCTAssertEqual(result.confirmations, 0)
            XCTAssertEqual(result.sleeps, 0)
        }
    }

    /// The dialog builds its list anew after Paste. What is unclear only for that moment is read again; nothing is pressed meanwhile.
    // spectra-scenario: file-upload / Unknown evidence is not pending
    // spectra-scenario: file-upload / The selection is unclear for a moment / what follows from the answers
    // spectra-scenario: file-upload / The selection is unclear for a moment
    func testAnUnclearSelectionIsReadAgainForAShortTime() async throws {
        for (states, sleeps) in [(["UNAVAILABLE", "MATCH"], 1), (["UNAVAILABLE", "UNAVAILABLE", "PENDING", "UNAVAILABLE", "UNAVAILABLE", "MATCH"], 5)] {
            let result = try await runFixture(states: states, timeout: 2)
            XCTAssertEqual(result.status, "ok", "\(states)"); XCTAssertEqual(result.confirmations, 1); XCTAssertEqual(result.sleeps, sleeps)
        }
        let never = try await runFixture(states: ["UNAVAILABLE"], timeout: 2)
        XCTAssertTrue(never.status.contains("does not match the requested file"), never.status)
        XCTAssertEqual(never.confirmations, 0); XCTAssertEqual(never.sleeps, 3)
        let late = try await runFixture(states: ["UNAVAILABLE"])
        XCTAssertEqual(late.status, "deadline"); XCTAssertEqual(late.confirmations, 0)
    }

    // spectra-scenario: file-upload / Owner changes during the final read
    func testFinalSelectionReadCannotAuthorizeChangedOwner() async throws {
        for change in ["tab changed", "URL changed", "input changed", "front window changed"] {
            let result = try await runFixture(states: ["MATCH"], ownerFailureAtRead: 2, ownerFailure: change)
            XCTAssertEqual(result.status, change)
            XCTAssertEqual(result.confirmations, 0, "the final native read must be followed by full owner validation")
            XCTAssertEqual(result.selections, 2)
        }
    }

    // spectra-scenario: file-upload / Delivery arrives during the final read
    // spectra-scenario: file-upload / Late delivery metadata is invalid
    func testLateDeliverySkipsConfirmationAndAllowsConsumedInput() async throws {
        for changed in ["input changed", "URL changed"] {
            let result = try await runFixture(states: ["MATCH"], deliveredAt: 2,
                ownerFailureAtRead: 2, ownerFailure: changed)
            XCTAssertEqual(result.status, "ok")
            XCTAssertEqual(result.receipt, "OK")
            XCTAssertEqual(result.confirmations, 0)
            XCTAssertEqual(result.selections, 2)
        }
        let invalid = try await runFixture(states: ["MATCH"], deliveredAt: 2, receiptOutcome: "MISMATCH_SIZE")
        XCTAssertTrue(invalid.status.contains("MISMATCH_SIZE"))
        XCTAssertEqual(invalid.confirmations, 0)
    }

    // spectra-scenario: file-upload / Delivery outlives the selected-path observation
    func testLateReceiptDoesNotRequireSelectionToRemainObservable() async throws {
        for final in ["UNAVAILABLE", "PENDING"] {
            let result = try await runFixture(states: ["MATCH", final], deliveredAt: 2)
            XCTAssertEqual(result.status, "ok")
            XCTAssertEqual(result.receipt, "OK")
            XCTAssertEqual(result.confirmations, 0)
            XCTAssertEqual(result.selections, 2)
        }
        for failure in ["OWNER_CHANGED", "DEADLINE", "CLIPBOARD_CHANGED", "UNRECOGNIZED"] {
            let result = try await runFixture(states: ["MATCH", failure], deliveredAt: 2)
            XCTAssertNotEqual(result.status, "ok", "a guard failure cannot become successful delivery")
            XCTAssertEqual(result.confirmations, 0)
        }
    }

    // spectra-scenario: file-upload / Deadline or ownership expires while pending
    func testPersistentPendingUsesOriginalRemainingDeadline() async throws {
        let result = try await runFixture(states: ["PENDING"])
        XCTAssertEqual(result.status, "deadline")
        XCTAssertEqual(result.confirmations, 0)
        XCTAssertEqual(result.sleeps, 2)
        XCTAssertEqual(result.waitedMilliseconds, 150)
    }

    // spectra-scenario: file-upload / Paste already delivered the file
    func testReceiptAfterChooserDisappearsDoesNotConfirm() async throws {
        let result = try await runFixture(states: ["UNAVAILABLE"], deliveredAt: 2, panel: false)
        XCTAssertEqual(result.status, "ok")
        XCTAssertEqual(result.receipt, "OK")
        XCTAssertEqual(result.confirmations, 0)
        XCTAssertEqual(result.selections, 0)
        XCTAssertEqual(result.sleeps, 1)
    }

    func testPendingStopsOnCancellationFocusTargetOrClipboardChange() async throws {
        for fault in ["cancelled", "focus changed", "target changed", "clipboard changed"] {
            let result = try await runFixture(states: ["PENDING", "MATCH"], faultAfterWait: fault)
            XCTAssertEqual(result.status, fault)
            XCTAssertEqual(result.confirmations, 0)
            XCTAssertEqual(result.receipts, 1)
            XCTAssertEqual(result.sleeps, 1)
        }
    }
}
