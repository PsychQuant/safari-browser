import Foundation

/// A read-only description of a visible native dialog in one stable window.
/// It neither authorizes dismissal nor describes background tabs' pending dialogs.
struct WindowDialogStatus: Sendable {
    enum State: String, Sendable { case present, clear, unknown }
    let state: State
    let windowID: Int?
    let messages: [String]
    let reason: String?

    var jsonObject: [String: Any] {
        ["state": state.rawValue,
         "window_id": windowID.map { $0 as Any } ?? NSNull(),
         "messages": messages,
         "reason": reason.map { $0 as Any } ?? NSNull()]
    }

    var textSuffix: String? {
        switch state {
        case .clear: return nil
        case .present:
            if messages.count > 1 { return "[dialogs: \(messages.count)]" }
            return "[dialog: \(BlockingDialogWarning.messageText(messages.first ?? ""))]"
        case .unknown:
            return nil // Unknown is reported on stderr and in JSON; keep legacy text fields intact.
        }
    }
}

/// Reuse a rendered suffix only while listing adjacent tabs of the same
/// window in one immutable observation. Visibility is still per tab.
struct ListingDialogSuffix {
    let observation: WindowDialogObservation?
    private var previousID: Int?
    private var previousSuffix: String?

    init(_ observation: WindowDialogObservation?) { self.observation = observation }

    mutating func text(for windowID: Int?) -> String? {
        if previousID != windowID {
            previousID = windowID
            previousSuffix = observation?.status(for: windowID).textSuffix
        }
        return previousSuffix
    }
}

/// Only Sendable values cross the bounded worker boundary; AX nodes stay there, but for what
/// `BlockingDialog.Identity` holds, which nobody can take out of it.
/// The legacy verdict is preserved even when partial candidate details cannot
/// safely be associated with listing rows.
struct WindowDialogObservation: Sendable {
    @TaskLocal static var provider: (@Sendable () -> WindowDialogObservation)?
    let scanResult: SafariBridge.DialogScan
    /// Stable identity of the complete unique candidate, including a global
    /// observation. Carries no AX node.
    let singleDialogWindowID: Int?
    /// #489: the windows in which a dialog was seen, also by a look that was not complete.
    let windowIDsWithDialog: [Int]
    /// #359: the dialogs that were seen and the window of each, also by a look that was not complete. Only for saying what
    /// was seen: nothing may be pressed by it.
    let seenDialogs: [SeenDialog]
    struct SeenDialog: Sendable, Equatable { let windowID: Int, dialog: SafariBridge.BlockingDialog; var isWindow = false }
    /// The windows of which something could not be read, as far as their ids are known (#386).
    let unreadWindowIDs: [Int]
    /// #600: the windows that are a dialog themselves, as the question whether to leave a page is. Only those that were read
    /// whole: of a page window that could not be, the part that was read can look like one.
    var dialogWindowIDs: [Int] {
        seenDialogs.filter { $0.isWindow && !unreadWindowIDs.contains($0.windowID) && !$0.dialog.buttons.isEmpty }.map(\.windowID)
    }
    /// Whether windows were looked at but not all of them could be read.
    var isIncomplete: Bool { reason == "incomplete" }
    /// Whether every window could be read, and this one is not among them: Accessibility does not list it (#553).
    func misses(_ windowID: Int) -> Bool { reason == nil && !observedWindowIDs.contains(windowID) }
    /// Whether the windows could not be looked at because Accessibility is not granted.
    var isDenied: Bool { reason == "denied" }
    private let observedWindowIDs: Set<Int>
    private let dialogsByWindowID: [Int: [SafariBridge.BlockingDialog]]
    private let reason: String?

    init<Node>(snapshot: DialogTreeSnapshot<Node>) {
        scanResult = snapshot.scanResult
        singleDialogWindowID = snapshot.isComplete && !snapshot.accessibilityDenied && snapshot.candidates.count == 1
            ? snapshot.candidates[0].windowID : nil
        observedWindowIDs = snapshot.observedWindowIDs
        windowIDsWithDialog = Set(snapshot.candidates.map(\.windowID)).sorted()
        seenDialogs = snapshot.candidates.map { .init(windowID: $0.windowID, dialog: $0.dialog, isWindow: $0.isWindow) }
        unreadWindowIDs = snapshot.unreadWindowIDs.sorted()
        reason = snapshot.accessibilityDenied ? "denied" : (snapshot.isComplete ? nil : "incomplete")
        var dialogs: [Int: [SafariBridge.BlockingDialog]] = [:]
        if reason == nil {
            for candidate in snapshot.candidates {
                dialogs[candidate.windowID, default: []].append(candidate.dialog)
            }
        }
        dialogsByWindowID = dialogs
    }

    private init(reason: String, scanResult: SafariBridge.DialogScan) {
        self.reason = reason
        self.scanResult = scanResult
        singleDialogWindowID = nil
        observedWindowIDs = []
        windowIDsWithDialog = []
        seenDialogs = []
        unreadWindowIDs = []
        dialogsByWindowID = [:]
    }

    static func unavailable(reason: String) -> Self {
        let scan: SafariBridge.DialogScan
        switch reason {
        case "locked": scan = .sessionLocked
        case "unavailable": scan = .sessionUnavailable
        case "denied": scan = .accessibilityDenied
        default: scan = .inspectionIncomplete
        }
        return .init(reason: reason, scanResult: scan)
    }

    static func capture(
        session: GUISession = .live, environment: [String: String] = ProcessInfo.processInfo.environment,
        look: (GlobalDialogProbe) -> Self = { $0.observe() }
    ) -> Self {
        let disabled = DaemonRequestContext.current?.dialogProbeDisabled
            ?? (environment[BlockingDialogGate.optOutVariable] == "1")
        if disabled {
            return .unavailable(reason: "disabled")
        }
        if let provider { return provider() }
        switch session.state {
        case .locked: return .unavailable(reason: "locked")
        case .unavailable: return .unavailable(reason: "unavailable")
        case .available: return look(GlobalDialogProbe.shared)
        }
    }

    /// The targeted-listing warning uses the same complete observation and
    /// ordered raw button details as the row metadata, never another AX scan.
    func singleDialog(for windowID: Int?) -> SafariBridge.BlockingDialog? {
        guard reason == nil, let windowID, windowID > 0,
              observedWindowIDs.contains(windowID),
              let dialogs = dialogsByWindowID[windowID], dialogs.count == 1 else { return nil }
        return dialogs[0]
    }

    func status(for windowID: Int?) -> WindowDialogStatus {
        if let reason { return .init(state: .unknown, windowID: windowID, messages: [], reason: reason) }
        guard let windowID, windowID > 0 else {
            return .init(state: .unknown, windowID: windowID, messages: [], reason: "missingID")
        }
        guard observedWindowIDs.contains(windowID) else {
            return .init(state: .unknown, windowID: windowID, messages: [], reason: "notobserved")
        }
        let messages = (dialogsByWindowID[windowID] ?? []).map(\.message)
        return .init(state: messages.isEmpty ? .clear : .present, windowID: windowID, messages: messages, reason: nil)
    }
}
