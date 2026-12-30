import ArgumentParser
import Foundation

/// The windows that `dialog list` and `dialog dismiss` look at (#387, #398). None given: every window of Safari.
struct DialogScope: Equatable, Sendable {
    let windowIDs: Set<Int>
    /// As it is named in what is printed.
    let label: String

    static func window(_ id: Int) -> DialogScope { .init(windowIDs: [id], label: "Safari window id \(id)") }
}

/// `--window-id`, `--window` and `--profile`, as other commands have them. No option for a tab: a dialog that Safari
/// exposes belongs to the tab its window shows, so `--url` would name a tab and look at another one's dialog.
struct DialogScopeOptions: ParsableArguments {
    @Option(name: .customLong("window-id"), help: "Look only at this window, by its stable Safari id (`window_id` of `documents --json`)")
    var windowID: Int?

    @Option(name: .long, help: "Look only at the N-th window from the front (with --profile: of that profile)")
    var window: Int?

    @Option(name: .customLong("profile"), help: "Look only at the windows of this Safari profile (default: the one that `safari-browser config` shows)")
    var profileFlag: String?

    /// The flag, else the preferred profile (#554).
    var profile: String? {
        get { profileFlag ?? PreferredProfile.current?.name }
        set { profileFlag = newValue }
    }

    func validate() throws {
        if let windowID, windowID <= 0 {
            throw ValidationError("--window-id must be a positive stable window ID, not a window index")
        }
        if let window, window <= 0 { throw ValidationError("--window must be a positive number") }
        if windowID != nil, window != nil { throw ValidationError("--window-id and --window exclude each other") }
        if profileFlag == nil { try PreferredProfile.requireUsable() }
        if let profile = profileFlag, profile.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || profile.unicodeScalars.contains(where: { $0.properties.generalCategory == .control }) {
            throw ValidationError("--profile needs the name of a profile, without control characters")
        }
    }

    /// The scope that was asked for, or nil. The windows are looked up once, here; every read of the command and the
    /// press then go by their ids. A window that cannot be told is an error: an empty scope would read as "no dialog".
    ///
    /// `expected` is the window of `--expect-window-id`, which narrows the scope and has to be in it.
    func resolve(expecting expected: Int? = nil) async throws -> DialogScope? {
        let scope: DialogScope?
        // Safari is asked for the windows only below. Behind a locked screen a window it does not give is not missing.
        if window != nil || profile != nil { try GUISession.live.requireAvailable() }
        // Spaces are kept: `"Work "` is not the profile `Work`, and the message has to show it.
        let named = profile.map { "of profile \"\(TerminalText.escaped($0, limit: 254))\"" }
        if profile == nil, let windowID {
            scope = .window(windowID)
        } else if windowID != nil || window != nil {
            let target: SafariBridge.TargetDocument = windowID.map { .windowID($0, tabInWindow: nil) } ?? .windowIndex(window!)
            let id: Int?
            // Only without a profile: Safari counts the windows of all of them.
            if profile == nil, let anchor = await SafariBridge.readWindowAnchor(index: window!) {
                id = anchor.windowID
            } else {
                let windows = try await SafariBridge.listAllWindows()
                do { id = try SafariBridge.pickNativeTarget(target, in: windows, profile: profile).windowID }
                catch SafariBrowserError.documentNotFound {
                    let window = windowID.map { "window id \($0)" } ?? "window \(window!)"
                    throw SafariBrowserError.dialogScopeNotFound(window + (named.map { " " + $0 } ?? ""))
                }
            }
            guard let id, id > 0 else { throw SafariBrowserError.dialogInspectionIncomplete() }
            scope = .window(id)
        } else if let profile {
            let ids = try await SafariBridge.listAllWindows().filter { $0.profile == profile }.map { $0.windowID ?? 0 } // 0: the scan refuses a window without an id
            guard !ids.isEmpty else { throw SafariBrowserError.dialogScopeNotFound(named!) }
            scope = .init(windowIDs: Set(ids), label: "the windows \(named!)")
        } else {
            scope = nil
        }
        guard let expected else { return scope }
        guard scope.map({ $0.windowIDs.contains(expected) }) ?? true else {
            throw ValidationError(DialogDismissCommand.expectationMismatch)
        }
        return .window(expected)
    }
}
