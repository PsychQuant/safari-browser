import Foundation

/// #126: what the entry-point probe found for the window a command targets.
///
/// `unprobed` is not `clear`: there is no complete observation (probe disabled,
/// target unresolved, window unreadable, or traversal incomplete). Failed reads,
/// time limits, and truncated branches never establish the absence of a dialog.
enum BlockingDialogState: Sendable, Equatable {
    case unprobed
    case accessibilityDenied
    case clear
    case present(SafariBridge.BlockingDialog)
}

/// The line a command that resolves through the shared document resolver
/// prints on stderr when a dialog is in the way — the first line it writes
/// itself (a `--tab` notice or `--first-match` summary can precede it; the
/// native-target commands share the same gate).
///
/// Shared with `dialog list` so the two never describe the same dialog in two
/// vocabularies. One line by construction — line separators in the dialog's
/// own text are folded (verify round 2, B2) — so `head -1` sees all of it.
/// Honest limit: `2>&1 | tail -1` is not rescued by this line. For a
/// read-only command that succeeds it shows the command's stdout (it flushes
/// last), and for the JavaScript path the last line of the error is its
/// closing sentence, not the dialog's text. Preserving the upstream non-zero
/// exit requires `set -o pipefail` or inspecting the upstream command status;
/// otherwise the pipeline reports `tail`'s status. Text fields share the #114
/// escaping boundary and an explicit rendered-length limit.
enum BlockingDialogWarning {
    static func firstLine(windowKey: BlockingDialogGate.WindowKey, dialog: SafariBridge.BlockingDialog) -> String {
        "⚠ BLOCKING DIALOG in \(windowKey.humanDescription): \(messageText(dialog))"
            + " — buttons: \(buttonsText(dialog)). Run: \(listCommand(windowKey))"
    }

    /// The probe could not establish a complete answer for this target.
    static func unmappableLine(windowKey: BlockingDialogGate.WindowKey) -> String {
        "⚠ dialog probe could not inspect \(windowKey.humanDescription) completely;"
            + " a blocking dialog there would go unnoticed — run: \(listCommand(windowKey))"
    }

    /// Only the window that is meant, when its id is known: a scan of all windows can fail because of another one (#326).
    static func listCommand(_ key: BlockingDialogGate.WindowKey) -> String {
        guard case .id(let id) = key, id > 0 else { return "safari-browser dialog list" }
        return "safari-browser dialog list --window-id \(id)"
    }

    /// The same for a window that is a dialog itself (#600). Safari does not say which profile it belongs to, so it is not
    /// found among the windows of the preferred one: the command has to be run without that.
    static func listCommand(ofDialogWindow id: Int) -> String {
        (PreferredProfile.current == nil && !PreferredProfile.isSwitchedOff ? "" : PreferredProfile.withoutIt) + listCommand(.id(id))
    }

    /// #600: the window that was asked for could not be read, and a dialog stands in a window of its own. Its id only: it can
    /// be about a page of another profile. Nil when there is none.
    /// One of the scope is left out: that it could not be read is what was said already.
    static func ownWindowLine(_ observation: WindowDialogObservation, besides scope: Set<Int>, afterPress: Bool = false) -> String? {
        let ids = observation.dialogWindowIDs.filter { !scope.contains($0) }
        guard let first = ids.first else { return nil }
        return "⚠ Safari shows a dialog as a window of its own, " + ids.map { "window id \($0)" }.joined(separator: " and ")
            + ". The question whether to leave a page is shown so, and the window of that page cannot be read then."
            + " Which window it belongs to is not known. Nothing \(afterPress ? "else " : "")was pressed. Read it, without --profile, with: \(listCommand(ofDialogWindow: first))"
    }

    static func probeUnavailableLine() -> String {
        // #401: the pane is named both ways; macOS 27 no longer calls it Accessibility.
        "⚠ dialog probe unavailable (\(SetupCommand.accessibilityPaneName) not granted) — a blocking dialog would go unnoticed;"
            + " grant it or run: safari-browser setup"
    }

    /// #399: a call into the tab timed out and the probe could not look, because Accessibility is not
    /// granted. A page dialog (`alert` / `confirm` / `prompt`) holds the tab exactly like this, so say
    /// so before the timeout's own Console.app hint, which is the least likely cause here.
    /// Without a key it was a whole script of `exec` that a daemon ran: which step waits, and where, is not known.
    static func possibleDialogLine(windowKey: BlockingDialogGate.WindowKey?) -> String {
        "⚠ \(windowKey?.humanDescription ?? "the script") did not answer, and the dialog probe is unavailable (Accessibility not granted):"
            + " a page dialog (alert, confirm, prompt) may be blocking \(windowKey == nil ? "a" : "this") tab, and one in another Safari window can do the same; it cannot be confirmed without Accessibility."
            + " Look at the Safari window (check other Spaces too), or grant Accessibility (run: safari-browser setup)."
            + " If the page was just submitting a form, check whether it went through before submitting again."
    }

    /// #489: a call into the tab timed out, and nothing in its own window explains it. While a dialog is open in one
    /// window, `do JavaScript` gets no answer from the pages of the others. Ids only: the dialog can be in a window of
    /// another profile. Nil when a complete look found no dialog, or there was no look.
    static func otherWindowLine(windowKey: BlockingDialogGate.WindowKey?, observation: WindowDialogObservation) -> String? {
        if windowKey == nil, observation.isDenied { return possibleDialogLine(windowKey: nil) }
        let ids = observation.windowIDsWithDialog
        // The window of the target is one of Safari's. When it is not in the list, the look did not see all of them.
        var incomplete = observation.isIncomplete, isElsewhere = false
        if case .id(let own) = windowKey, own > 0, observation.misses(own) { (incomplete, isElsewhere) = (true, true) }
        guard !ids.isEmpty || incomplete else { return nil }
        let unread = "not every Safari window could be read" + (isElsewhere ? ", and its own is not listed: it can be in a Space that is not shown now" : "")
        // What an incomplete look saw can turn out to be a page window whose own nodes could not be read.
        let seen = ids.isEmpty ? unread
            : "a dialog \(incomplete ? "may be" : "is") open in " + ids.map { "window id \($0)" }.joined(separator: " and ")
                + (incomplete ? " (\(unread))" : "")
        var first = ids.first
        if case .id(let own) = windowKey, ids.contains(own) { first = own } // the likeliest cause
        return "⚠ \(windowKey?.humanDescription ?? "the script") did not answer, and \(seen): a dialog keeps the page of its own window from answering,"
            + " and can keep the pages of all other Safari windows from it too. Nothing was pressed. Read it with:"
            + " \(first.map { observation.dialogWindowIDs.contains($0) ? listCommand(ofDialogWindow: $0) : listCommand(.id($0)) } ?? listCommand(.front))"
    }

    /// Quoted dialog text, or an explicit stand-in. Saying nothing about an
    /// unreadable message would read as "no dialog" (see #127 for why the text
    /// can be missing even when the dialog is real).
    static func messageText(_ dialog: SafariBridge.BlockingDialog) -> String {
        messageText(dialog.message)
    }

    static func messageText(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "(no readable message)" : TerminalText.quotedDialogField(raw)
    }

    static func buttonsText(_ dialog: SafariBridge.BlockingDialog) -> String {
        buttonsText(dialog.buttons)
    }

    /// Bound the complete list as well as each individual title. Keep quotes
    /// balanced and mark omitted buttons, without changing the raw AX titles.
    static func buttonsText(_ buttons: [String]) -> String {
        guard !buttons.isEmpty else { return "(none exposed)" }
        let omitted = ", " + TerminalText.truncationMarker
        var rendered = ""
        for (index, button) in buttons.enumerated() {
            let separator = rendered.isEmpty ? "" : ", "
            let reserve = index < buttons.count - 1 ? omitted.unicodeScalars.count : 0
            let available = TerminalText.dialogFieldLimit - rendered.unicodeScalars.count
                - separator.unicodeScalars.count - reserve
            if available < TerminalText.truncationMarker.unicodeScalars.count + 2 {
                return rendered + omitted
            }
            rendered += separator + TerminalText.quotedDialogField(button, limit: available)
        }
        return rendered
    }

    /// Fold the seven scalars Foundation's `.newlines` counts as line breaks —
    /// LF, VT, FF, CR, NEL (U+0085), LS (U+2028), PS (U+2029) — into one space
    /// and collapse the runs (which also collapses pre-existing double spaces),
    /// so page-controlled text cannot add a second line.
    static func oneLine(_ raw: String) -> String {
        let folded = raw.unicodeScalars.map { scalar -> String in
            switch scalar {
            case "\n", "\u{000B}", "\u{000C}", "\r", "\u{0085}", "\u{2028}", "\u{2029}": return " "
            default: return String(scalar)
            }
        }.joined()
        return folded.split(separator: " ", omittingEmptySubsequences: true)
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// Target-keyed memory of entry probes, scoped to the CLI or daemon request.
///
/// The bridge asks it once per resolved window; JavaScript dispatch asks it
/// whether to refuse. Everything that touches the outside world — the AX probe,
/// stderr, the environment, the clock — is injected so the decisions can be
/// tested without a Safari and without a dialog on screen.
final class BlockingDialogGate: @unchecked Sendable {

    /// Which window to probe, in the terms the target resolver already has.
    enum WindowKey: Hashable, Sendable {
        case front
        case index(Int)
        /// Safari's AppleScript `window id`, measured equal to the CGWindowID
        /// (#126: 2838 / 220 / 6097 / 438 / 11656 matched one for one).
        case id(Int)

        var humanDescription: String {
            switch self {
            case .front: return "front window"
            case .index(let n): return "window \(n)"
            case .id(let id): return "window id \(id)"
            }
        }
    }

    /// A JS invocation includes target resolution and multiple protocol calls.
    /// Its single probe allowance must survive cache expiry, without extending
    /// the lifetime of the evidence itself. Task-local ownership also separates
    /// nested and concurrent invocations in a persistent process.
    private final class ProbeAllowance: @unchecked Sendable {
        private let lock = NSLock()
        private var available = true

        func claim() -> Bool {
            lock.withLock {
                guard available else { return false }
                available = false
                return true
            }
        }
    }
    @TaskLocal private static var invocationAllowance: ProbeAllowance?

    static func withSingleProbe<T>(_ operation: () async throws -> T) async rethrows -> T {
        try await $invocationAllowance.withValue(ProbeAllowance()) { try await operation() }
    }

    private static let processGate = BlockingDialogGate()
    static var shared: BlockingDialogGate {
        DaemonRequestContext.current?.gate ?? MCPInvocationContext.current?.gate ?? processGate
    }

    /// Set to exactly `1` to disable the probe for batch scripts that accept
    /// the risk. Only that value counts (repo convention, `DaemonLog`): a
    /// script exporting `=0` must not switch a visibility mechanism off.
    /// What it switches off is all of #126 — the warning, the JavaScript
    /// fast-fail, and the "probe unavailable" notice.
    static let optOutVariable = "SAFARI_BROWSER_NO_DIALOG_PROBE"
    /// Set to exactly `1` to print the probe's cost and verdict after the
    /// warning line.
    static let debugVariable = "SAFARI_BROWSER_DIALOG_PROBE_DEBUG"

    private let lock = NSLock()
    private let probe: (WindowKey, TimeInterval) -> BlockingDialogState
    /// A gate with a probe of its own (a test) never looks at the real windows.
    private let hasOwnProbe: Bool
    private let stderr: (String) -> Void
    private let environment: [String: String]
    private let now: () -> TimeInterval
    private let ttl: TimeInterval

    private var cache: [WindowKey: (state: BlockingDialogState, at: TimeInterval)] = [:]
    // A newer check or reset must invalidate work that was started earlier.
    private var generation: UInt64 = 0
    private var latestProbe: [WindowKey: UInt64] = [:]
    /// Two separate once-flags: a "could not probe" notice must never silence
    /// a later real dialog (verify round 2, I1).
    private static let commandBudget: TimeInterval = 0.2
    private static let singleProbeBudget: TimeInterval = 0.1
    private var budgetCommitted: TimeInterval = 0
    private var budgetEpoch: UInt64 = 0
    /// The dialog that was named in each window, until the window is seen without one. Another one that is seen after a
    /// timeout is named too (#570).
    private var named: [WindowKey: SafariBridge.BlockingDialog] = [:]
    private var hasNamedOne = false
    private var lookedAtOtherWindows = false
    private var warnedUnavailable = false
    /// #399: some check in this gate's scope came back `accessibilityDenied`. Kept after the verdict
    /// itself expires, because the check after a timeout comes 30 s later and may not be allowed
    /// another probe (`withSingleProbe`).
    private var sawAccessibilityDenied = false

    init(
        probe: ((WindowKey) -> BlockingDialogState)? = nil,
        stderr: ((String) -> Void)? = nil,
        environment: [String: String]? = nil,
        now: (() -> TimeInterval)? = nil,
        ttl: TimeInterval = 2
    ) {
        hasOwnProbe = probe != nil
        if let probe { self.probe = { key, _ in probe(key) } }
        else { self.probe = { key, budget in SafariBridge.detectBlockingDialog(windowKey: key, budget: budget) } }
        self.stderr = stderr ?? { StandardError.say($0) }
        self.environment = environment ?? ProcessInfo.processInfo.environment
        self.now = now ?? { ProcessInfo.processInfo.systemUptime }
        self.ttl = ttl
    }

    /// A query never performs AX work and never borrows another window's answer.
    func state(for key: WindowKey) -> BlockingDialogState {
        let timestamp = now()
        return lock.withLock {
            guard environment[Self.optOutVariable] != "1", let cached = cache[key],
                  timestamp >= cached.at, timestamp - cached.at < ttl else {
                cache.removeValue(forKey: key)
                return .unprobed
            }
            return cached.state
        }
    }

    /// Keep the short state lock away from AX work: the bounded worker may be
    /// waiting on an unresponsive application while other windows need a result.
    /// `namesItAgain`: a dialog is named although the command named one before (#548).
    @discardableResult
    func check(_ key: WindowKey, forceRefresh: Bool = false, namesItAgain: Bool = false) -> BlockingDialogState {
        guard environment[Self.optOutVariable] != "1" else { return .unprobed }
        let started = now()
        let lookup: (cached: BlockingDialogState?, token: UInt64, reserved: TimeInterval, epoch: UInt64, limited: Bool) = lock.withLock {
            if !forceRefresh, let cached = cache[key],
               started >= cached.at, started - cached.at < ttl {
                return (cached.state, 0, 0, budgetEpoch, false)
            }
            generation &+= 1
            latestProbe[key] = generation
            cache.removeValue(forKey: key)
            let available = max(0, Self.commandBudget - budgetCommitted)
            let limited = available >= 0.001 && !(Self.invocationAllowance?.claim() ?? true)
            let reserved = available >= 0.001 && !limited ? min(Self.singleProbeBudget, available) : 0
            budgetCommitted += reserved
            return (nil, generation, reserved, budgetEpoch, limited)
        }
        let result: BlockingDialogState
        let reused = lookup.cached != nil
        if let cached = lookup.cached {
            result = cached
        } else {
            // Keep a small margin for returning and accounting; real AX work
            // is bounded by the worker. A zero budget never calls the provider.
            let observed = lookup.reserved > 0
                ? probe(key, max(0, lookup.reserved - 0.001)) : .unprobed
            let finished = now()
            let accepted: BlockingDialogState? = lock.withLock {
                if budgetEpoch == lookup.epoch {
                    let elapsed = lookup.reserved > 0 ? max(0, finished - started) : 0
                    budgetCommitted = max(0, budgetCommitted - lookup.reserved + elapsed)
                }
                guard latestProbe[key] == lookup.token else { return nil }
                let fresh = finished >= started && finished - started < ttl
                let state: BlockingDialogState = fresh ? observed : .unprobed
                cache[key] = (state, started)
                return state
            }
            guard let accepted else { return .unprobed }
            result = accepted
        }
        let messages: [String] = lock.withLock {
            var lines: [String] = []
            if result == .accessibilityDenied { sawAccessibilityDenied = true }
            switch result {
            case .present(let dialog) where !hasNamedOne || namesItAgain || (forceRefresh && named[key] != dialog):
                named[key] = dialog; hasNamedOne = true
                lines.append(BlockingDialogWarning.firstLine(windowKey: key, dialog: dialog) + "\n")
            case .accessibilityDenied where !warnedUnavailable:
                warnedUnavailable = true
                lines.append(BlockingDialogWarning.probeUnavailableLine() + "\n")
            case .unprobed where !warnedUnavailable && !reused && !lookup.limited:
                warnedUnavailable = true
                lines.append(BlockingDialogWarning.unmappableLine(windowKey: key) + "\n")
            case .present(let dialog) where named[key] != dialog:
                named[key] = nil  // the one that was named has gone
            case .clear:
                named[key] = nil
            case .present, .accessibilityDenied, .unprobed:
                break
            }
            return lines
        }
        // Writers may inspect the gate; never invoke injected code under its lock.
        for message in messages { stderr(message) }
        if environment[Self.debugVariable] == "1" {
            let ms = Int((max(0, now() - started) * 1000).rounded())
            let cost = lookup.limited ? "(skipped: invocation limit)" : reused ? "(cached)" : "\(ms) ms"
            stderr("dialog probe: \(key.humanDescription) \(cost) → \(result.debugName)\n")
        }
        return result
    }

    /// #399: whether a call that just timed out may be held by a dialog the probe could not see.
    /// `after` is what the check made after the timeout returned: denied now, or no answer now
    /// (budget, invocation limit) after a denial earlier in this gate's scope. A probe that worked
    /// (`clear`, `present`) answers the question instead.
    func dialogCannotBeRuledOutForLackOfAccessibility(after: BlockingDialogState) -> Bool {
        switch after {
        case .accessibilityDenied: return true
        case .unprobed: return lock.withLock { sawAccessibilityDenied }
        case .clear, .present: return false
        }
    }

    /// #489: the line about a dialog in another window, after a timeout that nothing in the target's own window
    /// explains. All windows are looked at once per command, outside the budget of the entry probes: the command has
    /// just waited for the whole time limit.
    func otherWindowLine(than key: WindowKey?, after: BlockingDialogState) -> String? {
        guard after == .clear || after == .unprobed, environment[Self.optOutVariable] != "1",
              !hasOwnProbe || WindowDialogObservation.provider != nil,
              lock.withLock({ defer { lookedAtOtherWindows = true }; return !lookedAtOtherWindows }) else { return nil }
        return BlockingDialogWarning.otherWindowLine(windowKey: key, observation: .capture { $0.lookForDialogs() })
    }

    /// Refuse JavaScript only on current evidence for this exact target.
    func throwIfBlocked(_ key: WindowKey) throws {
        if case .present(let dialog) = state(for: key) {
            throw SafariBrowserError.javaScriptDialogBlocking(message: dialog.message, buttons: dialog.buttons)
        }
    }

    /// Each daemon exec step is a logical command, just like its subprocess
    /// counterpart. Refresh evidence and its budget, retaining request warnings.
    func beginCommand() {
        lock.withLock {
            cache.removeAll()
            latestProbe.removeAll()
            budgetCommitted = 0
            budgetEpoch &+= 1
        }
    }

    /// A dialog dismissal invalidates cached and in-flight observations alike.
    func reset() {
        lock.withLock {
            cache.removeAll()
            latestProbe.removeAll()
            budgetCommitted = 0
            budgetEpoch &+= 1
            named.removeAll(); hasNamedOne = false
            lookedAtOtherWindows = false
            warnedUnavailable = false
            sawAccessibilityDenied = false
        }
    }
}

private extension BlockingDialogState {
    var debugName: String {
        switch self {
        case .unprobed: return "unprobed"
        case .accessibilityDenied: return "accessibility denied"
        case .clear: return "clear"
        case .present(let dialog) where !dialog.path.isEmpty:
            // #328: where the node was, so a false positive can be named.
            return "present at " + TerminalText.escaped(
                dialog.path.joined(separator: " > "), limit: TerminalText.dialogFieldLimit)
        case .present: return "present"
        }
    }
}
