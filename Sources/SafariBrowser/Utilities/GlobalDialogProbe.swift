import ApplicationServices
import Foundation

extension DialogTreeSnapshot {
    var scanResult: SafariBridge.DialogScan {
        if accessibilityDenied { return .accessibilityDenied }
        if candidates.count > 1 { return .many(messages: candidates.map { $0.dialog.message }) }
        guard isComplete else { return .inspectionIncomplete }
        return candidates.first.map { .one($0.dialog) } ?? .none
    }
}

final class GlobalDialogProbe: @unchecked Sendable {
    /// Bound only by tests.
    @TaskLocal static var shared = GlobalDialogProbe(worker: .shared) { AXDialogProbeProvider() }
    private let worker: BoundedAXWorker
    private let inspect: @Sendable (DispatchTime, Set<Int>?) -> WindowDialogObservation
    private let inspectEach: @Sendable (DispatchTime, Set<Int>?) -> WindowDialogObservation

    init<P: DialogProbeProvider>(
        worker: BoundedAXWorker = BoundedAXWorker(),
        sharedScanNow: @escaping @Sendable () -> DispatchTime = { .now() },
        provider: @escaping @Sendable () -> P
    ) {
        self.worker = worker
        inspect = { deadline, windowIDs in
            WindowDialogObservation(snapshot: DialogTreeScanner<P>().scan(
                provider: provider(), deadline: deadline, targetWindowIDs: windowIDs))
        }
        inspectEach = { deadline, windowIDs in
            var scanner = DialogTreeScanner<P>(scanNow: sharedScanNow)
            scanner.sharesTimeBetweenWindows = true
            return WindowDialogObservation(snapshot: scanner.scan(
                provider: provider(), deadline: deadline, targetWindowIDs: windowIDs))
        }
    }

    func observe(budget: TimeInterval = 0.8, windowIDs: Set<Int>? = nil) -> WindowDialogObservation {
        worker.run(budget: budget, fallback: .unavailable(reason: "incomplete")) { [inspect] deadline in
            inspect(deadline, windowIDs)
        }
    }

    /// #489: in which windows a dialog was seen, also when another window does not answer. Each window has its share of
    /// the time, and the look ends before the caller stops waiting, so that what was seen is not lost with the rest. The
    /// check of one window that came before can still hold the worker; that is waited for, within the same time.
    func lookForDialogs(budget: TimeInterval = 0.8, windowIDs: Set<Int>? = nil) -> WindowDialogObservation {
        let end = DispatchTime.now() + budget
        func left() -> TimeInterval { Double(Int64(end.uptimeNanoseconds) - Int64(DispatchTime.now().uptimeNanoseconds)) / 1_000_000_000 }
        while !worker.isQuiescent, left() > 0 { Thread.sleep(forTimeInterval: 0.005) }
        return worker.run(budget: left(), fallback: .unavailable(reason: "incomplete")) { [inspectEach] deadline in
            let now = DispatchTime.now().uptimeNanoseconds
            return inspectEach(DispatchTime(uptimeNanoseconds: now + (max(deadline.uptimeNanoseconds, now) - now) / 10 * 9), windowIDs)
        }
    }

    func scan(budget: TimeInterval = 0.8, windowIDs: Set<Int>? = nil) -> SafariBridge.DialogScan {
        observe(budget: budget, windowIDs: windowIDs).scanResult
    }
}

/// The read just before a press, and the press: one place, so that nothing can come between what was read and what is
/// pressed. Only what reads a window and what presses a button can be replaced by a test.
struct DialogPressBoundary: Sendable {
    typealias Outcome = SafariBridge.DialogPressOutcome
    /// The window the dialog has to be in, the windows the read is confined to, the session, and which button.
    let perform: @Sendable (Int?, Set<Int>?, GUISession, (SafariBridge.BlockingDialog) -> SafariBridge.DialogButton?) -> Outcome

    init<P: DialogProbeProvider>(
        provider: @escaping @Sendable (GUISession) -> P,
        press: @escaping @Sendable (P.Node, Float, DispatchTime) -> Outcome
    ) {
        perform = { expectedWindowID, windowIDs, session, decide in
            let deadline = DispatchTime.now() + 0.8
            let snapshot = DialogTreeScanner<P>().scan(
                provider: provider(session), deadline: deadline, targetWindowIDs: windowIDs)
            return DialogPressExecutor.perform(
                snapshot: snapshot, deadline: deadline, session: session, expectedWindowID: expectedWindowID,
                decide: decide, press: { press($0, $1, deadline) })
        }
    }

    /// Bound only by tests.
    @TaskLocal static var current = DialogPressBoundary(
        provider: { AXDialogProbeProvider(session: $0) },
        press: { element, timeout, deadline in
            guard AXUIElementSetMessagingTimeout(element, timeout) == .success,
                  DispatchTime.now().uptimeNanoseconds < deadline.uptimeNanoseconds else { return .inspectionIncomplete }
            let err = AXUIElementPerformAction(element, kAXPressAction as CFString)
            if err == .success { return .pressed }
            // CannotComplete also means the application has not responded;
            // it must not tell a caller that retrying is certainly safe.
            let provesNoOp = (err == .actionUnsupported || err == .invalidUIElement)
            return .pressUnconfirmed(axError: err.rawValue, certainlyNotDelivered: provesNoOp)
        })
}

/// This operation stays synchronous: an abandoned read worker must never
/// decide or press a button after its caller has returned an error.
enum DialogPressExecutor {
    static func perform<Node>(
        snapshot: DialogTreeSnapshot<Node>, deadline: DispatchTime, session: GUISession,
        expectedWindowID: Int? = nil,
        decide: (SafariBridge.BlockingDialog) -> SafariBridge.DialogButton?,
        press: (Node, Float) -> SafariBridge.DialogPressOutcome
    ) -> SafariBridge.DialogPressOutcome {
        switch session.state {
        case .locked: return .sessionLocked
        case .unavailable: return .sessionUnavailable
        case .available: break
        }
        guard DispatchTime.now().uptimeNanoseconds < deadline.uptimeNanoseconds else { return .inspectionIncomplete }
        switch snapshot.scanResult {
        case .accessibilityDenied: return .accessibilityDenied
        case .inspectionIncomplete: return .inspectionIncomplete
        case .many(let messages): return .ambiguous(messages: messages)
        case .none: return .noDialogFound
        case .sessionLocked: return .sessionLocked
        case .sessionUnavailable: return .sessionUnavailable
        case .one: break
        }
        guard let current = snapshot.candidates.first,
            current.buttons.map(\.title) == current.dialog.buttons
        else { return .inspectionIncomplete }
        if let expectedWindowID, current.windowID != expectedWindowID {
            return .refused(current: current.dialog)
        }
        guard let button = decide(current.dialog) else { return .refused(current: current.dialog) }
        let element: Node
        switch button {
        case .at where current.dialog.isPanel: return .refused(current: current.dialog)
        case .at(let index) where current.buttons.indices.contains(index): element = current.buttons[index].element
        case .at: return .indexOutOfRange(buttonCount: current.buttons.count)
        case .cancel:
            guard let cancel = current.cancel else { return .refused(current: current.dialog) }
            element = cancel
        }
        switch session.state {
        case .locked: return .sessionLocked
        case .unavailable: return .sessionUnavailable
        case .available: break
        }
        let now = DispatchTime.now().uptimeNanoseconds
        guard now < deadline.uptimeNanoseconds else { return .inspectionIncomplete }
        let remaining = Float(Double(deadline.uptimeNanoseconds - now) / 1_000_000_000)
        return press(element, remaining)
    }
}
