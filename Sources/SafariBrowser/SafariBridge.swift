import ApplicationServices
import AppKit
import CoreGraphics
import Foundation

// MARK: - Private AX SPI (#23 verify R5→R6)
//
// Apple's public AX API does not expose the CGWindowID for a given
// AXUIElement. The private SPI `_AXUIElementGetWindow` does, and has
// been stable since macOS 10.6 — used by Hammerspoon, yabai, Rectangle,
// Magnet, and most macOS window-management tools. We declare it via
// `@_silgen_name` because Swift does not export the symbol publicly.
//
// This is what lets us map AppleScript `window N` → CG window ID
// without RAISING the window. Bounds and title matching (R1-R5) all
// have failure modes; AX is the only API that talks to Safari's
// internal window table directly.
@_silgen_name("_AXUIElementGetWindow")
private func _AXUIElementGetWindow(_ element: AXUIElement, _ outID: UnsafeMutablePointer<CGWindowID>) -> AXError

enum SafariBridge {
    // MARK: - Document Targeting (#17/#18/#21)

    /// #354: see `TargetDocument.PinnedFrom`.
    typealias PinnedFrom = TargetDocument.PinnedFrom

    /// Selects which Safari document a command should operate on. Every case
    /// resolves to a concrete AppleScript document reference via
    /// `resolveDocumentReference(_:)`, which is safe to interpolate into a
    /// `tell application "Safari"` block.
    ///
    /// The default `.frontWindow` resolves to `document of front window`.
    ///
    /// It used to be `document 1`, chosen over `current tab of front window`
    /// so read-only queries would survive a modal sheet on the front window
    /// (#21). But Safari's `documents` collection **omits tab-less windows**
    /// (measured: 4 windows, 3 documents), and the collection follows window
    /// order — so when the frontmost window has no tabs, `document 1` is a
    /// *different window's* document and every default-target command silently
    /// operates on a page the caller never asked for (#97).
    ///
    /// Naming the window instead makes that case fail loudly: a tab-less front
    /// window has no document, so the reference raises rather than resolving
    /// to someone else's page.
    ///
    /// The #21 concern was measured before making the change, under both
    /// dialog shapes this tool can create — a JavaScript `alert` and a native
    /// file picker. `document of front window` was readable under both, as was
    /// `document 1`, `count of tabs of front window`, and even the
    /// `current tab of front window` that #21 originally found blocked. Only
    /// `do JavaScript` blocks (which is #89's business, not targeting's).
    enum TargetDocument: Sendable, Equatable {
        case frontWindow
        case windowIndex(Int)
        /// Select document by URL via a `UrlMatcher` sum-type. Variance
        /// in matching mode (substring, exact, endsWith, regex) is
        /// encapsulated in `UrlMatcher` so downstream switches on
        /// `TargetDocument` stay flat. All matcher cases resolve through
        /// the native-path resolver (`resolveNativeTarget` →
        /// `pickNativeTarget`) for uniform fail-closed semantics.
        case urlMatch(UrlMatcher)
        case documentIndex(Int)
        /// Identity-anchored concrete target (#79) — produced by
        /// `resolveToConcreteTarget` from a `.urlMatch` /
        /// `.documentIndex` resolution when the enumeration carried the
        /// window's stable AppleScript id. References render as
        /// `tab T of window id W`, which survives z-order churn that
        /// dangles positional `window N` refs mid-command. `rematch`
        /// carries the original URL matcher so per-round-trip guards can
        /// verify the tab still matches and a bounded retry can
        /// re-resolve once; `nil` for `.documentIndex`-originated
        /// targets (no matcher to re-verify against). `profile` carries
        /// the resolve-time `--profile` filter so the bounded retry
        /// re-resolves within the same profile (verify finding: a
        /// profile-blind retry could dispatch into another profile's
        /// same-URL tab — an isolation violation).
        case resolvedTab(windowID: Int, tabInWindow: Int, rematch: UrlMatcher?, profile: String?)
        /// #180 verify R2: the default target / `--window N` anchored at
        /// command start — the window by its stable id, and the index its
        /// current tab had then. Unlike `.resolvedTab` it asserts, in the same
        /// AppleScript as every JavaScript dispatch, that tab `tabInWindow` is
        /// STILL that window's current tab, so a tab closing to its left (the
        /// index then names the next tab), a reorder, or the user switching
        /// tabs fails closed instead of silently running in another tab.
        /// Produced only by `resolveToAnchoredTarget` (i.e. by `js` and `wait`).
        case anchoredCurrentTab(windowID: Int, tabInWindow: Int, profile: String?)
        /// #352: `--window-id W` — the current tab of the window whose stable
        /// AppleScript id is W (`id of window`). Unlike `.windowIndex(N)` it
        /// never names a z-order position, so a window raised in front of it
        /// (including by this tool's own `activate`) cannot redirect it. Every
        /// reference renders as `window id W`; a missing id fails closed and
        /// never falls back to `front window`. The async anchoring entry
        /// (`resolveToAnchoredTarget`) turns it into `.anchoredCurrentTab`.
        /// `tabInWindow` is `--tab-in-window T`. This case is how a user's id
        /// stays *unchecked* until something checks it: every consumer treats a
        /// `.resolvedTab` as already validated, so `--window-id` never starts
        /// as one (the anchoring entry and the profile branch of
        /// `resolveToConcreteTarget` collapse it after checking).
        /// `pinnedFrom` (#354) is where the id came from when
        /// `TargetOptions.pinWindowAtStart` read it from `--window N`: the N
        /// (how a miss is worded) and, separately, the profile the id was
        /// checked against in this process (see `PinnedFrom`). It never
        /// changes which window is addressed.
        case windowID(Int, tabInWindow: Int? = nil, pinnedFrom: PinnedFrom? = nil)
        /// #354: the origin of a window id that `TargetOptions.pinWindowAtStart` read from `--window N`.
        ///
        /// Two facts, deliberately apart. `window` is the N the user typed; it only words a miss, and it is
        /// what the private `--pinned-from-window` flag carries to an `exec` step. `check` records the
        /// window id and the profile it was checked against IN THIS PROCESS, and it is the only thing that lets a call skip
        /// its own `--profile` check. It is never read from a flag or from a daemon request: an id that
        /// arrives from another process, or typed by hand, has `check == nil` and is checked
        /// against `--profile` like any `--window-id W` (verify round 2: the skip used to key on `window`
        /// alone, so the flag by itself switched the profile check off).
        struct PinnedFrom: Sendable, Equatable, ExpressibleByIntegerLiteral {
            /// What was checked: this window id, against this profile. The id is part of the record so that a
            /// copy whose id is changed afterwards does not carry the check to another window (verify round 3).
            struct ProfileCheck: Sendable, Equatable, Codable {
                let profile: String
                let windowID: Int
            }

            let window: Int
            let check: ProfileCheck?

            init(window: Int, check: ProfileCheck? = nil) {
                self.window = window
                self.check = check
            }

            init(integerLiteral value: Int) { self.init(window: value) }

            /// Whether a call under `profile` may address `windowID` without checking the profile again.
            func wasChecked(windowID: Int, against profile: String?) -> Bool {
                guard let profile, !profile.isEmpty, let check else { return false }
                return check.profile == profile && check.windowID == windowID
            }
        }

        /// Composite target: the tab-in-window-th tab of the window-th
        /// window. Addresses same-URL duplicate tabs that `.urlMatch`
        /// cannot disambiguate (issue #28 gap #2). Always requires both
        /// coordinates — `TargetOptions.validate()` rejects solo
        /// `--tab-in-window` at the CLI boundary, and `pickNativeTarget`
        /// rejects out-of-range values.
        case windowTab(window: Int, tabInWindow: Int)

        /// Map a `--window N` integer to the correct targeting case
        /// (`.windowIndex(N)` → "document of window N"). Critical for
        /// window-scoped commands: do NOT use `.documentIndex(N)` here —
        /// that resolves to Safari's global `document N` collection
        /// index, which is NOT window N's current tab in multi-window
        /// sessions (#23 verify R1 finding). Passing `nil` preserves
        /// legacy `.frontWindow` behavior.
        static func forWindow(_ n: Int?) -> TargetDocument {
            n.map { .windowIndex($0) } ?? .frontWindow
        }
    }

    /// Translate a `TargetDocument` into a Safari AppleScript document
    /// reference expression. The returned string is designed to replace
    /// `document 1` (or equivalently `current tab of front window`) inside
    /// any `tell application "Safari" to ...` block.
    ///
    /// URL patterns are escaped via `escapedForAppleScript` so that quotes
    /// and backslashes in user input cannot break out of the AppleScript
    /// string literal.
    static func resolveDocumentReference(_ target: TargetDocument) -> String {
        switch target {
        case .frontWindow:
            // #97: NOT `document 1` — that is the first entry of a collection
            // which skips tab-less windows, so it silently points at another
            // window whenever the front one has no tabs.
            return "document of front window"
        case .windowIndex(let n):
            return "document of window \(n)"
        case .urlMatch:
            // Per document-targeting spec delta: .urlMatch resolves through
            // the native-path resolver (resolveNativeTarget → pickNativeTarget)
            // so every matcher kind (contains/exact/endsWith/regex) obeys the
            // unified fail-closed policy uniformly. This branch is unreachable
            // in production because resolveToAppleScript dispatches .urlMatch
            // exclusively through resolveNativeTarget; defensive guard below.
            preconditionFailure(
                "TargetDocument.urlMatch SHALL be resolved through the native-path "
                + "resolver (resolveNativeTarget), not resolveDocumentReference"
            )
        case .documentIndex(let n):
            return "document \(n)"
        case .windowTab(let w, let t):
            return "tab \(t) of window \(w)"
        case .resolvedTab(let windowID, let tab, _, _):
            // #79: window id is stable for the window's lifetime, unlike
            // the z-order `window N` index the other cases use.
            return "tab \(tab) of window id \(windowID)"
        case .anchoredCurrentTab(let windowID, let tab, _):
            return "tab \(tab) of window id \(windowID)"
        case .windowID(let windowID, let tab, _):
            // #352: the window by its stable id — never a z-order position.
            if let tab { return "tab \(tab) of window id \(windowID)" }
            return "document of window id \(windowID)"
        }
    }

    /// Produce an AppleScript document reference from a
    /// `ResolvedWindowTarget`. Pure — used by `resolveToAppleScript`
    /// after Native-path resolution. When `tabIndexInWindow` is set,
    /// the reference points at that specific tab; otherwise it points
    /// at the current tab's document via `document of window N`.
    static func docRefFromResolved(_ resolved: ResolvedWindowTarget) -> String {
        // #79: identity-anchored form when the enumeration carried the
        // stable window id. Window-level targets keep the document-scoped
        // form while identifying the same window independently of z-order.
        if let windowID = resolved.windowID, windowID > 0 {
            if let tab = resolved.anchorTabIndex ?? resolved.tabIndexInWindow {
                return "tab \(tab) of window id \(windowID)"
            }
            return "document of window id \(windowID)"
        }
        if let tab = resolved.tabIndexInWindow {
            return "tab \(tab) of window \(resolved.windowIndex)"
        }
        return "document of window \(resolved.windowIndex)"
    }

    /// Small predicate — keeps `if profile != nil, !resolvedTab` guards
    /// readable (a `case` pattern can't sit in a compound condition).
    private static func isResolvedTab(_ target: TargetDocument) -> Bool {
        if case .resolvedTab = target { return true }
        return false
    }

    /// Async dispatch: produce an AppleScript document reference after
    /// (when needed) running the Native-path resolver. This is the
    /// unified entry point for `.urlContains` / `.documentIndex` /
    /// `.windowTab` targets — they go through `resolveNativeTarget`
    /// first so multi-match `.urlContains` fails closed with
    /// `ambiguousWindowMatch` (per the `human-emulation` fail-closed
    /// requirement) instead of silently picking the first match as
    /// `(first document whose URL contains ...)` would.
    ///
    /// `.frontWindow` / `.windowIndex` bypass enumeration and use the
    /// sync mapping directly — no resolution needed.
    /// `firstMatch` / `warnWriter` plumb the CLI's `--first-match` intent
    /// through to `resolveNativeTarget` so read-path commands (`js`,
    /// `get`, `snapshot`, `storage`, `wait`, …) honor multi-match
    /// fallback identically to native-path commands (#33 plumb-through
    /// fix). Defaults keep the parameter additive for existing callers.
    struct ResolvedScriptTarget {
        let reference: String
        let key: BlockingDialogGate.WindowKey
        let diagnosticTarget: BackgroundTabDiagnosticTarget?

        init(reference: String, key: BlockingDialogGate.WindowKey,
             diagnosticTarget: BackgroundTabDiagnosticTarget? = nil) {
            self.reference = reference
            self.key = key
            self.diagnosticTarget = diagnosticTarget
        }
    }

    static func resolveToAppleScript(
        _ target: TargetDocument, firstMatch: Bool = false,
        warnWriter: ((String) -> Void)? = nil, profile: String? = nil
    ) async throws -> String {
        try await resolveScriptTarget(target, firstMatch: firstMatch,
                                      warnWriter: warnWriter, profile: profile).reference
    }

    static func resolveScriptTarget(
        _ target: TargetDocument, firstMatch: Bool = false,
        warnWriter: ((String) -> Void)? = nil, profile: String? = nil
    ) async throws -> ResolvedScriptTarget {
        return try await PerformanceTrace.spanAsync(.targetResolve) {
            if case .resolvedTab(let id, let tab, let matcher, _) = target {
                let key = BlockingDialogGate.WindowKey.id(id)
                BlockingDialogGate.shared.check(key)
                return ResolvedScriptTarget(reference: resolveDocumentReference(target), key: key,
                    diagnosticTarget: BackgroundTabDiagnosticTarget(windowID: id, tabIndex: tab, matcher: matcher))
            }
            if case .anchoredCurrentTab(let id, _, _) = target {
                // Already concrete; the current-tab guard in dispatchJS is the
                // per-step identity check. A current tab is never a background
                // tab, so no background diagnostic target.
                let key = BlockingDialogGate.WindowKey.id(id)
                BlockingDialogGate.shared.check(key)
                return ResolvedScriptTarget(reference: resolveDocumentReference(target), key: key)
            }
            if case .windowID(let id, let tab, let pinnedFrom) = target,
               (profile ?? "").isEmpty || pinnedFrom?.wasChecked(windowID: id, against: profile) == true {
                // #352: the reference names the window by id, so no
                // enumeration is needed; a missing id raises in the script and
                // `runTargetedAppleScript` reports it as `documentNotFound`.
                // With `--profile` the enumeration below checks membership —
                // except for an id `TargetOptions.pinWindowAtStart` checked
                // against that profile in this process (#354): a window's
                // profile does not change while it is open, so a second
                // enumeration per call would only cost (verify F5). The N the
                // id was pinned from is not that proof: it arrives in a flag.
                let key = BlockingDialogGate.WindowKey.id(id)
                BlockingDialogGate.shared.check(key)
                return ResolvedScriptTarget(reference: resolveDocumentReference(target), key: key,
                    diagnosticTarget: tab.map { BackgroundTabDiagnosticTarget(windowID: id, tabIndex: $0, matcher: nil) })
            }
            let resolved = try await resolveNativeTarget(from: target, firstMatch: firstMatch,
                                                        warnWriter: warnWriter, profile: profile)
            return ResolvedScriptTarget(reference: docRefFromResolved(resolved), key: windowKey(for: resolved),
                diagnosticTarget: backgroundDiagnosticTarget(for: target, resolved: resolved))
        }
    }

    static func backgroundDiagnosticTarget(
        for target: TargetDocument, resolved: ResolvedWindowTarget
    ) -> BackgroundTabDiagnosticTarget? {
        switch target {
        case .frontWindow, .windowIndex: return nil
        default: break
        }
        guard let id = resolved.windowID, id > 0,
              let tab = resolved.anchorTabIndex, tab > 0 else { return nil }
        let matcher: UrlMatcher?
        switch target {
        case .urlMatch(let value): matcher = value
        case .resolvedTab(_, _, let value, _): matcher = value
        default: matcher = nil
        }
        return BackgroundTabDiagnosticTarget(windowID: id, tabIndex: tab, matcher: matcher)
    }

    private static func emitBackgroundTabHint(
        for target: BackgroundTabDiagnosticTarget?, after cause: BackgroundTabDiagnostics.Cause, warnWriter: ((String) -> Void)?
    ) async {
        guard let target,
              let warning = BackgroundTabDiagnostics.warning(for: await BackgroundTabDiagnostics.inspect(target), after: cause, windowID: target.windowID) else { return }
        emitDiagnosticLine(warning, warnWriter: warnWriter)
    }

    /// One diagnostic line, to the command's writer, the daemon request, or stderr, in that order.
    private static func emitDiagnosticLine(_ text: String, warnWriter: ((String) -> Void)?) {
        let line = text + "\n"
        if let warnWriter { warnWriter(line) }
        else if let context = DaemonRequestContext.current { context.emit(line) }
        else { FileHandle.standardError.write(Data(line.utf8)) }
    }

    /// #354: the current position of the window whose id `pinWindowAtStart` read. A window that is gone is the
    /// pinned miss (`window N (window id W at command start)`); any other failure is thrown as it is.
    ///
    /// #377 item 9: only a not-found answer (-1719, -1728) means the window is gone. An answer that is not a
    /// positive whole number is an error of its own, so an unexpected reply is not reported as a closed window.
    static func readWindowIndex(windowID: Int, pinnedFrom: PinnedFrom) async throws -> Int {
        do {
            let raw = try await runAppleScript("tell application \"Safari\" to get index of window id \(windowID)", timeout: 2)
            let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let index = Int(text), index > 0 else {
                throw SafariBrowserError.appleScriptFailed(
                    unexpectedWindowIndexMessage(windowID: windowID, pinnedFrom: pinnedFrom, answer: text))
            }
            return index
        } catch SafariBrowserError.appleScriptFailed(let message) where isObjectNotFound(message) {
            // Falls through to the miss below.
        }
        throw SafariBrowserError.documentNotFound(
            pattern: windowIDDescription(windowID, tab: nil, pinnedFrom: pinnedFrom),
            availableDocuments: [windowIDMissNote(pinnedFrom: pinnedFrom, tabs: false)])
    }

    /// #377 item 9: the error for an index read that answered something other than a positive whole number. It
    /// names the window as the pinned miss does. The answer is quoted only when it is at most 20 Unicode scalars,
    /// each printable ASCII other than `"` and `\`, so a reply cannot add a line, a quote or a combining mark to
    /// the message; any other answer is described by its length.
    static func unexpectedWindowIndexMessage(windowID: Int, pinnedFrom: PinnedFrom?, answer: String) -> String {
        let scalars = answer.unicodeScalars
        let shown: String
        if scalars.isEmpty {
            shown = "an empty answer"
        } else if scalars.count <= 20,
                  scalars.allSatisfy({ (0x20...0x7E).contains($0.value) && $0 != "\"" && $0 != "\\" }) {
            shown = "\"\(answer)\""
        } else {
            shown = "an answer of \(scalars.count) Unicode scalar\(scalars.count == 1 ? "" : "s")"
        }
        return "Safari answered \(shown) for the position of "
            + "\(windowIDDescription(windowID, tab: nil, pinnedFrom: pinnedFrom)), not a window number; "
            + "the window was not looked up again"
    }

    /// Identity lookup is separate from the AX probe budget.
    private static func readWindowID(index: Int) async -> Int? {
        guard index > 0,
              let raw = try? await runAppleScript(
                "tell application \"Safari\" to get id of window \(index)", timeout: 1),
              let id = Int(raw.trimmingCharacters(in: .whitespacesAndNewlines)), id > 0 else { return nil }
        return id
    }

    /// Gate key for an enumerated target: the stable window id when the
    /// enumeration carried one, else the positional index (#126).
    static func windowKey(for resolved: ResolvedWindowTarget) -> BlockingDialogGate.WindowKey {
        if let id = resolved.windowID, id > 0 { return .id(id) }
        return .index(resolved.windowIndex)
    }

    /// The profile that a tab is still to be looked up in, once `given` was found to be `found`. A window that Safari gives
    /// no id for is then a number of Safari's own: counted within the profile again, it is another window (#573).
    static func profile(_ profile: String?, for found: TargetDocument, foundBy given: TargetDocument) -> String? {
        switch found {
        case .windowIndex, .windowTab: return found == given ? profile : nil
        default: return profile
        }
    }

    /// Resolve a `TargetDocument` to a **concrete** (window, tab) target
    /// and return it as a `.windowTab` / `.windowIndex` / `.frontWindow`
    /// that downstream calls can reuse without re-resolving. Intended for
    /// commands that issue multiple bridge calls per invocation (e.g.
    /// `JSCommand` which does store / read-length / read-result / delete
    /// sequentially): resolve once, pass the concrete target to every
    /// subsequent call so the `--first-match` warning fires **at most
    /// once per command** and subsequent calls cannot race on tab list
    /// changes (#33 R1 regression found during manual QA —
    /// `js --url-endswith /play --first-match` emitted the warning twice
    /// because every internal `doJavaScript` re-invoked the resolver).
    ///
    /// - `.frontWindow` / `.windowIndex` / `.windowTab` return unchanged
    ///   (already concrete).
    /// - `.urlMatch` / `.documentIndex` resolve via `resolveNativeTarget`
    ///   (fires `warnWriter` at most once) and collapse to `.resolvedTab`
    ///   when a specific tab is known, or `.windowID` when only the window is
    ///   known (tab defaults to current-of-window); `.windowTab` / `.windowIndex`
    ///   only when the enumeration carried no window id (`missing value`: Safari answered `missing value` for the id, or a window with no tabs whose id could not be read).
    static func resolveToConcreteTarget(
        _ target: TargetDocument,
        firstMatch: Bool = false,
        warnWriter: ((String) -> Void)? = nil,
        profile: String? = nil
    ) async throws -> TargetDocument {
        // Profile filter (Issue #47): when set, force resolution
        // through resolveNativeTarget even for already-concrete targets,
        // so the filter validates the target lives in the requested
        // profile (and throws documentNotFound otherwise).
        if profile != nil {
            // Already-concrete identity target: resolved (and
            // profile-validated) once at command entry — re-validating on
            // every internal round-trip would add an enumeration per call.
            if case .resolvedTab = target { return target }
            if case .anchoredCurrentTab = target { return target }
            // #354: an id `pinWindowAtStart` checked against this profile, in this process, at command start.
            if case .windowID(let id, _, let pinnedFrom?) = target, pinnedFrom.wasChecked(windowID: id, against: profile) { return target }
            let resolved = try await resolveNativeTarget(
                from: target,
                firstMatch: firstMatch,
                warnWriter: warnWriter,
                profile: profile
            )
            // #352: the profile filter has checked that window id W belongs
            // to the profile. Keep the id — `concreteTarget` would turn a
            // window without a known tab into `.windowIndex(<position>)`.
            if case .windowID(let windowID, _, _) = target {
                guard let tab = resolved.anchorTabIndex else { return .windowID(windowID) }
                return .resolvedTab(windowID: windowID, tabInWindow: tab, rematch: nil, profile: profile)
            }
            return concreteTarget(from: resolved, original: target, profile: profile)
        }
        switch target {
        case .frontWindow, .windowIndex, .windowTab, .resolvedTab, .anchoredCurrentTab, .windowID:
            return target
        case .urlMatch, .documentIndex:
            let resolved = try await resolveNativeTarget(
                from: target,
                firstMatch: firstMatch,
                warnWriter: warnWriter,
                profile: profile
            )
            return concreteTarget(from: resolved, original: target, profile: profile)
        }
    }

    /// `resolveToConcreteTarget`, with the address the tab of a URL target showed when it was resolved: what a later
    /// use of the position is checked against (#241). `nil` for every other target.
    static func resolveWithAddress(
        _ target: TargetDocument, firstMatch: Bool, warnWriter: ((String) -> Void)?, profile: String?
    ) async throws -> (target: TargetDocument, address: String?) {
        guard case .urlMatch = target else {
            return (try await resolveToConcreteTarget(target, firstMatch: firstMatch, warnWriter: warnWriter, profile: profile), nil)
        }
        let resolved = try await resolveNativeTarget(from: target, firstMatch: firstMatch, warnWriter: warnWriter, profile: profile)
        return (concreteTarget(from: resolved, original: target, profile: profile), resolved.address)
    }

    /// Pure collapse of a `ResolvedWindowTarget` into a concrete
    /// `TargetDocument`. Prefers the identity-anchored `.resolvedTab`
    /// (#79) — stable window id + concrete tab, carrying the original
    /// URL matcher (for per-round-trip guards and bounded re-resolve)
    /// and the resolve-time profile filter (so the retry stays within
    /// the same profile) — and degrades to the pre-#79 positional forms
    /// when the enumeration didn't yield an id (`missing value`) or no
    /// concrete tab is known (window-level target).
    static func concreteTarget(
        from resolved: ResolvedWindowTarget,
        original: TargetDocument,
        profile: String? = nil
    ) -> TargetDocument {
        if let windowID = resolved.windowID,
           let tab = resolved.anchorTabIndex ?? resolved.tabIndexInWindow {
            let rematch: UrlMatcher?
            if case .urlMatch(let matcher) = original {
                rematch = matcher
            } else {
                rematch = nil
            }
            return .resolvedTab(windowID: windowID, tabInWindow: tab, rematch: rematch, profile: profile)
        }
        if let tab = resolved.tabIndexInWindow {
            return .windowTab(window: resolved.windowIndex, tabInWindow: tab)
        }
        // #351 / #305: a window-level resolution keeps the id it read, so no
        // later Apple event looks a position up again. A record without one (Safari answered `missing value`,
        // or a window with no tabs whose id could not be read) falls back to the position.
        if let windowID = resolved.windowID {
            return .windowID(windowID)
        }
        return .windowIndex(resolved.windowIndex)
    }

    /// The URL of the target tab, and whether the name of its window begins as the name of a window of a named profile
    /// does (#243). One script reads both, so the name is that of the window the URL came from, whatever becomes of the
    /// order of the windows. A page title can look the same, and the default profile can have a prefix too, so the
    /// second part can carry a warning and nothing more. It is false when the name cannot be read.
    static func getCurrentURLAndProfilePrefix(
        target: TargetDocument, firstMatch: Bool, warnWriter: ((String) -> Void)?
    ) async throws -> (url: String, profilePrefix: Bool) {
        let script = try await resolveScriptTarget(target, firstMatch: firstMatch, warnWriter: warnWriter)
        let window: String
        switch script.key {
        case .id(let id): window = "window id \(id)"
        case .index(let index): window = "window \(index)"
        case .front: window = "window 1"
        }
        let answer = try await runTargetedAppleScript("""
            tell application "Safari"
                set _url to URL of \(script.reference)
                if _url is missing value then set _url to ""
                set _name to ""
                try
                    set _name to name of \(window)
                    if _name is missing value then set _name to ""
                end try
                return "u" & _url & linefeed & _name
            end tell
            """, target: target)
        // A URL holds no line feed: the parser takes it out. The `u` keeps the place of an empty address: an answer that
        // comes through the daemon has no white space at its ends.
        let parts = answer.dropFirst().split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
        return (parts[0], parts.count == 2 && UrlMatcher.parseProfile(fromWindowName: parts[1]).profile != nil)
    }

    // MARK: - Positional target anchoring (#180)

    /// The two facts a positional target needs to become identity-anchored:
    /// the window's stable AppleScript id and the index of its current tab.
    /// Read in ONE round-trip by `readWindowAnchor` (`windowAnchorScript`).
    struct WindowAnchor: Sendable, Equatable {
        let windowID: Int
        let currentTabIndex: Int
    }

    /// AppleScript returning `id GS current-tab-index` for window `index`.
    /// Deliberately not an enumeration — no tab URLs, no names, no repeat.
    /// A 0-tab window raises on `current tab` (-1728); that error is the
    /// "no anchor" signal and the caller keeps the positional target so the
    /// #87 / #97 error paths stay byte-identical (see `anchoredTarget`).
    static func windowAnchorScript(index: Int) -> String {
        windowAnchorScript(idExpression: "id of window \(index)")
    }

    /// Same round-trip addressed by the stable window id (#180 verify R1):
    /// used after a `--profile` enumeration, where re-reading by z-order
    /// index could land on a window that moved in between — possibly another
    /// profile's.
    static func windowAnchorScript(windowID: Int) -> String {
        windowAnchorScript(idExpression: "\(windowID)")
    }

    /// Verify R2: `_id` is read once and the current-tab read goes through
    /// `window id _id`. Reading both through `window N` would look the window
    /// up by z-order twice, and a window raised in between would pair one
    /// window's id with another window's current tab.
    private static func windowAnchorScript(idExpression: String) -> String {
        """
        tell application "Safari"
            set GS to (character id 29)
            set _id to \(idExpression)
            return (_id as text) & GS & ((index of current tab of window id _id) as text)
        end tell
        """
    }

    /// Parse `windowAnchorScript` output. Exactly two positive integers
    /// separated by GS; anything else (empty, one field, zero / negative,
    /// extra fields) is `nil` — a malformed anchor must degrade to the
    /// positional target, never anchor to window id 0 / tab 0.
    static func parseWindowAnchor(_ raw: String) -> WindowAnchor? {
        let parts = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .components(separatedBy: "\u{1D}")
        guard parts.count == 2,
              let id = Int(parts[0]), let tab = Int(parts[1]),
              id > 0, tab > 0 else { return nil }
        return WindowAnchor(windowID: id, currentTabIndex: tab)
    }

    /// One AppleScript round-trip; `nil` on any failure (no such window,
    /// 0-tab window, timeout). Same budget shape as `readWindowID`.
    static func readWindowAnchor(index: Int) async -> WindowAnchor? {
        guard index > 0,
              let raw = try? await runAppleScript(windowAnchorScript(index: index), timeout: 2)
        else { return nil }
        return parseWindowAnchor(raw)
    }

    static func readWindowAnchor(windowID: Int) async -> WindowAnchor? {
        guard windowID > 0,
              let raw = try? await runAppleScript(windowAnchorScript(windowID: windowID), timeout: 2),
              let anchor = parseWindowAnchor(raw), anchor.windowID == windowID
        else { return nil }
        return anchor
    }

    // MARK: - Cheap anchor for `--window N --tab-in-window M` (#255)

    /// The two facts `--window N --tab-in-window M` needs to become identity-anchored:
    /// the window's stable id and how many tabs it has (so "tab M exists" is known).
    struct TabAnchor: Sendable, Equatable {
        let windowID: Int
        let tabCount: Int
    }

    /// AppleScript returning `id GS tab-count` for window `index`. The id is read once and the
    /// count goes through `window id _id`, for the reason `windowAnchorScript` gives (#180 R2).
    /// Deliberately not an enumeration: no tab URLs, no names, no repeat.
    static func tabAnchorScript(windowIndex: Int) -> String {
        """
        tell application "Safari"
            set GS to (character id 29)
            set _id to id of window \(windowIndex)
            return (_id as text) & GS & ((count of tabs of window id _id) as text)
        end tell
        """
    }

    /// #352: the same read for `--window-id W --tab-in-window T`, by the id.
    static func tabAnchorScript(windowID: Int) -> String {
        """
        tell application "Safari"
            set GS to (character id 29)
            set _id to \(windowID)
            return (_id as text) & GS & ((count of tabs of window id _id) as text)
        end tell
        """
    }

    /// Exactly two positive integers separated by GS; anything else is `nil`.
    static func parseTabAnchor(_ raw: String) -> TabAnchor? {
        let parts = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .components(separatedBy: "\u{1D}")
        guard parts.count == 2,
              let id = Int(parts[0]), let count = Int(parts[1]),
              id > 0, count > 0 else { return nil }
        return TabAnchor(windowID: id, tabCount: count)
    }

    /// One round trip; `nil` on any failure (no such window, 0-tab window, timeout). Same
    /// budget shape as `readWindowAnchor`.
    static func readTabAnchor(windowIndex: Int) async -> TabAnchor? {
        guard windowIndex > 0,
              let raw = try? await runAppleScript(tabAnchorScript(windowIndex: windowIndex), timeout: 2)
        else { return nil }
        return parseTabAnchor(raw)
    }

    static func readTabAnchor(windowID: Int) async -> TabAnchor? {
        guard windowID > 0,
              let raw = try? await runAppleScript(tabAnchorScript(windowID: windowID), timeout: 2),
              let anchor = parseTabAnchor(raw), anchor.windowID == windowID
        else { return nil }
        return anchor
    }

    /// Pure: the identity-anchored target for tab `tab` of the window `anchor` describes, or `nil`
    /// when the tab is outside the window or there is no anchor. `nil` means "enumerate", because
    /// only the enumeration can word the not-found error (#87 / #97) the way it always has.
    static func anchoredWindowTab(tab: Int, anchor: TabAnchor?, profile: String?) -> TargetDocument? {
        guard let anchor, tab >= 1, tab <= anchor.tabCount else { return nil }
        return .resolvedTab(windowID: anchor.windowID, tabInWindow: tab, rematch: nil, profile: profile)
    }

    /// Pure: map a positional window-level target onto `.anchoredCurrentTab`
    /// given its window ID and current tab index. This is not stable tab identity. `nil` anchor → target unchanged.
    /// `.windowTab` is NOT anchored here — the anchor only knows the window's
    /// *current* tab, not tab M; that case collapses through the enumeration
    /// path in `resolveToAnchoredTarget`. Already-concrete / matcher targets
    /// pass through untouched.
    static func anchoredTarget(
        _ target: TargetDocument,
        anchor: WindowAnchor?,
        profile: String?
    ) -> TargetDocument {
        switch target {
        case .frontWindow, .windowIndex:
            guard let anchor else { return target }
            return .anchoredCurrentTab(windowID: anchor.windowID, tabInWindow: anchor.currentTabIndex,
                                       profile: profile)
        case .windowTab, .urlMatch, .documentIndex, .resolvedTab, .anchoredCurrentTab, .windowID:
            return target
        }
    }

    /// `resolveToConcreteTarget` for commands that issue MANY bridge calls
    /// per invocation (#180: `js` ran up to six `doJavaScript` round-trips; since
    /// #255 its default path needs one, and `--large` / `--output` still several).
    ///
    /// `resolveToConcreteTarget` only collapses `.urlMatch` / `.documentIndex`
    /// into `.resolvedTab`; it returns `.frontWindow` / `.windowIndex` /
    /// `.windowTab` unchanged ("already concrete"). But only `.resolvedTab`
    /// and `.anchoredCurrentTab` take the no-enumeration shortcut in
    /// `resolveScriptTarget`; unresolved positional cases resolve per call, which for `.windowTab` is
    /// a full window/tab enumeration (six per `js` command with ~100 tabs
    /// ≈ 20 s, #180). This wrapper spends at most ONE extra round-trip at the
    /// command boundary so later calls can reuse the window ID and tab position:
    ///
    /// - `.windowTab` → one enumeration, collapsed by `concreteTarget`
    ///   (stays positional only for a record without a window id, `missing value`);
    /// - `.frontWindow` / `.windowIndex` → `readWindowAnchor` (id + current
    ///   tab in one script); no anchor (0-tab window, no window, timeout)
    ///   → unchanged, so the existing error paths are byte-identical.
    ///
    /// Kept separate from `resolveToConcreteTarget` on purpose: that one does not
    /// read the current tab; callers of `TargetOptions.resolveProfileScoped` hand
    /// its results to bridge calls that take no `profile:`.
    static func resolveToAnchoredTarget(
        _ target: TargetDocument,
        firstMatch: Bool = false,
        warnWriter: ((String) -> Void)? = nil,
        profile: String? = nil
    ) async throws -> TargetDocument {
        // `--profile` + window-level target: resolve once through the profile
        // filter, then anchor by the resolved window's stable id. Going through
        // `resolveToConcreteTarget` would collapse to `.windowIndex(i)` and the
        // anchor would re-read by z-order index — a second round-trip in which
        // the index can come to name a different window, possibly another
        // profile's (#180 verify R1).
        if let profile, !profile.isEmpty {
            switch target {
            case .frontWindow, .windowIndex:
                let resolved = try await resolveNativeTarget(
                    from: target, firstMatch: firstMatch, warnWriter: warnWriter, profile: profile)
                if let id = resolved.windowID, let anchor = await readWindowAnchor(windowID: id) {
                    return .anchoredCurrentTab(windowID: id, tabInWindow: anchor.currentTabIndex,
                                               profile: profile)
                }
                return concreteTarget(from: resolved, original: target, profile: profile)
            case .windowID(let windowID, nil, let pinnedFrom):
                // #352: the enumeration checks that window id W belongs to the
                // profile; the anchor is then read by that same id. No anchor
                // fails closed — there is no position to fall back to.
                _ = try await resolveNativeTarget(
                    from: target, firstMatch: firstMatch, warnWriter: warnWriter, profile: profile)
                guard let anchor = await readWindowAnchor(windowID: windowID) else {
                    throw currentTabNotRead(ofWindowID: windowID, pinnedFrom: pinnedFrom, profile: profile)
                }
                return .anchoredCurrentTab(windowID: windowID, tabInWindow: anchor.currentTabIndex,
                                           profile: profile)
            default:
                // `--window-id W --tab-in-window T`, with or without the record of the N it was read from, is
                // checked against the profile by the one enumeration `resolveToConcreteTarget` makes below.
                // Its skip needs a check made in this process, which `js`, `wait` and `save-pdf` never have:
                // they anchor instead of pinning (#354).
                break
            }
        }
        let concrete = try await resolveToConcreteTarget(
            target, firstMatch: firstMatch, warnWriter: warnWriter, profile: profile)
        switch concrete {
        case .resolvedTab, .anchoredCurrentTab, .urlMatch, .documentIndex:
            return concrete
        case .windowTab(let window, let tab):
            // With a profile the lookup above found the tab among that profile's windows, and Safari gave no id for
            // its window. The number is Safari's own now: looked up within the profile once more, it is counted a
            // second time and names another window (#482).
            guard (profile ?? "").isEmpty else { return concrete }
            // #255: one small read (window id + tab count) anchors the target. `JSCommandRoundTripTests` pins it.
            if let anchored = anchoredWindowTab(
                tab: tab, anchor: await readTabAnchor(windowIndex: window), profile: profile) {
                return anchored
            }
            let resolved = try await resolveNativeTarget(
                from: concrete, firstMatch: firstMatch, warnWriter: warnWriter, profile: profile)
            return concreteTarget(from: resolved, original: concrete, profile: profile)
        case .frontWindow:
            return anchoredTarget(concrete, anchor: await readWindowAnchor(index: 1), profile: profile)
        case .windowIndex(let n):
            return anchoredTarget(concrete, anchor: await readWindowAnchor(index: n), profile: profile)
        case .windowID(let windowID, let tab, let pinnedFrom):
            // #352: `--window-id W` names no position, so there is no
            // positional target to fall back to: no anchor (no such window,
            // a window with no tabs, a timeout) fails closed here, before any
            // JavaScript is sent. #354 verify F4: an id an `exec --window N`
            // step received names that N in the pattern.
            if let tab {
                // Checked here, before any JavaScript: a later loss really is
                // "changed mid-command" (`JSCommand.anchoredFailure`).
                guard let anchor = await readTabAnchor(windowID: windowID), tab <= anchor.tabCount else {
                    throw SafariBrowserError.documentNotFound(
                        pattern: windowIDDescription(windowID, tab: tab, pinnedFrom: pinnedFrom),
                        availableDocuments: [
                            "(window id \(windowID) has no tab \(tab): no such window or tab, or Safari did not answer)",
                        ])
                }
                return .resolvedTab(windowID: windowID, tabInWindow: tab, rematch: nil, profile: profile)
            }
            guard let anchor = await readWindowAnchor(windowID: windowID) else {
                throw currentTabNotRead(ofWindowID: windowID, pinnedFrom: pinnedFrom, profile: nil)
            }
            return .anchoredCurrentTab(windowID: windowID, tabInWindow: anchor.currentTabIndex,
                                       profile: profile)
        }
    }

    /// The error for a window id whose current tab could not be read. With a profile the window was found among those of
    /// the profile before. #354 verify F4: an id that an `exec --window N` step received names that N.
    static func currentTabNotRead(ofWindowID windowID: Int, pinnedFrom: TargetDocument.PinnedFrom?, profile: String?) -> SafariBrowserError {
        let name = windowIDDescription(windowID, tab: nil, pinnedFrom: pinnedFrom), found = !(profile ?? "").isEmpty
        return .documentNotFound(
            pattern: name + (found ? " (profile: \"\(profile!)\")" : ""),
            availableDocuments: [
                "(could not read the current tab of window id \(windowID): \(found ? "" : "no such window, ")no tabs, "
                    + "or Safari did not answer; run `safari-browser documents --json` for window ids)",
            ])
    }

    // MARK: - Focus-existing (Group 8: open default)

    /// A tab whose URL is the one `open` was given.
    struct TabMatch: Sendable, Equatable {
        let window: Int
        let windowID: Int?
        let tabInWindow: Int
        let isCurrent: Bool
        /// Whether a new tab would be made in this same window: the front window, or that of the profile.
        let wouldGetTheNewTab: Bool
    }

    /// Pure helper: the tabs whose URL exactly matches `url`, one for each window: its current tab when that is one,
    /// else the first. Exact match (not substring) so `open` does not focus unrelated pages that share a prefix.
    static func findExactMatches(url: String, in windows: [WindowInfo], profile: String? = nil) -> [TabMatch] {
        let searched = windows.filter { profile == nil || $0.profile == profile }
        let front = profile == nil ? 1 : searched.first?.windowIndex
        return searched.compactMap { window in
            let tabs = window.tabs.filter { $0.url == url }
            guard let tab = tabs.first(where: \.isCurrent) ?? tabs.first else { return nil }
            return TabMatch(window: window.windowIndex, windowID: window.windowID, tabInWindow: tab.tabIndex,
                            isCurrent: tab.isCurrent, wouldGetTheNewTab: window.windowIndex == front)
        }
    }

    /// The first of them, in the order of the windows.
    static func findExactMatch(url: String, in windows: [WindowInfo], profile: String? = nil) -> TabMatch? {
        findExactMatches(url: url, in: windows, profile: profile).first
    }

    /// Async wrapper: enumerate Safari windows and search for an exact
    /// URL match. Used by `open` default dispatch (focus-existing) to
    /// decide between revealing the existing tab and opening a new one.
    /// With `profile` (#360) only that profile's windows are searched.
    ///
    /// A match that is not in another Space comes first. When all of them are, the answer is `crossSpaceNewTab`, for a
    /// new tab in a window that is here. When the window that would get it is in another Space as well, the first match
    /// is made current where it is: a new tab would not be here either, and only be a second one.
    ///
    /// `notKnown` is the window that is raised, or gets the new tab, although it could not be told whether it is in this
    /// Space (#473).
    static func findExactMatchingTab(url: String, profile: String? = nil) async throws -> (match: TabMatch, action: FocusAction, notKnown: Int?)? {
        let windows = try await listAllWindows()
        let matches = findExactMatches(url: url, in: windows, profile: profile)
        guard let first = matches.first else { return nil }
        let shown = shownSpaces()
        /// nil when it is not known; such a window counts as being here.
        func isElsewhere(_ window: Int, _ id: Int?) -> Bool? {
            guard let shown, let spaces = windowSpaces(window, id) else { return nil }
            return spaces.isDisjoint(with: shown)
        }
        var elsewhere: Bool? = true, match = first
        for candidate in matches where elsewhere == true {
            elsewhere = isElsewhere(candidate.window, candidate.windowID)
            if elsewhere != true { match = candidate }
        }
        // Also for the front window, which `selectFocusAction` decides without a look at its Space.
        if elsewhere == true {
            // The window that `newTabWindow` of `open` names: the front one, or that of the profile.
            let getsTheTab = windows.first { profile == nil || $0.profile == profile }
            let isThere = match.wouldGetTheNewTab ? true : getsTheTab.flatMap { isElsewhere($0.windowIndex, $0.windowID) }
            if isThere == true { return (match, .crossSpaceTabSwitch, nil) }
            let action = selectFocusAction(targetWindow: match.window, targetIsCurrent: match.isCurrent, isInAnotherSpace: true)
            return (match, action, isThere == nil ? getsTheTab?.windowIndex : nil)
        }
        let action = selectFocusAction(targetWindow: match.window, targetIsCurrent: match.isCurrent)
        return (match, action, elsewhere == nil && action == .sameSpaceRaise ? match.window : nil)
    }

    /// One of four spatial-gradient outcomes for `open` focus-existing
    /// per the `human-emulation` principle and `non-interference` spec
    /// spatial-gradient requirement. The mapping:
    ///
    /// | Action | Spatial relationship | Interference class |
    /// |---|---|---|
    /// | `noop` | Target is the front tab of the front window | non-interfering |
    /// | `sameWindowTabSwitch` | Target is a background tab of the front window | passively interfering (no warning) |
    /// | `sameSpaceRaise` | Target is in a different window on the current Space, or its Space is not known | passively interfering (stderr warning) |
    /// | `crossSpaceNewTab` | Target is on a different macOS Space | non-interfering (new tab in the front window) |
    ///
    /// | `crossSpaceTabSwitch` | The same, and the window the new tab would go to is not in this Space either | passively interfering (stderr note, not raised) |
    ///
    /// `selectFocusAction` does not choose the last one; `findExactMatchingTab` does (#360).
    enum FocusAction: Sendable, Equatable {
        case noop
        case sameWindowTabSwitch
        case sameSpaceRaise
        case crossSpaceNewTab
        case crossSpaceTabSwitch
    }

    /// Pure policy function for the spatial-interference gradient.
    /// Decides which of the four `FocusAction` cases applies given the
    /// target tab's position (window + isCurrent) and Space context.
    ///
    /// - Parameters:
    ///   - targetWindow: AppleScript window index of the matching tab (1-indexed).
    ///   - targetIsCurrent: whether the match is its window's current tab.
    ///   - frontWindowIndex: AppleScript's current front window index
    ///     (typically `1`, but parameterized so tests can exercise edge cases).
    ///   - isInAnotherSpace: whether the target's window is known to be in a Space that no display shows. One whose
    ///     Space cannot be read is taken for a window in this Space, which is what `open` did before it looked at Spaces.
    static func selectFocusAction(
        targetWindow: Int,
        targetIsCurrent: Bool,
        frontWindowIndex: Int = 1,
        isInAnotherSpace: Bool = false
    ) -> FocusAction {
        if targetWindow == frontWindowIndex && targetIsCurrent {
            return .noop
        }
        if targetWindow == frontWindowIndex {
            return .sameWindowTabSwitch
        }
        return isInAnotherSpace ? .crossSpaceNewTab : .sameSpaceRaise
    }

    // MARK: - Space detection (Group 9; `WindowSpaces`)

    /// Best-effort: map AppleScript `window N` to its CGWindowID via
    /// the AX bridge. Requires Accessibility permission. Returns `nil`
    /// when permission is unavailable, when Safari is not running, or
    /// when the index is out of range for the AX window list.
    ///
    /// Without it the Spaces of the window are not known, and the policy takes the window for one in this Space (Layer 3).
    static func spaces(ofWindowAt windowIndex: Int) -> Set<UInt64>? {
        guard AXIsProcessTrusted() else { return nil }
        guard let safari = NSWorkspace.shared.runningApplications
            .first(where: { $0.bundleIdentifier == "com.apple.Safari" })
        else { return nil }
        let axApp = AXUIElementCreateApplication(safari.processIdentifier)
        AXUIElementSetMessagingTimeout(axApp, 2.0)
        var windowsRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(axApp, kAXWindowsAttribute as CFString, &windowsRef) == .success,
              let axWindows = windowsRef as? [AXUIElement],
              windowIndex >= 1, windowIndex <= axWindows.count
        else { return nil }
        var cgID: CGWindowID = 0
        guard _AXUIElementGetWindow(axWindows[windowIndex - 1], &cgID) == .success, cgID != 0 else {
            return nil
        }
        return WindowSpaces.of(cgID)
    }

    /// The Spaces that the person looks at. A test seam: a person who changes one during a test run changes no result (#550).
    @TaskLocal static var shownSpaces: @Sendable () -> Set<UInt64>? = { WindowSpaces.shown() }

    /// The Spaces of a window by its id, or by its position when the listing gave none. A test seam too.
    @TaskLocal static var windowSpaces: @Sendable (_ position: Int, _ id: Int?) -> Set<UInt64>? = { position, id in
        spaces(ofWindow: id, at: position)
    }

    /// A window that has an id is asked for by that alone, also when the window server knows no Space of it: at its
    /// position there can be another window.
    static func spaces(ofWindow id: Int?, at position: Int, byID: (CGWindowID) -> Set<UInt64>? = { WindowSpaces.of($0) },
                       byPosition: (Int) -> Set<UInt64>? = { spaces(ofWindowAt: $0) }) -> Set<UInt64>? {
        guard let id else { return byPosition(position) }
        return CGWindowID(exactly: id).flatMap(byID)
    }

    /// Runs `focusExistingScript` for the tab that shows `url` (spatial gradient Layers 2 and 3). The window is named by
    /// its id, or by its position when the listing gave none. A tab that shows another address by now ends in
    /// `targetChangedBeforeActing`, and a window or a tab that is gone in `documentNotFound` (#353): nothing is
    /// switched or raised then, and no new tab is opened. The error for one that is gone lists the pages of `profile` only.
    private static func reveal(_ match: TabMatch, url: String, raise: Bool, profile: String?) async throws {
        let window: ActingWindow
        let target: TargetDocument
        if let id = match.windowID, id > 0 {
            window = .id(id)
            target = .resolvedTab(windowID: id, tabInWindow: match.tabInWindow, rematch: .exact(url), profile: profile)
        } else {
            window = .position(match.window)
            target = .windowTab(window: match.window, tabInWindow: match.tabInWindow)
        }
        let script = focusExistingScript(window: window, tab: match.tabInWindow, url: url, raise: raise)
        try await translatingWindowLevelMarkers(target: target, profile: profile) {
            _ = try await runTargetedAppleScript(script, target: target, profile: profile, windowLevel: true)
        }
    }

    /// `open` without `--foreground` found the page (#494): a tab of a window that is not in front becomes the current
    /// one there, and the window stays where it is. In the front window nothing is switched. What it did is one line.
    static func useExistingTab(_ match: TabMatch, url: String, profile: String? = nil) async throws -> String {
        if match.isCurrent { return "note: the page is open already, in the current tab of window \(match.window).\n" }
        guard match.window != 1 else {
            return "note: the page is open already, in tab \(match.tabInWindow) of the front window. The window was not switched to it; --foreground does that, and an agent should ask the person first.\n"
        }
        try await reveal(match, url: url, raise: false, profile: profile)
        return "note: the page is open already, in window \(match.window). Its tab is the current one there now, and the window was not raised; --foreground does that, and an agent should ask the person first.\n"
    }

    /// Focus an existing tab by executing the action that
    /// `findExactMatchingTab` chose from the spatial-interference
    /// gradient (Layers 1–4):
    /// - `.noop`: the tab is shown already; bring Safari forward, which another app can cover.
    /// - `.sameWindowTabSwitch`: switch to the tab, by the window's id when there is one, and bring Safari forward.
    /// - `.sameSpaceRaise`: switch to the tab, then raise its window (raising
    ///   renumbers the windows); emits a stderr warning via `warnWriter`.
    /// - `.crossSpaceTabSwitch`: switch to the tab where it is, unless it is the
    ///   current one already, without raising
    ///   its window or Safari; emits a stderr note.
    /// - `.crossSpaceNewTab`: open a new tab in the window `newTabWindow`
    ///   gives: the front window, or the front one of the profile when
    ///   `--profile` was given; emits a stderr note.
    ///
    /// Answers which tab it was, when its window has an id.
    ///
    /// `url` is the address the match was found by. The script compares the tab with it before it changes anything
    /// (`reveal`), and `.crossSpaceNewTab` opens it.
    @discardableResult
    static func focusExistingTab(
        _ match: TabMatch,
        action: FocusAction,
        url: String,
        profile: String? = nil,
        newTabWindow: () async throws -> NewTabWindow = { .front },
        warnWriter: ((String) -> Void)? = nil
    ) async throws -> TabPlace? {
        switch action {
        case .noop, .sameWindowTabSwitch:
            try await reveal(match, url: url, raise: true, profile: profile)
        case .sameSpaceRaise:
            try await reveal(match, url: url, raise: true, profile: profile)
            warnWriter?("warning: open --focus-existing raised window \(match.window) to front (the matching tab lives in a background window).\n")
        case .crossSpaceTabSwitch:
            if !match.isCurrent {
                try await reveal(match, url: url, raise: false, profile: profile)
            }
            warnWriter?("note: open --focus-existing found the page in window \(match.window), in a different macOS Space — its tab is the current one there, and the window was not raised.\n")
        case .crossSpaceNewTab:
            warnWriter?("note: open --focus-existing found a match in a different macOS Space — leaving that tab undisturbed and opening a new tab in the front window\(profile == nil ? "" : " of the profile").\n")
            return try await openURLInNewTab(url, window: newTabWindow(), foreground: true)
        }
        return match.windowID.map { .init(window: $0, tab: match.tabInWindow) }
    }

    /// How many tabs the front window has, for a command without a target that found no page: `0` without a window,
    /// `1` and the number otherwise.
    static let frontTabCountScript = """
        tell application "Safari"
            if (count of windows) is 0 then return "0"
            return "1 " & (count of tabs of window 1)
        end tell
        """

    /// The error that says what is missing in front; nil when a tab is there or Safari does not say (#484). Asked for a
    /// message, so it is not owed to the page, also when a clean-up fails.
    static func noTabInFront() async throws -> SafariBrowserError? {
        let answer = try? await DaemonRequestContext.$isCleaningUp.withValue(false) { try await runAppleScript(frontTabCountScript, timeout: 2) }
        try Task.checkCancellation()
        switch answer?.trimmingCharacters(in: .whitespacesAndNewlines) {
        case "0": return .noTabInFront(windowIsOpen: false)
        case "1 0": return .noTabInFront(windowIsOpen: true)
        default: return nil
        }
    }

    /// For a command that works on the front window by its position (`pdf`, the file dialog of `upload`): asked before it
    /// announces or does anything. `named` is whether a target was given.
    static func requireTabInFront(named: Bool) async throws {
        if !named, let missing = try await noTabInFront() { throw missing }
    }

    /// What else is said of a dialog after a timeout, once the window itself was looked at (`after`).
    private static func sayMoreOfDialogs(
        _ key: BlockingDialogGate.WindowKey, after: BlockingDialogState, looksAtOtherWindows: Bool = true, warnWriter: ((String) -> Void)? = nil
    ) {
        let gate = BlockingDialogGate.shared
        if gate.dialogCannotBeRuledOutForLackOfAccessibility(after: after) {
            emitDiagnosticLine(BlockingDialogWarning.possibleDialogLine(windowKey: key), warnWriter: warnWriter)
        } else if looksAtOtherWindows, let line = gate.otherWindowLine(than: key, after: after) {
            emitDiagnosticLine(line, warnWriter: warnWriter)
        }
    }

    /// `upload --native` clicks a file field, which can itself open a dialog. The one that is seen after its time ran out
    /// can be the one that was asked for: it gets a line of its own, also when the command named one before, and the error
    /// stays the timeout (#548).
    static func nameDialogAfterNativeUpload(windowID: Int) {
        let key = BlockingDialogGate.WindowKey.id(windowID)
        sayMoreOfDialogs(key, after: BlockingDialogGate.shared.check(key, forceRefresh: true, namesItAgain: true))
    }

    /// Run an AppleScript against a target document, translating "not found"
    /// errors from `.urlContains` / `.windowIndex` / `.documentIndex` into
    /// the user-friendly `documentNotFound` error that lists all available
    /// Safari documents. Without this wrapper, the user would see a raw
    /// AppleScript error whose text ends in its error number (-1719 / -1728).
    static func runTargetedAppleScript(
        _ script: String,
        target: TargetDocument,
        timeout: TimeInterval = SafariBridge.defaultProcessTimeout,
        dialogKey: BlockingDialogGate.WindowKey? = nil,
        dialogReplacesTimeout: Bool = true,
        looksAtOtherWindows: Bool = true,
        diagnosticTarget: BackgroundTabDiagnosticTarget? = nil,
        warnWriter: ((String) -> Void)? = nil,
        profile: String? = nil,
        sourceForm: Bool = false,
        windowLevel: Bool = false
    ) async throws -> String {
        func explainTimeout(refusing: Bool) throws {
            guard let key = dialogKey else { return }
            let gate = BlockingDialogGate.shared
            let after = gate.check(key, forceRefresh: true)
            if refusing { try gate.throwIfBlocked(key) }
            sayMoreOfDialogs(key, after: after, looksAtOtherWindows: looksAtOtherWindows, warnWriter: warnWriter)
        }
        do {
            // #353 + #363: a script that answers a list is read in AppleScript source form; its
            // misses are worded like those of any other targeted script.
            if sourceForm {
                return try await runAppleScriptSourceForm(script, timeout: timeout, warnWriter: warnWriter)
            }
            return try await runAppleScript(script, timeout: timeout)
        } catch let error as DaemonClient.Error where error.isTimeout {
            // The error stays: it says that the script may have run in the daemon.
            try explainTimeout(refusing: false)
            throw error
        } catch let error as SafariBrowserError {
            if case .processTimedOut = error {
                try explainTimeout(refusing: dialogReplacesTimeout)
                await emitBackgroundTabHint(for: diagnosticTarget, after: .timeout, warnWriter: warnWriter)
            }
            // Only translate when the error is "document not found" from a
            // non-default target: AppleScript error -1719 (invalid index) or
            // -1728 (object not found). The trailing code, not the localized
            // message, decides (#218): `osascript` always ends its text with
            // it, the daemon runner when NSAppleScript supplies a number.
            if case .frontWindow = target {
                // Default target: propagate as-is (backward compat), except where nothing is there to read (#484).
                // With a profile it is that profile's window, not the front one. -10006: what a `set` of `open` answers.
                if profile == nil, case .appleScriptFailed(let message) = error, isObjectNotFound(message) || message.hasSuffix("(-10006)"),
                   let missing = try await noTabInFront() { throw missing }
                throw error
            }
            if case .anchoredCurrentTab = target {
                // #180 verify R2: the anchored default / `--window N` target.
                // Propagate as-is like `.frontWindow`: the translation below
                // would enumerate every tab of every profile only for
                // `JSCommand.anchoredFailure` to discard the listing.
                throw error
            }
            if case .appleScriptFailed(let msg) = error, isObjectNotFound(msg), listsTabsOnMiss {
                throw try await notFoundError(for: target, profile: profile, windowLevel: windowLevel)
            }
            throw error
        }
    }

    /// What a targeted script's "object not found" (-1719 / -1728) becomes: `documentNotFound`, worded and
    /// listed for the kind of target. Shared by `runTargetedAppleScript` and by the window-level scripts that
    /// `osascript` runs directly and that announce a missing window themselves (#353).
    ///
    /// `windowLevel` is true for the window-level commands only (`close`, `pdf`, `screenshot`, native `upload`,
    /// `open`'s reveal). It decides one thing: whether a miss on a window id that was typed, or that a
    /// `--profile` resolution produced, lists that profile's windows. Every other command keeps the one note
    /// it gave before #353 (document-targeting, "Document not found surfaces discoverable error", item 2).
    static func notFoundError(
        for target: TargetDocument, profile: String?, windowLevel: Bool = false
    ) async throws -> SafariBrowserError {
        if case .windowID(let windowID, let tab, let pinnedFrom) = target {
            guard let pinnedFrom else {
                // #353 verify r1: under `--profile` a miss on a window id lists that profile's windows, as the
                // same miss does when the id is resolved (`checkWindowID`). Without it, `close --profile P`
                // lost the listing it had before the window-level commands named windows by id.
                // verify r2: only for those commands; `get url --window-id W --profile P` is not one.
                if windowLevel, let scope = profile, !scope.isEmpty {
                    return try await windowIDMiss(windowID: windowID, tab: tab, profile: scope)
                }
                return SafariBrowserError.documentNotFound(
                    pattern: targetDescription(target),
                    availableDocuments: [windowIDMissNote(pinnedFrom: nil, tabs: true)])
            }
            return try await DaemonRequestContext.$isCleaningUp.withValue(false) {
                try await pinnedWindowMiss(windowID: windowID, tab: tab, pinnedFrom: pinnedFrom, profile: profile)
            }
        }
        // #362: an enumeration that failed says so. An empty list here
        // would read as "nothing is open", a claim nobody checked.
        // #373: the windows are kept beside their tabs (`listAllDocuments` is this
        // enumeration, flattened), to tell a profile with no window from one whose
        // windows have no tabs.
        // #496: when a clean-up finds its tab gone, the list is for the message and not owed to the page.
        let windows: [WindowInfo]
        do {
            windows = try await DaemonRequestContext.$isCleaningUp.withValue(false) { try await listAllWindows() }
        } catch is CancellationError where !DaemonRequestContext.isCleaningUp {
            throw CancellationError()
        } catch let failure {
            return SafariBrowserError.documentNotFound(
                pattern: targetDescription(target),
                availableDocuments: [SafariBrowserError.enumerationFailureNote(failure)])
        }
        var docs = flattenWindowsToDocuments(windows)
        // #352: a target resolved within a profile reports within it. #362 verify r2 A: so does a
        // raw target whose caller resolved it within `profile` and passed the profile separately
        // (`get url`, `get title`, `get source`, `js` on a window, `close`).
        let scope: String?
        if case .resolvedTab(_, _, _, let carried?) = target { scope = carried } else { scope = profile }
        if let scope {
            docs = docs.filter { $0.profile == scope }
            if docs.isEmpty {
                let note = windows.contains(where: { $0.profile == scope })
                    ? noTabNote(profile: scope) : "(no window of profile \"\(scope)\" is open)"
                return SafariBrowserError.documentNotFound(
                    pattern: targetDescription(target), availableDocuments: [note])
            }
        }
        // #72: carry each tab's coordinates, not just its URL — the
        // error's hint tells the reader to retarget with
        // `--window N --tab-in-window M`, which is unusable advice
        // when the listing does not say what N and M are. #362: a
        // listing narrowed by a profile also names each window's id.
        let scoped = scope != nil
        return SafariBrowserError.documentNotFound(
            pattern: targetDescription(target),
            availableDocuments: docs.map {
                "\(entryLabel(window: $0.window, tab: $0.tabInWindow, windowID: $0.windowID, scoped: scoped)): \(URLText.redactURL($0.url))"
            }
        )
    }

    /// Human-readable description of a target for error messages.
    static func targetDescription(_ target: TargetDocument) -> String {
        switch target {
        case .frontWindow: return "document 1 (default)"
        case .windowIndex(let n): return "window \(n)"
        case .urlMatch(let matcher): return matcher.description
        case .documentIndex(let n): return "document \(n)"
        case .windowTab(let w, let t): return "window \(w) tab \(t)"
        case .resolvedTab(let windowID, let tab, let rematch, _):
            let suffix = rematch.map { " (matched: \($0.description))" } ?? ""
            return "window id \(windowID) tab \(tab)\(suffix)"
        case .anchoredCurrentTab(let windowID, let tab, _):
            return "window id \(windowID) tab \(tab) (current tab at command start)"
        case .windowID(let windowID, let tab, let pinnedFrom):
            return windowIDDescription(windowID, tab: tab, pinnedFrom: pinnedFrom)
        }
    }

    /// #354: a window id names itself, or — when `TargetOptions.pinWindowAtStart` read it from
    /// `--window N` — the number the user typed first, so a miss says which of their windows closed:
    /// `window 2 (window id 4711 at command start)`. Built where the error is built, because a daemon
    /// prints the payload, not the rendered message (#227).
    static func windowIDDescription(_ windowID: Int, tab: Int?, pinnedFrom: PinnedFrom?) -> String {
        let tabPart = tab.map { " tab \($0)" } ?? ""
        guard let pinnedFrom else { return "window id \(windowID)\(tabPart)" }
        return "window \(pinnedFrom.window)\(tabPart) (window id \(windowID) at command start)"
    }

    /// #354: the one-line listing of a miss on a window id. For a pinned `--window N` it says the window
    /// read at command start is gone and that no other window takes its place.
    ///
    /// `checked: false` is for the one miss nothing looked into: a step that named `current tab of window id W`
    /// got "object not found", which a window with no tab answers too, and without `--profile` no enumeration
    /// follows. That note names both. The other callers say "is no longer open" because a query that names only
    /// the window (its position, or an enumeration) did not find it.
    static func windowIDMissNote(pinnedFrom: PinnedFrom?, tabs: Bool, checked: Bool = true) -> String {
        guard let pinnedFrom else { return tabs ? "(no such window or tab)" : "(no such window)" }
        let moved = "the command does not move on to the window now in that position)"
        guard checked else {
            return "(the window that was window \(pinnedFrom.window) at command start, or its current tab, could not be found; \(moved)"
        }
        let what = tabs ? "is no longer open or has no such tab" : "is no longer open"
        return "(the window that was window \(pinnedFrom.window) at command start \(what); \(moved)"
    }

    /// What a miss during a command on `window id W` lists under `--profile`, when the id was typed or came
    /// from the profile's own resolution (not from `--window N`, which is `pinnedWindowMiss`). A named tab that
    /// is gone from a window that is still open lists that window's tabs; otherwise the profile's windows, each
    /// by its id with its current tab, the listing `checkWindowID` gives for the same miss at resolution.
    private static func windowIDMiss(windowID: Int, tab: Int?, profile: String) async throws -> SafariBrowserError {
        let pattern = "\(windowIDDescription(windowID, tab: tab, pinnedFrom: nil)) (profile: \"\(profile)\")"
        let windows: [WindowInfo]
        do {
            windows = try await listAllWindows()
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            return .documentNotFound(pattern: pattern, availableDocuments: [SafariBrowserError.enumerationFailureNote(error)])
        }
        if tab != nil, let window = windows.first(where: { $0.windowID == windowID && $0.profile == profile }) {
            // A window with no tab left gets the note of a single-window listing: an empty list would be
            // rendered as "no Safari documents are open".
            guard !window.tabs.isEmpty else {
                return .documentNotFound(pattern: pattern, availableDocuments: [windowWithoutTabsNote])
            }
            return .documentNotFound(pattern: pattern, availableDocuments: window.tabs.map {
                "\(entryLabel(window: window.windowIndex, tab: $0.tabIndex, windowID: window.windowID, scoped: true)): \(URLText.redactURL($0.url))"
            })
        }
        let scoped = windows.filter { $0.profile == profile }
        guard !scoped.isEmpty else {
            return .documentNotFound(pattern: pattern, availableDocuments: ["(no window of profile \"\(profile)\" is open)"])
        }
        return .documentNotFound(pattern: pattern, availableDocuments: windowIDCandidateEntries(scoped))
    }

    /// One line per window for a `--window-id` miss under `--profile`: the window by its id (or Safari's number
    /// marked `(no window id)`) and its current tab. #362 verify F8: the same spelling as `entryLabel`, which
    /// `listingWindowIDs` recognises.
    static func windowIDCandidateEntries(_ candidates: [WindowInfo]) -> [String] {
        candidates.map { w -> String in
            let id = w.windowID.map { "window id \($0)" } ?? "window \(w.windowIndex) (no window id)"
            // #355: a window read while a tab opened has tabs but none current.
            let cur = w.tabs.first(where: { $0.isCurrent }).map { URLText.redactURL($0.url) }
                ?? (w.tabs.isEmpty ? "(0 tabs)" : "(unknown)")
            return "\(id): \(cur)"
        }
    }

    /// #354 verify F1/F13: what a miss on an id `pinWindowAtStart` read from `--window N` lists. The pattern names
    /// the N the user typed. A named tab that is gone from a window that is still open lists that window's tabs (a
    /// miss on one window's tab lists that window's tabs); a window that is gone lists, under `--profile`, that
    /// profile's tabs labelled with their window ids (#362), and otherwise only a note — never another window's
    /// tabs as if it were the target. Only these cases enumerate; a failed enumeration says so (#362).
    static func pinnedWindowMiss(windowID: Int, tab: Int?, pinnedFrom: PinnedFrom, profile: String?) async throws -> SafariBrowserError {
        let pattern = windowIDDescription(windowID, tab: tab, pinnedFrom: pinnedFrom)
        let scope = (profile ?? "").isEmpty ? nil : profile
        guard tab != nil || scope != nil else {
            // Nothing is looked up for this miss, so the note does not say the window closed (gate round 1).
            return .documentNotFound(
                pattern: pattern,
                availableDocuments: [windowIDMissNote(pinnedFrom: pinnedFrom, tabs: false, checked: false)])
        }
        let windows: [WindowInfo]
        do {
            windows = try await listAllWindows()
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            return .documentNotFound(pattern: pattern, availableDocuments: [SafariBrowserError.enumerationFailureNote(error)])
        }
        func entries(_ list: [WindowInfo]) -> [String] {
            list.flatMap { w in
                w.tabs.map {
                    "\(entryLabel(window: w.windowIndex, tab: $0.tabIndex, windowID: w.windowID, scoped: true)): \(URLText.redactURL($0.url))"
                }
            }
        }
        // #377 item 2: under `--profile`, only that profile's windows are searched, so no tab of another
        // profile's window can be listed even if a caller reaches here without checking the id's profile first.
        let inScope = scope.map { scope in windows.filter { $0.profile == scope } } ?? windows
        if tab != nil, let window = inScope.first(where: { $0.windowID == windowID }) {
            return .documentNotFound(pattern: pattern,
                                     availableDocuments: orNote(entries([window]), scope: scope, oneWindow: true))
        }
        guard let scope else {
            return .documentNotFound(pattern: pattern,
                                     availableDocuments: [windowIDMissNote(pinnedFrom: pinnedFrom, tabs: false)])
        }
        let scoped = inScope
        guard !scoped.isEmpty else {
            return .documentNotFound(pattern: pattern, availableDocuments: ["(no window of profile \"\(scope)\" is open)"])
        }
        return .documentNotFound(pattern: pattern, availableDocuments: orNote(entries(scoped), scope: scope))
    }

    // MARK: - Navigation

    /// Navigate the target document to `url`. Uses `do JavaScript` against a
    /// document-scoped reference (bypasses #21 modal block), falling back to
    /// `set URL of <docRef>` if the script fails. When Safari has no windows,
    /// a new document is always created regardless of target.
    static func openURL(
        _ url: String,
        target: TargetDocument = .frontWindow,
        firstMatch: Bool = false,
        foreground: Bool = false,
        warnWriter: ((String) -> Void)? = nil
    ) async throws {
        // #360: the front window is read once, so that the window looked at for a dialog is the one navigated.
        // No window (or no answer) leaves the position, and with it the new document below.
        var target = target
        if case .frontWindow = target, let anchor = await readWindowAnchor(index: 1) {
            target = .windowID(anchor.windowID, tabInWindow: nil)
        }
        // #352: a window id names a window that must exist; with no window
        // open the reference fails (a targeting miss) instead of a new window.
        // `.resolvedTab` is that id once `--profile` collapsed the target.
        var windowID: Int?
        switch target {
        case .windowID(let id, _, _), .resolvedTab(let id, _, _, _): windowID = id
        default: break
        }
        let resolved = try await resolveScriptTarget(
            target,
            firstMatch: firstMatch,
            warnWriter: warnWriter
        )
        let docRef = resolved.reference
        // #360: another page would take the dialog, and what someone was doing in it, away.
        if case .present(let dialog) = BlockingDialogGate.shared.state(for: resolved.key) {
            throw NavigationUnderDialog(message: dialog.message, window: resolved.key)
        }
        // Route through runTargetedAppleScript so `--url typo open ...` also
        // gets the user-friendly documentNotFound error with available docs
        // listed, matching the read-only getter behavior.
        let mark = "__sbLeftPDF_" + UUID().uuidString.replacingOccurrences(of: "-", with: "")
        let navigate = navigationScript(url: url, docRef: docRef, mark: mark)
        // The clock of the page is that of this machine. A tenth of a second covers its rounding.
        let since = Int(Date().timeIntervalSince1970 * 1000) - 100
        // A timeout stays one, whatever dialog is found then (#489): the navigation may have been sent.
        // #494: last, and only when asked for.
        let show = foreground ? showScript(docRef) : ""
        let answer: String
        if windowID != nil {
            // The reference is read first: `get` on a missing object raises
            // -1728 or -1719, a targeting miss, while the `set URL` fallback
            // below would raise -10006 (measured on a real Safari for a missing
            // window). Both forms of the reference have a name. `activate` last: the
            // reference names the window by id, so a raised window cannot
            // redirect it, and a miss leaves Safari where it was.
            answer = try await runTargetedAppleScript("""
                tell application "Safari"
                    get name of \(docRef)
                \(navigate)
                \(show)
                    return _left
                end tell
                """, target: target, dialogKey: resolved.key, dialogReplacesTimeout: false)
        } else {
            answer = try await runTargetedAppleScript("""
                tell application "Safari"
                    if (count of windows) = 0 then
                        make new document with properties {URL:"\(url.escapedForAppleScript)"}
                        \(foreground ? "activate" : "")
                        return ""
                    else
                \(navigate)
                \(show)
                        return _left
                    end if
                end tell
                """, target: target, dialogKey: resolved.key, dialogReplacesTimeout: false)
        }
        if answer.hasPrefix(leftPDFMark) {
            let left = pdfThatWasLeft(answer, docRef: docRef)
            guard let reference = left.reference else {
                return emitDiagnosticLine(uncheckedPDFNote("which tab it is could not be read"), warnWriter: warnWriter)
            }
            await reportPDFThatStayed(left.address, mark: mark, since: since, docRef: reference, warnWriter: warnWriter)
        } else if answer.hasPrefix(unmarkedPDFMark) {
            emitDiagnosticLine(uncheckedPDFNote("the PDF could not be marked"), warnWriter: warnWriter)
        }
    }

    /// Makes the tab of a reference the current one of its window and brings the window and Safari to the front: what
    /// `--foreground` asks for (#494). A window named by its position is raised last, because raising renumbers them.
    static func showScript(_ docRef: String) -> String {
        let (tab, window) = tabAndWindow(docRef)
        return """
                    \(tab.map { "set current tab of \(window) to tab \($0) of \(window)" } ?? "")
                    set index of \(window) to 1
                    activate
            """
    }

    private static let leftPDFMark = "SBPDF:"
    private static let unmarkedPDFMark = "SBPDF?:"
    private static let locationMark = "SBDOC:"
    private static let currentDocument = "document of "

    private static let windowByID = "window id "

    /// What a reference says about the tab and its window: `tab T of <window>`, or `document of <window>`, which is
    /// whatever tab is the current one when it is read (`tab` nil).
    private static func tabAndWindow(_ docRef: String) -> (tab: Int?, window: String) {
        if docRef.hasPrefix(currentDocument) { return (nil, String(docRef.dropFirst(currentDocument.count))) }
        let parts = docRef.components(separatedBy: " of ")
        guard parts.count == 2, parts[0].hasPrefix("tab "), let tab = Int(parts[0].dropFirst(4)) else { return (nil, docRef) }
        return (tab, parts[1])
    }

    /// The address of the PDF in an answer that starts with `leftPDFMark`, and the reference to read its tab with: the
    /// tab and the window that were navigated, by the numbers the script read then where `docRef` does not hold them.
    /// Another tab or another window can come to the front during the wait. nil when a number is missing.
    private static func pdfThatWasLeft(_ answer: String, docRef: String) -> (address: String, reference: String?) {
        let parts = answer.dropFirst(leftPDFMark.count).components(separatedBy: "\u{1D}")
        let (tab, window) = tabAndWindow(docRef)
        func number(_ part: Int) -> Int? { parts.count == 3 ? Int(parts[part]).flatMap { $0 > 0 ? $0 : nil } : nil }
        guard let tab = tab ?? number(1),
              let window = window.hasPrefix(windowByID) ? window : number(2).map({ windowByID + "\($0)" }) else { return (parts[0], nil) }
        return (parts[0], "tab \(tab) of \(window)")
    }

    /// Navigates `docRef` and leaves in `_left` the address of the document it left if that was a PDF, else "".
    /// The PDF's document is marked with a property named `mark`, a name of this call: another document does not have
    /// it, whatever its address, and neither another `open` nor the page has one of that name. Nothing is marked when the
    /// new address is only another place in the same document. A PDF that does not keep the mark is reported with
    /// `unmarkedPDFMark`. The address ends at its `?` or `#`: a daemon logs what a script answers.
    ///
    /// #9: `do JavaScript` avoids a race with the page's own redirects; `set URL` is for when it fails
    /// (`about:blank`, no open tab). A `do JavaScript` that answers nothing leaves its variable undefined.
    ///
    /// The number of the tab and the id of the window follow the address, for a `docRef` that does not hold both
    /// (`pdfThatWasLeft`).
    static func navigationScript(url: String, docRef: String, mark: String) -> String {
        let js = "(function(){ var left = '', url = \(url.jsStringLiteral); try { if (document.contentType === 'application/pdf' || document.contentType === 'text/pdf') { "
            + "var to = ''; try { to = '' + new URL(url, location.href).href; } catch (e) {} "
            + "if (to.indexOf('#') < 0 || to.split('#')[0] !== location.href.split('#')[0]) { "
            + "var kept = false; try { window.\(mark) = 1; kept = window.\(mark) === 1; } catch (e) {} "
            + "var at = location.href, cut = at.search(/[?#]/); "
            + "left = (kept ? '\(leftPDFMark)' : '\(unmarkedPDFMark)') + (cut < 0 ? at : at.slice(0, cut + 1)); } } } catch (e) {} "
            + "try { window.location.href=url; } catch (e) { try { delete window.\(mark); } catch (_) {} throw e; } return left; })()"
        let (tab, window) = tabAndWindow(docRef)
        let numbers = tab != nil && window.hasPrefix(windowByID) ? "" : """

                    if _left starts with "\(leftPDFMark)" then
                        try
                            set _left to _left & (character id 29) & (index of current tab of \(window)) & (character id 29) & (id of \(window))
                        end try
                    end if
            """
        return """
                    set _left to ""
                    try
                        set _left to do JavaScript "\(js.escapedForAppleScript)" in \(docRef)
                    on error
                        set URL of \(docRef) to "\(url.escapedForAppleScript)"
                    end try
                    try
                        set _left to _left as text
                    on error
                        set _left to ""
                    end try\(numbers)
            """
    }

    /// How long `open` waits for a tab that showed a PDF to run another document (#322).
    struct PDFReadBack: Sendable {
        var budget: TimeInterval = 5
        var interval: TimeInterval = 0.25
        var now: @Sendable () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
        var sleep: @Sendable (TimeInterval) async throws -> Void = { try await Task.sleep(for: .seconds($0)) }
        var read: @Sendable (String, TimeInterval) async throws -> String = { try await runAppleScript($0, timeout: $1) }
    }
    /// Test seam.
    @TaskLocal static var pdfReadBack = PDFReadBack()

    /// JavaScript: whether this document began to load at `since` or later. The time of an event counts from there, as
    /// `performance.timeOrigin` says it (the same number in WebKit), and a page that has a global named `performance` of
    /// its own does not change it (#539).
    private static func loadedSince(_ since: Int) -> String {
        "(function(){ try { var age = document.createEvent('Event').timeStamp; return typeof age === 'number' && Date.now() - age >= \(since); } catch (e) { return false; } })()"
    }

    private static func uncheckedPDFNote(_ why: String) -> String {
        """
        Note: whether the new page replaced the PDF in the tab could not be checked: \(why). \
        Look at `location.href` with `js` before relying on it.
        """
    }

    /// #322: a tab that showed a PDF was seen to get the new address while its document stayed the PDF, so that
    /// everything after `open` ran on the PDF. A document without the mark ends the wait, whatever its address. It is the
    /// new page when it began to load after `since`, the time of the navigation in milliseconds; a page that did not, or
    /// does not say, can be another tab that came to the place because the tab moved (#464). A document
    /// that is still the PDF is only reported, not a failure: a server that takes longer than the wait looks the same. The navigation is done, so nothing here fails the command: a cancelled wait just ends.
    private static func reportPDFThatStayed(
        _ old: String, mark: String, since: Int, docRef: String, warnWriter: ((String) -> Void)?
    ) async {
        let wait = pdfReadBack
        let deadline = wait.now() + wait.budget
        var stayed = false
        var last = false
        while !last {
            // The last read begins when the wait has ended, so that a warning does not rest on an older answer. It may
            // take a second longer: less is too short for a busy machine. That second is its own when it begins late,
            // after a pause of the process for one: the tab is asked all the same. It takes the mark away: a PDF that
            // stays would gather one for each `open`.
            let left = max(0, deadline - wait.now())
            do { try await wait.sleep(min(wait.interval, left)) } catch { return }
            let began = wait.now()
            last = left <= wait.interval || began >= deadline // a sleep can last longer than asked for
            let end = max(deadline, began) + 1
            do {
                let answer = try await wait.read(
                    "tell application \"Safari\" to do JavaScript \"'\(locationMark)' + (window.\(mark) === 1 ? (\(last ? "delete window.\(mark), " : "")'old') : \(loadedSince(since)) ? 'new' : 'other')\" in \(docRef)",
                    end - began)
                let answered = wait.now()
                guard answered <= end else { stayed = false; break }
                if answer == locationMark + "new" { return }
                if answer == locationMark + "other" {
                    return emitDiagnosticLine(uncheckedPDFNote(
                        "the page at the place of the tab is not known to have loaded after the navigation, so the tab may have moved"), warnWriter: warnWriter)
                }
                stayed = answer == locationMark + "old"
                if answered > deadline { break } // it was under way when the wait ended
            } catch is CancellationError {
                return
            } catch {
                stayed = false
                if wait.now() > deadline { break }
            }
        }
        let seconds = String(format: "%g", wait.budget)
        emitDiagnosticLine(stayed
            ? """
            Warning: after \(seconds) s the tab still runs the PDF it showed before (\(URLText.redactURL(old))), \
            although Safari may already give it the new address. The new page may only be slow to answer; if it does \
            not appear, open it with `--new-tab`. Until then `js` and the other commands act on the PDF.
            """
            : uncheckedPDFNote("it gave no answer when the \(seconds) s ended"), warnWriter: warnWriter)
    }

    /// Where a tab is: the id of its window and its position there.
    struct TabPlace: Equatable, Sendable {
        let window: Int
        let tab: Int
        /// Whether a new page is the one in front in Safari, although nobody asked for that: Safari had no window, or
        /// the one that was in front could not be put back (#542).
        var isInFront = false

        /// The flags that name it, as `open` and `tab new` print them.
        var flags: String { "--window-id \(window) --tab-in-window \(tab)" }

        /// `<window id>,<position>`, and `,front` where that is so, as the scripts below answer.
        init?(answer: String) {
            var fields = answer.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: ",")
            if fields.last == "front" {
                isInFront = true
                fields.removeLast()
            }
            let parts = fields.compactMap { Int($0) }
            guard parts.count == 2, parts[0] > 0, parts[1] > 0 else { return nil }
            (window, tab) = (parts[0], parts[1])
        }

        init(window: Int, tab: Int) { (self.window, self.tab) = (window, tab) }
    }

    /// Open `url` in a new tab of the window `window` names. Only window-level
    /// targeting makes sense here; document-level flags are rejected by
    /// `OpenCommand.validate()` before reaching this function.
    ///
    /// #494, #350: the tab is made behind the current one and Safari stays where it is, unless `foreground` says
    /// otherwise. The answer is where the tab is; nil when Safari did not say it.
    @discardableResult
    static func openURLInNewTab(_ url: String, window: NewTabWindow = .front, foreground: Bool = false) async throws -> TabPlace? {
        TabPlace(answer: try await runNewTabScript(openURLInNewTabScript(url, window: window, foreground: foreground), window: window))
    }

    /// `.id` goes through the targeted runner, so a window that closed after
    /// the caller checked it is a targeting miss rather than a raw error.
    @discardableResult
    private static func runNewTabScript(_ script: String, window: NewTabWindow) async throws -> String {
        if case .id(let id) = window {
            return try await runTargetedAppleScript(script, target: .windowID(id))
        }
        return try await runAppleScript(script)
    }

    /// Which window `openURLInNewTab` creates the tab in (#351, #352).
    enum NewTabWindow: Equatable {
        /// The front window: the default `open` path, which names no window.
        case front
        /// A window number (z-order position). The script reads its id first and uses only that: another window can
        /// come forward while it runs (#351).
        case index(Int)
        /// A stable window id: `--window-id W`, or the id the `--profile` enumeration read.
        case id(Int)

        var reference: String {
            switch self {
            case .front: "front window"
            case .index(let n): "window \(n)"
            case .id(let w): "window id \(w)"
            }
        }
    }

    /// The AppleScript `openURLInNewTab` runs (#351). The tab is always created in a window named by its id. With no
    /// window open, a new document is made, as before (only for `.front` and `.index`: an id that no longer exists is an
    /// error, not a new window of whichever profile Safari picks).
    static func openURLInNewTabScript(_ url: String, window: NewTabWindow, foreground: Bool = false) -> String {
        newTabScript(properties: " with properties {URL:\"\(url.escapedForAppleScript)\"}", window: window, foreground: foreground)
    }

    /// `tab new` (#352): the same script without a URL.
    static func openNewTabScript(window: NewTabWindow, foreground: Bool = false) -> String {
        newTabScript(properties: "", window: window, foreground: foreground)
    }

    /// `properties` is either empty or ` with properties {URL:"<escaped>"}`; both the new tab and the new document
    /// (no window open) get it.
    private static func newTabScript(properties: String, window: NewTabWindow, foreground: Bool) -> String {
        let id: String, start: String
        if case .id(let w) = window {
            (id, start) = ("\(w)", "")
        } else {
            id = "_w"
            start = """
                    if (count of windows) = 0 then
                        make new document\(properties)
                        \(foreground ? "activate" : "")
                        return ((id of front window) as text) & ",1,front"
                    end if
                    set _w to id of \(window.reference)
                    if _w is missing value then error "Safari gives this window no id, so no tab was opened in it. Name another window with --window-id."
                """
        }
        return """
            tell application "Safari"
            \(start)
                tell window id \(id)
                    set newTab to make new tab\(properties)
                    set _n to count of tabs
                    try
                        set _n to index of newTab
                    end try
                    \(foreground ? "set current tab to newTab" : "")
                end tell
                \(foreground ? "set index of window id \(id) to 1\n    activate" : "")
                return (\(id) as text) & "," & (_n as text)
            end tell
            """
    }

    /// `open --new-window`. The window is made and, unless `foreground`, the one that was in front goes back there
    /// (#494). The new window is the one whose id was not there before.
    @discardableResult
    static func openURLInNewWindow(
        _ url: String, foreground: Bool = false, warn: (String) -> Void = { TargetOptions.stderrWarnWriter($0) }
    ) async throws -> TabPlace? {
        var answer = try await runAppleScript(openURLInNewWindowScript(url, foreground: foreground)).trimmingCharacters(in: .whitespacesAndNewlines)
        if answer.hasSuffix(",left") {
            answer = answer.dropLast(5) + ",front"
            warn("note: Safari gave no id for the window that was in front, so it could not be put back there: the new window is in front of it.\n")
        }
        return TabPlace(answer: answer)
    }

    static func openURLInNewWindowScript(_ url: String, foreground: Bool) -> String {
        """
        tell application "Safari"
            set _before to id of every window
            set _front to 0
            set _left to ",front"
            if (count of windows) > 0 then
                set _front to id of front window
                set _left to ""
            end if
            if _front is missing value then
                set _front to 0
                set _left to "\(foreground ? "" : ",left")"
            end if
            make new document with properties {URL:"\(url.escapedForAppleScript)"}
            set _new to 0
            repeat with _w in (id of every window)
                set _id to contents of _w
                if _id is not missing value and _before does not contain _id then set _new to _id
            end repeat
            \(foreground ? "activate" : "if _front is not 0 then set index of window id _front to 1")
            return (_new as text) & ",1" & _left
        end tell
        """
    }

    // MARK: - DOM element bounds (#30)

    /// #30: successful return from `getElementBoundsInViewport`.
    /// The element's viewport-relative bounds are returned alongside
    /// viewport size and match count so callers have the context
    /// needed to convert to window-relative coordinates and to emit
    /// informative logs.
    struct ElementBoundsResult: Equatable {
        /// Viewport-relative bounds in points (from `getBoundingClientRect`).
        let rectInViewport: CGRect
        /// `window.innerWidth` / `window.innerHeight` at eval time.
        let viewportSize: CGSize
        /// How many elements matched the selector (always >= 1 for
        /// successful return). Exposed for logging / observability.
        let matchCount: Int
        /// Chosen element's compact attribute description: `tag.class#id`.
        let attributes: String
        /// First 60 chars of textContent, whitespace-trimmed, nil if empty.
        let textSnippet: String?
    }

    /// #30: locate a DOM element by CSS selector and return its
    /// viewport-relative bounding rect and contextual info.
    ///
    /// Enforces the fail-closed semantics required by the screenshot
    /// `--element` spec:
    ///   - zero matches → `.elementNotFound(selector:)`
    ///   - multi-match without `elementIndex` → `.elementAmbiguous(selector:, matches:)`
    ///     (the `matches` array includes every candidate's rect + attrs + text snippet
    ///     so the caller can present a rich disambiguation error)
    ///   - `elementIndex` > matchCount or < 1 → `.elementIndexOutOfRange`
    ///   - chosen element with width or height ≤ 0 → `.elementZeroSize`
    ///   - chosen element extending beyond `window.innerWidth/Height` →
    ///     `.elementOutsideViewport` (caller decides whether to scroll or resize)
    ///   - invalid CSS selector (JS `SyntaxError`) → `.elementSelectorInvalid`
    ///
    /// Light DOM only — Shadow DOM and iframe traversal are out of scope
    /// per the #30 Non-Goals.
    ///
    /// - Parameters:
    ///   - selector: CSS selector; JSON-escaped before injection so
    ///     users can pass quotes, backslashes, and Unicode safely.
    ///   - target: document to evaluate against.
    ///   - elementIndex: 1-indexed position among matches. When nil
    ///     and the selector matches more than one element, the call
    ///     throws `.elementAmbiguous` rather than silently picking the
    ///     first match. A value of 1 on a unique match is accepted as
    ///     a valid assertion (no error).
    static func getElementBoundsInViewport(
        selector: String,
        target: TargetDocument = .frontWindow,
        elementIndex: Int? = nil,
        stepChecks: AnchoredStepChecks? = nil
    ) async throws -> ElementBoundsResult {
        // JSON-encode the selector so backslashes/quotes/Unicode survive
        // injection into the JS source. Wrap in an array because
        // JSONSerialization requires a container at the root, then
        // strip the `[ ]` to get just the encoded string literal.
        let selectorJSON: String
        guard let data = try? JSONSerialization.data(withJSONObject: [selector]),
              let s = String(data: data, encoding: .utf8),
              s.hasPrefix("["), s.hasSuffix("]") else {
            throw SafariBrowserError.elementSelectorInvalid(
                selector: selector,
                reason: "could not JSON-encode selector for injection"
            )
        }
        selectorJSON = String(s.dropFirst().dropLast())

        // 1-indexed public API → 0-indexed internal; nil → null
        let indexJS: String
        if let idx = elementIndex {
            indexJS = String(idx - 1)
        } else {
            indexJS = "null"
        }

        let js = """
        JSON.stringify((() => {
          const selector = \(selectorJSON);
          const targetIndex = \(indexJS);
          let nodes;
          try { nodes = document.querySelectorAll(selector); }
          catch (e) { return { error: 'selector_invalid', reason: (e && e.message) || String(e) }; }
          if (nodes.length === 0) return { error: 'not_found' };
          function describe(el) {
            const r = el.getBoundingClientRect();
            let attrs = el.tagName.toLowerCase();
            if (el.id) attrs += '#' + el.id;
            if (el.className && typeof el.className === 'string') {
              const classes = el.className.split(/\\s+/).filter(c => c);
              if (classes.length > 0) attrs += '.' + classes.join('.');
            }
            const txt = (el.textContent || '').replace(/\\s+/g, ' ').trim().slice(0, 60);
            return { x: r.x, y: r.y, w: r.width, h: r.height, attrs, text: txt || null };
          }
          let chosenIndex;
          if (nodes.length > 1) {
            if (targetIndex === null) return { error: 'ambiguous', matches: Array.from(nodes).map(describe) };
            if (targetIndex < 0 || targetIndex >= nodes.length) return { error: 'index_out_of_range', index: targetIndex + 1, matchCount: nodes.length };
            chosenIndex = targetIndex;
          } else {
            if (targetIndex !== null && targetIndex !== 0) return { error: 'index_out_of_range', index: targetIndex + 1, matchCount: 1 };
            chosenIndex = 0;
          }
          const el = nodes[chosenIndex];
          const r = el.getBoundingClientRect();
          if (r.width <= 0 || r.height <= 0) return { error: 'zero_size' };
          const iw = window.innerWidth, ih = window.innerHeight;
          if (r.x < 0 || r.y < 0 || r.x + r.width > iw || r.y + r.height > ih) {
            return { error: 'outside_viewport', x: r.x, y: r.y, w: r.width, h: r.height, iw: iw, ih: ih };
          }
          const d = describe(el);
          return { ok: { x: d.x, y: d.y, w: d.w, h: d.h, iw: iw, ih: ih, matchCount: nodes.length, attributes: d.attrs, textSnippet: d.text } };
        })())
        """

        let jsonString = try await doJavaScript(js, target: target, stepChecks: stepChecks)
        return try parseElementBoundsResponse(jsonString, selector: selector)
    }

    /// Internal helper: parse the JSON response from the element-bounds
    /// JS into either a success `ElementBoundsResult` or a thrown
    /// `SafariBrowserError`. Extracted so tests can exercise the
    /// parse / error-mapping logic without a live Safari window.
    static func parseElementBoundsResponse(
        _ jsonString: String,
        selector: String
    ) throws -> ElementBoundsResult {
        guard let data = jsonString.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw SafariBrowserError.elementSelectorInvalid(
                selector: selector,
                reason: "could not parse element bounds response as JSON"
            )
        }

        if let errorKind = obj["error"] as? String {
            switch errorKind {
            case "not_found":
                throw SafariBrowserError.elementNotFound(selector)
            case "ambiguous":
                let rawMatches = (obj["matches"] as? [[String: Any]]) ?? []
                let matches = rawMatches.map { m in
                    ElementMatch(
                        rect: CGRect(
                            x: doubleValue(m["x"]),
                            y: doubleValue(m["y"]),
                            width: doubleValue(m["w"]),
                            height: doubleValue(m["h"])
                        ),
                        attributes: (m["attrs"] as? String) ?? "",
                        textSnippet: m["text"] as? String
                    )
                }
                throw SafariBrowserError.elementAmbiguous(selector: selector, matches: matches)
            case "index_out_of_range":
                throw SafariBrowserError.elementIndexOutOfRange(
                    selector: selector,
                    index: (obj["index"] as? Int) ?? 0,
                    matchCount: (obj["matchCount"] as? Int) ?? 0
                )
            case "zero_size":
                throw SafariBrowserError.elementZeroSize(selector: selector)
            case "outside_viewport":
                throw SafariBrowserError.elementOutsideViewport(
                    selector: selector,
                    rect: CGRect(
                        x: doubleValue(obj["x"]),
                        y: doubleValue(obj["y"]),
                        width: doubleValue(obj["w"]),
                        height: doubleValue(obj["h"])
                    ),
                    viewport: CGSize(
                        width: doubleValue(obj["iw"]),
                        height: doubleValue(obj["ih"])
                    )
                )
            case "selector_invalid":
                throw SafariBrowserError.elementSelectorInvalid(
                    selector: selector,
                    reason: (obj["reason"] as? String) ?? "invalid selector"
                )
            default:
                throw SafariBrowserError.elementSelectorInvalid(
                    selector: selector,
                    reason: "unknown error kind from JS bridge: \(errorKind)"
                )
            }
        }

        guard let ok = obj["ok"] as? [String: Any] else {
            throw SafariBrowserError.elementSelectorInvalid(
                selector: selector,
                reason: "element bounds response missing both 'ok' and 'error' keys"
            )
        }
        return ElementBoundsResult(
            rectInViewport: CGRect(
                x: doubleValue(ok["x"]),
                y: doubleValue(ok["y"]),
                width: doubleValue(ok["w"]),
                height: doubleValue(ok["h"])
            ),
            viewportSize: CGSize(
                width: doubleValue(ok["iw"]),
                height: doubleValue(ok["ih"])
            ),
            matchCount: (ok["matchCount"] as? Int) ?? 1,
            attributes: (ok["attributes"] as? String) ?? "",
            textSnippet: ok["textSnippet"] as? String
        )
    }

    // MARK: - DOM element resource (#31)

    /// #31: which resource attribute to read for video/audio/img elements.
    /// `currentSrc` is the responsive-image actually-loaded URL and is
    /// the sensible default for most captures. `src` is the raw HTML
    /// attribute (pre-responsive-resolution), occasionally useful. `poster`
    /// is specific to `<video>` / `<audio>` and fetches the poster image.
    enum ResourceTrack: String, Equatable {
        case currentSrc
        case src
        case poster
    }

    /// #31: successful return from `resolveElementResource`.
    /// Either the resolved resource URL (for img/source/picture/video/audio)
    /// or the serialized outerHTML (for inline svg). Caller dispatches
    /// download based on the case.
    enum ElementResource: Equatable {
        /// URL string as resolved by the element (may be `http://`,
        /// `https://`, `data:`, or any other scheme — caller validates),
        /// and the page it was read from.
        case url(String, page: SourcePage = SourcePage())
        /// Inline SVG `outerHTML` serialized as a UTF-8 string. Caller
        /// writes directly to the output path; no HTTP request needed.
        case inlineSVG(String)
    }

    /// What a download says about the page an element was found in (#233): read in the same script as the
    /// element, since a later question could reach another tab. Empty when the page did not give it.
    struct SourcePage: Equatable, Sendable {
        var url = ""
        var userAgent = ""
    }

    /// #31: locate a DOM element by CSS selector and return either its
    /// resource URL or its serialized SVG outerHTML.
    ///
    /// Fail-closed semantics (mirrors #30 for multi-match + invalid selector;
    /// adds resource-specific errors):
    ///   - zero matches → `.elementNotFound`
    ///   - multi-match without `elementIndex` → `.elementAmbiguous`
    ///   - `elementIndex` out of range → `.elementIndexOutOfRange`
    ///   - invalid CSS selector (JS `SyntaxError`) → `.elementSelectorInvalid`
    ///   - chosen element has empty src/currentSrc/poster → `.elementHasNoSrc`
    ///   - chosen element's tagName is not in {img, source, picture, video, audio, svg} → `.unsupportedElement`
    ///
    /// Light DOM only — Shadow DOM and iframe traversal are out of scope.
    /// Uses `doJavaScriptLarge` because inline SVG outerHTML can exceed
    /// the normal doJavaScript size limit for complex vector content.
    static func resolveElementResource(
        selector: String,
        target: TargetDocument = .frontWindow,
        track: ResourceTrack = .currentSrc,
        elementIndex: Int? = nil,
        firstMatch: Bool = false,
        warnWriter: ((String) -> Void)? = nil
    ) async throws -> ElementResource {
        // JSON-encode selector to survive injection — same pattern as #30
        guard let data = try? JSONSerialization.data(withJSONObject: [selector]),
              let s = String(data: data, encoding: .utf8),
              s.hasPrefix("["), s.hasSuffix("]") else {
            throw SafariBrowserError.elementSelectorInvalid(
                selector: selector,
                reason: "could not JSON-encode selector for injection"
            )
        }
        let selectorJSON = String(s.dropFirst().dropLast())

        let indexJS: String
        if let idx = elementIndex {
            indexJS = String(idx - 1)
        } else {
            indexJS = "null"
        }

        let trackJS = "\"\(track.rawValue)\""

        let js = """
        JSON.stringify((() => {
          const selector = \(selectorJSON);
          const targetIndex = \(indexJS);
          const track = \(trackJS);
          let nodes;
          try { nodes = document.querySelectorAll(selector); }
          catch (e) { return { error: 'selector_invalid', reason: (e && e.message) || String(e) }; }
          if (nodes.length === 0) return { error: 'not_found' };
          function describe(el) {
            const r = el.getBoundingClientRect();
            let attrs = el.tagName.toLowerCase();
            if (el.id) attrs += '#' + el.id;
            if (el.className && typeof el.className === 'string') {
              const classes = el.className.split(/\\s+/).filter(c => c);
              if (classes.length > 0) attrs += '.' + classes.join('.');
            }
            const txt = (el.textContent || '').replace(/\\s+/g, ' ').trim().slice(0, 60);
            return { x: r.x, y: r.y, w: r.width, h: r.height, attrs, text: txt || null };
          }
          let chosenIndex;
          if (nodes.length > 1) {
            if (targetIndex === null) return { error: 'ambiguous', matches: Array.from(nodes).map(describe) };
            if (targetIndex < 0 || targetIndex >= nodes.length) return { error: 'index_out_of_range', index: targetIndex + 1, matchCount: nodes.length };
            chosenIndex = targetIndex;
          } else {
            if (targetIndex !== null && targetIndex !== 0) return { error: 'index_out_of_range', index: targetIndex + 1, matchCount: 1 };
            chosenIndex = 0;
          }
          const el = nodes[chosenIndex];
          const tag = el.tagName.toLowerCase();
          if (tag === 'svg') return { kind: 'inline_svg', data: el.outerHTML };
          const supported = ['img', 'source', 'picture', 'video', 'audio'];
          if (!supported.includes(tag)) return { error: 'unsupported_element', tagName: tag };
          // Empty-attribute detection: el.src / el.currentSrc resolve
          // against document.baseURI so an empty src attribute returns
          // the page URL rather than "". Check the raw attribute first;
          // only fall through to currentSrc/src properties when the
          // attribute has non-empty content.
          let src;
          if (track === 'poster' && (tag === 'video' || tag === 'audio')) {
            const posterAttr = el.getAttribute('poster') || '';
            src = posterAttr ? el.poster : '';
          } else if (track === 'src') {
            const srcAttr = el.getAttribute('src') || '';
            src = srcAttr ? el.src : '';
          } else {
            // currentSrc (default): prefer the computed currentSrc for
            // responsive images, but only if the element declares some
            // form of source (src attribute OR srcset attribute). An
            // element with neither attribute has no real source.
            const hasDeclaredSrc = (el.getAttribute('src') || '').length > 0
              || (el.getAttribute('srcset') || '').length > 0;
            src = hasDeclaredSrc ? (el.currentSrc || el.src) : '';
          }
          if (!src) return { error: 'has_no_src', tagName: tag };
          return { kind: 'url', src: src, page: document.URL, agent: navigator.userAgent };
        })())
        """

        // Most responses are small (<1KB for url kind, ~few KB for
        // typical inline SVG). Use plain doJavaScript which is well-
        // tested with multi-line JS. For pathologically large inline
        // SVG (megabyte-plus) the bridge may truncate — if that ever
        // happens, we can switch that specific code path to
        // doJavaScriptLarge. Keep the simple path until it breaks.
        let jsonString = try await doJavaScript(js, target: target, firstMatch: firstMatch, warnWriter: warnWriter)
        return try parseElementResourceResponse(jsonString, selector: selector)
    }

    /// Internal: parse the JSON response from `resolveElementResource`
    /// JS into either a success `ElementResource` or a thrown
    /// `SafariBrowserError`. Extracted as a pure function so tests can
    /// exercise the parse / error-mapping logic without a live Safari.
    static func parseElementResourceResponse(
        _ jsonString: String,
        selector: String
    ) throws -> ElementResource {
        guard let data = jsonString.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw SafariBrowserError.elementSelectorInvalid(
                selector: selector,
                reason: "could not parse element resource response as JSON"
            )
        }

        if let errorKind = obj["error"] as? String {
            switch errorKind {
            case "not_found":
                throw SafariBrowserError.elementNotFound(selector)
            case "ambiguous":
                let rawMatches = (obj["matches"] as? [[String: Any]]) ?? []
                let matches = rawMatches.map { m in
                    ElementMatch(
                        rect: CGRect(
                            x: doubleValue(m["x"]),
                            y: doubleValue(m["y"]),
                            width: doubleValue(m["w"]),
                            height: doubleValue(m["h"])
                        ),
                        attributes: (m["attrs"] as? String) ?? "",
                        textSnippet: m["text"] as? String
                    )
                }
                throw SafariBrowserError.elementAmbiguous(selector: selector, matches: matches)
            case "index_out_of_range":
                throw SafariBrowserError.elementIndexOutOfRange(
                    selector: selector,
                    index: (obj["index"] as? Int) ?? 0,
                    matchCount: (obj["matchCount"] as? Int) ?? 0
                )
            case "selector_invalid":
                throw SafariBrowserError.elementSelectorInvalid(
                    selector: selector,
                    reason: (obj["reason"] as? String) ?? "invalid selector"
                )
            case "has_no_src":
                throw SafariBrowserError.elementHasNoSrc(
                    selector: selector,
                    tagName: (obj["tagName"] as? String) ?? "unknown"
                )
            case "unsupported_element":
                throw SafariBrowserError.unsupportedElement(
                    selector: selector,
                    tagName: (obj["tagName"] as? String) ?? "unknown"
                )
            default:
                throw SafariBrowserError.elementSelectorInvalid(
                    selector: selector,
                    reason: "unknown error kind from JS bridge: \(errorKind)"
                )
            }
        }

        guard let kind = obj["kind"] as? String else {
            throw SafariBrowserError.elementSelectorInvalid(
                selector: selector,
                reason: "element resource response missing both 'kind' and 'error' keys"
            )
        }

        switch kind {
        case "url":
            guard let src = obj["src"] as? String, !src.isEmpty else {
                throw SafariBrowserError.elementSelectorInvalid(
                    selector: selector,
                    reason: "url kind without valid src"
                )
            }
            return .url(src, page: SourcePage(url: obj["page"] as? String ?? "", userAgent: obj["agent"] as? String ?? ""))
        case "inline_svg":
            guard let svgData = obj["data"] as? String else {
                throw SafariBrowserError.elementSelectorInvalid(
                    selector: selector,
                    reason: "inline_svg kind without data"
                )
            }
            return .inlineSVG(svgData)
        default:
            throw SafariBrowserError.elementSelectorInvalid(
                selector: selector,
                reason: "unknown kind from JS bridge: \(kind)"
            )
        }
    }

    /// #31: fetch a resource URL through Safari's own `fetch()` API so
    /// the request inherits the document's cookies, credentials, and
    /// session. Used by `save-image --with-cookies` for authenticated
    /// resources that URLSession cannot access (no cookie jar).
    ///
    /// Pipeline (#341: every step uses a slot of this call's own, `ResultSlot`,
    /// so two calls on one page never read or clear each other's transfer;
    /// it used to be fixed page globals, `window.__sbResource*`):
    ///   1. JS start: async fetch → blob → FileReader.readAsDataURL →
    ///      writes the data URL to the slot (`text`, `len`), then `done`
    ///   2. Swift poll: 100ms intervals until the slot says `done`
    ///      (timeout at `timeoutSeconds`; a slot that is gone is an error)
    ///   3. Swift size check: the slot's `actualBytes` vs hard cap;
    ///      throw `downloadSizeCapExceeded` if over
    ///   4. Swift chunked read: `readResultSlot`, 256KB framed chunks
    ///      (V8-safe; inverse of `upload --js`'s chunked write from #24)
    ///   5. Swift parse: split data URL on first comma, base64 decode
    ///
    /// Size cap enforced in JS before FileReader runs: `Content-Length`
    /// header checked first, then `blob.size` as fallback. Avoids
    /// loading 100 MB into Safari memory just to reject.
    ///
    /// The slot is removed on every exit (best effort, `removeResultSlot`).
    /// A fetch still running when the call gives up writes only to the slot
    /// object it was given, so nothing reappears on `window`.
    ///
    /// - Parameters:
    ///   - url: resource URL; will be fetched with `credentials: 'include'`
    ///   - target: document to evaluate fetch from (cookie scope)
    ///   - sizeHardCapBytes: bytes above which `downloadSizeCapExceeded`
    ///     throws (default 10 MB, matches `upload --js` #24 safety)
    ///   - sizeSoftWarnBytes: stderr warning threshold (default 5 MB)
    ///   - timeoutSeconds: max wait for the async fetch to complete
    static func fetchResourceWithCookies(
        url: String,
        target: TargetDocument = .frontWindow,
        sizeHardCapBytes: Int = 10 * 1_048_576,
        sizeSoftWarnBytes: Int = 5 * 1_048_576,
        timeoutSeconds: Double = 30.0
    ) async throws -> Data {
        // JSON-encode URL to survive injection
        guard let urlJSONData = try? JSONSerialization.data(withJSONObject: [url]),
              let urlJSONFull = String(data: urlJSONData, encoding: .utf8),
              urlJSONFull.hasPrefix("["), urlJSONFull.hasSuffix("]") else {
            throw SafariBrowserError.downloadFailed(
                url: RedactedURL(url), statusCode: nil, reason: "could not JSON-encode URL for JS fetch"
            )
        }
        let urlJS = String(urlJSONFull.dropFirst().dropLast())

        let slot = ResultSlot.make()
        let ref = "window.\(slot.key)"

        // Kick off async fetch. JS size check happens inside the promise
        // chain so we never read a >10 MB blob through the bridge. The chain
        // holds the slot object itself (`s`), never a name on `window`.
        let startJS = """
        (\(ResultSlot.sweepExpression), \(ref) = { u: \(ResultSlot.stampExpression), done: false, actualBytes: 0 }, (function(s){
          const HARD_CAP = \(sizeHardCapBytes);
          const fail = e => { s.error = (e && e.message) || String(e); s.done = true; };
          try {
          fetch(\(urlJS), { credentials: 'include' })
            .then(r => {
              if (!r.ok) throw new Error('HTTP:' + r.status);
              const cl = r.headers.get('content-length');
              const parsedCL = cl ? parseInt(cl, 10) : NaN;
              if (!isNaN(parsedCL) && parsedCL > HARD_CAP) {
                s.actualBytes = parsedCL;
                throw new Error('SIZE_CAP');
              }
              return r.blob();
            })
            .then(blob => {
              s.actualBytes = blob.size;
              if (blob.size > HARD_CAP) throw new Error('SIZE_CAP');
              return new Promise((resolve, reject) => {
                const reader = new FileReader();
                reader.onloadend = () => resolve(reader.result);
                reader.onerror = () => reject(reader.error || new Error('FileReader failed'));
                reader.readAsDataURL(blob);
              });
            })
            .then(dataURL => {
              s.text = dataURL;
              s.len = dataURL.length;
              s.done = true;
            })
            .catch(fail);
          } catch (e) { fail(e); }
        })(\(ref)), 'started')
        """
        // One answer per step, each a string, read from the slot alone.
        let doneJS = "(function(){ var s = \(ref); if (!s) { return 'gone'; } \(ResultSlot.touchStatement) return s.done ? 'true' : 'false'; })()"
        let errorJS = "(function(){ var s = \(ref); return s && s.error !== undefined && s.error !== null ? 'E:' + s.error : 'undefined'; })()"
        let actualBytesJS = "(function(){ var s = \(ref); return s ? '' + s.actualBytes : 'undefined'; })()"

        let dataURL: String
        do {
            _ = try await doJavaScript(startJS, target: target)

            // Poll for completion (100ms intervals, bounded by timeoutSeconds)
            let pollIntervalNs: UInt64 = 100_000_000
            let maxIterations = max(Int(timeoutSeconds * 10), 1)
            var iterations = 0
            while iterations < maxIterations {
                let doneStr = try await doJavaScript(doneJS, target: target)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if doneStr == "true" { break }
                if doneStr == "gone" {
                    throw SafariBrowserError.downloadFailed(
                        url: RedactedURL(url), statusCode: nil,
                        reason: "the page was replaced before the fetch completed"
                    )
                }
                try await Task.sleep(nanoseconds: pollIntervalNs)
                iterations += 1
            }
            if iterations >= maxIterations {
                throw SafariBrowserError.downloadFailed(
                    url: RedactedURL(url), statusCode: nil,
                    reason: "fetch did not complete within \(Int(timeoutSeconds)) seconds"
                )
            }

            // Check for JS-side error
            let errorRaw = try await doJavaScript(errorJS, target: target)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let actualBytesStr = try await doJavaScript(actualBytesJS, target: target)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let actualBytes = ResultSlot.parseLength(actualBytesStr) ?? 0

            // The page says what the error says, so it could repeat the address.
            if let errorText = ResultSlot.parseError(errorRaw)?.replacingOccurrences(of: url, with: RedactedURL(url).text) {
                // Parse HTTP status from 'HTTP:404' prefix if present
                if errorText == "SIZE_CAP" {
                    throw SafariBrowserError.downloadSizeCapExceeded(
                        url: RedactedURL(url), capBytes: sizeHardCapBytes, actualBytes: actualBytes
                    )
                }
                if let range = errorText.range(of: "HTTP:"),
                   let code = Int(errorText[range.upperBound...].prefix(while: { $0.isNumber })) {
                    throw SafariBrowserError.downloadFailed(url: RedactedURL(url), statusCode: code, reason: TerminalText.visible(errorText))
                }
                throw SafariBrowserError.downloadFailed(url: RedactedURL(url), statusCode: nil, reason: TerminalText.visible(errorText))
            }

            // Soft warn if over 5 MB
            if actualBytes > sizeSoftWarnBytes {
                let actualMB = Double(actualBytes) / 1_048_576.0
                FileHandle.standardError.write(Data(
                    "⚠️  Resource \(String(format: "%.1f", actualMB)) MB via --with-cookies; JS bridge overhead may be significant\n".utf8
                ))
            }

            // Read the data URL back in 256 KB framed chunks from this call's slot
            let lenStr = try await doJavaScript(slot.lengthScript, target: target)
            guard let dataURLLen = ResultSlot.parseLength(lenStr), dataURLLen > 0 else {
                throw SafariBrowserError.downloadFailed(
                    url: RedactedURL(url), statusCode: nil, reason: "empty or malformed data URL response"
                )
            }
            dataURL = try await readResultSlot(slot, length: dataURLLen, target: target)
        } catch {
            await removeResultSlot(slot, target: target, after: error)
            // This command words a timeout as a download that failed, with the address shortened (#229).
            if case SafariBrowserError.processTimedOut(_, let seconds) = error {
                throw SafariBrowserError.downloadFailed(
                    url: RedactedURL(url), statusCode: nil, reason: "Safari did not answer within \(seconds) seconds")
            }
            if let error = error as? DaemonClient.Error, error.isTimeout {
                throw SafariBrowserError.downloadFailed(
                    url: RedactedURL(url), statusCode: nil, reason: "Safari did not answer in time through the daemon")
            }
            throw error
        }
        await removeResultSlot(slot, target: target)

        // Parse data URL: data:<mime>;base64,<payload>
        guard let commaRange = dataURL.range(of: ",") else {
            throw SafariBrowserError.downloadFailed(
                url: RedactedURL(url), statusCode: nil,
                reason: "malformed data URL (no comma separator between prefix and payload)"
            )
        }
        let payload = String(dataURL[commaRange.upperBound...])
        guard let decoded = Data(base64Encoded: payload) else {
            throw SafariBrowserError.downloadFailed(
                url: RedactedURL(url), statusCode: nil,
                reason: "could not base64-decode fetched data URL payload"
            )
        }
        return decoded
    }

    /// NSNumber-safe double extraction — JSONSerialization returns
    /// numeric values as NSNumber which may lose precision if cast
    /// directly to Double for integer representations.
    private static func doubleValue(_ any: Any?) -> Double {
        if let n = any as? NSNumber { return n.doubleValue }
        if let d = any as? Double { return d }
        if let i = any as? Int { return Double(i) }
        return 0
    }

    // MARK: - JavaScript

    /// #79: AppleScript guard clause verifying the identity-anchored tab
    /// still matches the original URL matcher, evaluated in the SAME
    /// osascript run as the JS dispatch (no resolve/execute gap). The
    /// clause references `_t`, bound by the caller's prelude. Returns
    /// `nil` for `.regex` — AppleScript has no regex, so that matcher
    /// uses a Swift-side pre-check round-trip instead.
    static func urlGuardClause(for matcher: UrlMatcher) -> String? {
        // `considering case`: AppleScript string comparison is
        // case-INSENSITIVE by default, but UrlMatcher.matches (the
        // resolver + retry predicate) is case-sensitive Swift — without
        // the block the guard would admit case-variant URLs the resolver
        // would reject (verify finding: guard more permissive than the
        // matcher it enforces).
        let comparison: String
        switch matcher {
        case .contains(let s):
            comparison = "(URL of _t) does not contain \"\(s.escapedForAppleScript)\""
        case .exact(let s):
            comparison = "(URL of _t) is not equal to \"\(s.escapedForAppleScript)\""
        case .endsWith(let s):
            comparison = "(URL of _t) does not end with \"\(s.escapedForAppleScript)\""
        case .regex:
            return nil
        }
        return """
        considering case
                    if \(comparison) then error "SB_TARGET_CHANGED" number 9001
                end considering
        """
    }

    /// The AppleScript error number at the end of an error text, as the runners
    /// print it: `… (-1728)` (#218). `osascript` always ends its text with it;
    /// the daemon's `CompileCache.describe` appends it when `NSAppleScript`
    /// supplies one. Nil when there is none. The one definition of "the code"
    /// that every classifier below uses, so a body that merely mentions a
    /// number (a URL, a page title) cannot pass for one.
    static func appleScriptErrorCode(in message: String) -> Int? {
        let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasSuffix(")"), let open = trimmed.lastIndex(of: "(") else { return nil }
        return Int(trimmed[trimmed.index(after: open)..<trimmed.index(before: trimmed.endIndex)])
    }

    /// AppleScript's "invalid index" (-1719) or "object not found" (-1728).
    static func isObjectNotFound(_ message: String) -> Bool {
        guard let code = appleScriptErrorCode(in: message) else { return false }
        return code == -1719 || code == -1728
    }

    /// #170: does an identity-anchored tab still show a URL its matcher
    /// accepts? One small AppleScript; false when the guard trips or the tab
    /// or window is gone, and for a target with no matcher to check by.
    static func verifyResolvedTab(_ target: TargetDocument) async throws -> Bool {
        guard case .resolvedTab(let windowID, let tab, let matcher?, _) = target else { return false }
        let reference = "tab \(tab) of window id \(windowID)"
        do {
            if let guardClause = urlGuardClause(for: matcher) {
                _ = try await runAppleScript("""
                    tell application "Safari"
                        set _t to \(reference)
                        \(guardClause)
                        return "ok"
                    end tell
                    """)
                return true
            }
            // A regex matcher has no AppleScript form: check the URL here.
            let url = try await runAppleScript("tell application \"Safari\" to get URL of \(reference)")
            return matcher.matches(url)
        } catch let error as SafariBrowserError where isTargetDangleError(error) {
            return false
        }
    }

    /// #79: does this error mean the identity-anchored target dangled
    /// (window closed / tab moved / guard tripped) — i.e. a bounded
    /// re-resolve is worth one attempt? Pure; drives the retry decision.
    static func isTargetDangleError(_ error: SafariBrowserError) -> Bool {
        switch error {
        case .appleScriptFailed(let msg):
            // Explicit exclusion first (verify finding): messages carrying
            // web-controllable JS error text ("JavaScript error: <e.message>")
            // must never classify as a dangle — a page throwing
            // "Error('-1719')" would otherwise trigger a re-dispatch.
            // (Structurally these are raised OUTSIDE doJavaScript's retry
            // scope — JSCommand throws them after readback — so this is
            // defense in depth, keeping the predicate safe for any caller.)
            if msg.contains("JavaScript error:") { return false }
            // Guard trip (our sentinel; the regex pre-check throws it from
            // Swift with no code) or invalid-index / object-not-found on a
            // dangled ref, decided by the trailing code like the not-found
            // translation (#218 verify R2: two definitions of "the code" gave
            // different answers on the same text).
            return msg.contains("SB_TARGET_CHANGED") || isObjectNotFound(msg)
        case .documentNotFound:
            // runTargetedAppleScript translates -1719/-1728 on non-default
            // targets into documentNotFound before we see it.
            return true
        default:
            return false
        }
    }

    /// - Parameter captureURL: #255 — read the target tab's URL in the SAME AppleScript, just
    ///   before the JavaScript runs, and answer `URL GS result` (`JSWrapper.splitCapturedURL`)
    ///   instead of costing `js` a separate URL round trip.
    static func doJavaScript(
        _ code: String,
        target initialTarget: TargetDocument = .frontWindow,
        firstMatch: Bool = false,
        warnWriter: ((String) -> Void)? = nil,
        profile: String? = nil,
        captureURL: Bool = false,
        stepChecks: AnchoredStepChecks? = nil
    ) async throws -> String {
        var target = initialTarget
        return try await doJavaScript(code, following: &target, firstMatch: firstMatch, warnWriter: warnWriter,
                                      profile: profile, captureURL: captureURL, stepChecks: stepChecks)
    }

    /// The same place, whatever address it shows now (#496). For what may run in any page without harm, such as the
    /// removal of a slot with a name of its own: nothing is looked up first.
    static func placeOnly(_ target: TargetDocument) -> TargetDocument {
        guard case .resolvedTab(let window, let tab, _, let profile) = target else { return target }
        return .resolvedTab(windowID: window, tabInWindow: tab, rematch: nil, profile: profile)
    }

    /// As above for a command that reads more than once: `target` becomes the tab the code ran in, so that the next
    /// read goes there too, and a tab that had to be looked up again is named once, not by every read (#233).
    static func doJavaScript(
        _ code: String,
        following target: inout TargetDocument,
        firstMatch: Bool = false,
        warnWriter: ((String) -> Void)? = nil,
        profile: String? = nil,
        captureURL: Bool = false,
        stepChecks: AnchoredStepChecks? = nil
    ) async throws -> String {
        try await withTabRetry(following: &target, firstMatch: firstMatch, warnWriter: warnWriter, profile: profile) { target, script in
            // #126: a dialog freezes this tab's JavaScript. Refuse now, by name,
            // instead of letting osascript find out after its 30 s timeout (#108).
            // On the retry the re-resolve consulted the gate again; a spent JS
            // allowance may leave it unprobed.
            try BlockingDialogGate.shared.throwIfBlocked(script.key)
            return try await dispatchJS(code, docRef: script.reference, target: target, dialogKey: script.key, diagnosticTarget: script.diagnosticTarget, warnWriter: warnWriter, captureURL: captureURL, profile: profile, stepChecks: stepChecks)
        }
    }

    /// Resolve `initialTarget`, run `attempt` on it, and run it once more when the tab turned out
    /// not to be the one that was resolved (#79; shared with `getCurrentText` since #233).
    /// `attempt` must check the tab's URL itself (`urlGuardClause`, or `checkRegexTarget`).
    /// `followed` becomes the tab the answer came from.
    private static func withTabRetry<T>(
        following followed: inout TargetDocument, firstMatch: Bool,
        warnWriter: ((String) -> Void)?, profile: String?,
        _ attempt: (TargetDocument, ResolvedScriptTarget) async throws -> T
    ) async throws -> T {
        // #79 normalization (verify finding): a raw `.urlMatch` /
        // `.documentIndex` arriving here would get an identity-anchored
        // REF string but keep its original case value — bypassing the
        // in-script guard and the bounded retry (both key off
        // `.resolvedTab`). Normalize at the boundary so the guarantee
        // cannot be skipped by any caller. Round-trip count is unchanged
        // (resolveToAppleScript would have enumerated anyway).
        var target = followed
        switch target {
        case .urlMatch, .documentIndex:
            target = try await resolveToConcreteTarget(
                target, firstMatch: firstMatch, warnWriter: warnWriter, profile: profile)
        default:
            break
        }
        let scriptTarget = try await resolveScriptTarget(
            target,
            firstMatch: firstMatch,
            warnWriter: warnWriter,
            profile: Self.profile(profile, for: target, foundBy: followed)
        )
        do {
            let value = try await attempt(target, scriptTarget)
            followed = target
            return value
        } catch let error as SafariBrowserError {
            // #79 bounded retry: the identity-anchored ref dangled
            // (window closed / tab moved / guard tripped). Re-resolve the
            // ORIGINAL matcher once, within the resolve-time profile.
            // Multi-match stays fail-closed (ambiguousWindowMatch
            // propagates); a no-match re-resolve or a second dangle fails
            // closed as targetTabChanged — never a silent wrong-tab
            // dispatch.
            guard case .resolvedTab(let originalWindowID, _, .some(let matcher), let carriedProfile) = target,
                  isTargetDangleError(error) else { throw error }
            let resolved: ResolvedWindowTarget
            var retryWarnings: [String] = []
            do {
                resolved = try await resolveNativeTarget(
                    from: .urlMatch(matcher),
                    firstMatch: firstMatch,
                    // #233: with `--first-match` and several tabs still matching, the retry may
                    // pick another tab than the first warning named. It is named again below,
                    // once the second attempt did not end on a tab that changed again.
                    warnWriter: { retryWarnings.append($0) },
                    profile: carriedProfile ?? profile
                )
            } catch let resolveError as SafariBrowserError {
                // Documented contract: dangles surface as targetTabChanged.
                // documentNotFound here means the page is gone entirely.
                if case .documentNotFound = resolveError {
                    throw SafariBrowserError.targetTabChanged(
                        expected: matcher.description, actualURL: nil)
                }
                throw resolveError  // ambiguousWindowMatch etc. stay fail-closed
            }
            // The retry must find the SAME window (verify finding: a
            // DIFFERENT tab uniquely matching the URL now would receive
            // this round-trip while the protocol state (__sb* globals)
            // lives on the original tab — a silent wrong-tab read).
            // Same-window is the strongest identity check available
            // (Safari tabs have no stable id); a within-window tab shift
            // keeps the windowID and is safe to follow.
            let retryTarget = concreteTarget(
                from: resolved, original: .urlMatch(matcher), profile: carriedProfile ?? profile)
            guard case .resolvedTab(let newWindowID, _, _, _) = retryTarget,
                  newWindowID == originalWindowID else {
                throw SafariBrowserError.targetTabChanged(
                    expected: matcher.description, actualURL: nil)
            }
            let retry = try await resolveScriptTarget(retryTarget)
            do {
                let value = try await attempt(retryTarget, retry)
                if let warnWriter { retryWarnings.forEach(warnWriter) }
                followed = retryTarget
                return value
            } catch let retryError as SafariBrowserError where isTargetDangleError(retryError) {
                throw SafariBrowserError.targetTabChanged(
                    expected: matcher.description,
                    actualURL: nil
                )
            }
        }
    }

    /// Single JS dispatch. For identity-anchored targets carrying a
    /// rematch matcher, the URL guard runs in the SAME osascript as the
    /// dispatch (`.regex` matchers pre-check from Swift instead — one
    /// extra round-trip, only on that matcher kind). All other targets
    /// keep the pre-#79 script byte-identical.
    private static func dispatchJS(
        _ code: String,
        docRef: String,
        target: TargetDocument, dialogKey: BlockingDialogGate.WindowKey,
        diagnosticTarget: BackgroundTabDiagnosticTarget?, warnWriter: ((String) -> Void)?,
        captureURL: Bool = false, profile: String? = nil, stepChecks: AnchoredStepChecks? = nil
    ) async throws -> String {
        try await checkRegexTarget(target, docRef: docRef, dialogKey: dialogKey, diagnosticTarget: diagnosticTarget,
                                   warnWriter: warnWriter, profile: profile)
        // #321: a command that reads the page also learns whether the page is drawn.
        PageVisibilityWatch.current?.place = docRef
        let watch = PageVisibilityWatch.current.flatMap { $0.asks ? $0 : nil }
        let reply = try await runTargetedAppleScript(
            jsDispatchScript(code, docRef: docRef, target: target, captureURL: captureURL, visibility: watch != nil, stepChecks: stepChecks),
            target: target, dialogKey: dialogKey, diagnosticTarget: diagnosticTarget, warnWriter: warnWriter,
            profile: profile)
        return watch?.take(reply) ?? reply
    }

    /// Regex matcher: Swift-side pre-check, a round trip of its own. The gap between check and
    /// dispatch is far narrower than resolve-to-execute was, and a miss still lands on the
    /// dangle/retry path via the thrown sentinel. Nothing for any other target.
    private static func checkRegexTarget(
        _ target: TargetDocument, docRef: String, dialogKey: BlockingDialogGate.WindowKey, looksAtOtherWindows: Bool = true,
        diagnosticTarget: BackgroundTabDiagnosticTarget?, warnWriter: ((String) -> Void)?, profile: String?
    ) async throws {
        guard case .resolvedTab(_, _, .some(let matcher), _) = target, urlGuardClause(for: matcher) == nil else { return }
        let currentURL = try await runTargetedAppleScript("""
            tell application "Safari"
                return URL of \(docRef)
            end tell
            """, target: target, dialogKey: dialogKey, looksAtOtherWindows: looksAtOtherWindows,
            diagnosticTarget: diagnosticTarget, warnWriter: warnWriter,
            profile: profile)
        guard matcher.matches(currentURL.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            throw SafariBrowserError.appleScriptFailed(
                "SB_TARGET_CHANGED: URL of target tab no longer matches \(matcher.description)")
        }
    }

    /// The AppleScript for one JS dispatch (pure, so the four shapes can be pinned and compiled
    /// by tests). #180 verify R2/R3: for an `.anchoredCurrentTab` target the check and the
    /// dispatch share one osascript run, so a tab change between two steps is caught. They are
    /// still two Apple events, not an atomic operation: a change landing in the gap between
    /// this check and `do JavaScript` inside one step is not detected. Safari exposes no stable
    /// tab identity to close that gap.
    ///
    /// With `captureURL` (#255) the URL read comes BEFORE any guard, so the guard and the
    /// `do JavaScript` stay adjacent: whatever the guard confirmed is what the code runs in.
    ///
    /// `stepChecks` (#353) is given by the window-level commands for a step in a named tab: the anchored
    /// script then also stops when the window has no tab at that position, before the current-tab check, and
    /// runs the URL check of a tab found by its URL after it (`anchoredStepStatements`).
    static func jsDispatchScript(
        _ code: String, docRef: String, target: TargetDocument, captureURL: Bool, visibility: Bool = false,
        stepChecks: AnchoredStepChecks? = nil
    ) -> String {
        func run(_ ref: String) -> String { doJavaScriptStatement(code, in: ref, captureURL: captureURL, visibility: visibility) }
        // Before the guard, like the capture: the guard and the read stay adjacent.
        func begin(_ ref: String) -> String { visibility ? PageVisibilityWatch.addressStatement(in: ref, captured: captureURL) : "" }
        let clock = visibility ? PageVisibilityWatch.clockStatement : ""
        let body: [String]
        if case .anchoredCurrentTab(let windowID, let tab, _) = target {
            let ref = "tab \(tab) of _w"
            body = [
                "set _w to window id \(windowID)",
                urlCaptureStatement(in: ref, captureURL: captureURL),
                begin(ref),
            ] + anchoredStepStatements(windowID: windowID, tab: tab, checks: stepChecks) + [
                run(ref),
            ]
        } else if case .resolvedTab(_, _, .some(let matcher), _) = target,
                  let guardClause = urlGuardClause(for: matcher) {
            body = [
                "set _t to \(docRef)",
                urlCaptureStatement(in: "_t", captureURL: captureURL),
                begin("_t"),
                guardClause,
                run("_t"),
            ]
        } else {
            body = [
                urlCaptureStatement(in: docRef, captureURL: captureURL),
                begin(docRef),
                run(docRef),
            ]
        }
        // Empty entries (no `captureURL`) leave no blank line, so the stateless scripts stay
        // exactly what they were before #255.
        let lines = ([clock] + body).filter { !$0.isEmpty }.map { "    " + $0 }
        return (["tell application \"Safari\""] + lines + ["end tell"]).joined(separator: "\n")
    }

    /// #255: read the tab's URL into `_u` (empty when the tab has none or the read fails).
    /// Empty without `captureURL`, so the stateless scripts stay what they were.
    static func urlCaptureStatement(in ref: String, captureURL: Bool) -> String {
        guard captureURL else { return "" }
        return [
            "set _u to \"\"",
            "try",
            "    set _u to URL of \(ref)",
            "end try",
            "if _u is missing value then set _u to \"\"",
        ].joined(separator: "\n    ")
    }

    /// The AppleScript statement that runs `code` in `ref`. With `captureURL` (#255) it answers
    /// `URL GS result` (`urlCaptureStatement` must already have run), so the caller learns where
    /// the tab was BEFORE the code ran without a second round trip.
    /// With `visibility` (#321) the state in `_v` goes in front of the reply (`PageVisibilityWatch.take`).
    static func doJavaScriptStatement(_ code: String, in ref: String, captureURL: Bool, visibility: Bool = false) -> String {
        let escaped = code.escapedForAppleScript
        if visibility {
            return "set _r to do JavaScript \"\(escaped)\" in \(ref)\n    "
                + (captureURL
                    ? PageVisibilityWatch.readStatement(in: ref) + "\n    "
                        + captureReplyTail.replacingOccurrences(of: "return _u", with: "return \(PageVisibilityWatch.replyPrefix) & _u")
                    : PageVisibilityWatch.returnStatement(in: ref))
        }
        guard captureURL else { return "do JavaScript \"\(escaped)\" in \(ref)" }
        return [
            "set _r to do JavaScript \"\(escaped)\" in \(ref)",
            captureReplyTail,
        ].joined(separator: "\n    ")
    }

    /// What follows `set _r to do JavaScript …` in a capturing script. Measured on a real Safari
    /// (#255): when the code does not parse, `do JavaScript` returns NO value at all, and
    /// `set _r to <no value>` leaves `_r` undefined (not `missing value`; assigning it first does
    /// not help either), so the first reference to `_r` fails with -2753. The read is therefore
    /// inside a `try` that turns "undefined" into an empty reply. A real AppleScript error from
    /// `do JavaScript` itself (-1719, the identity guard) is thrown by the `set` line, outside it.
    static let captureReplyTail = [
        "try",
        "    if _r is missing value then set _r to \"\"",
        "on error",
        "    set _r to \"\"",
        "end try",
        "return _u & (character id 29) & _r",
    ].joined(separator: "\n    ")

    /// Execute JS and read large results via chunked transfer.
    /// Parks the result in a slot of this call's own (`ResultSlot`), then reads it back in 256KB chunks.
    /// All chunks are read from the same target document so results stay
    /// consistent across multi-document Safari sessions.
    ///
    /// - Parameter slot: the slot to park the result in, for a caller that needs its name beforehand
    ///   (`js --large` records a runtime error there and reads from it how far the call got). Such a
    ///   caller also cleans it up. Without one the call makes its own and removes it, on every exit.
    static func doJavaScriptLarge(
        _ code: String,
        target initialTarget: TargetDocument = .frontWindow,
        firstMatch: Bool = false,
        warnWriter: ((String) -> Void)? = nil,
        profile: String? = nil,
        slot givenSlot: ResultSlot? = nil
    ) async throws -> String {
        var target = initialTarget, ranIn: TargetDocument?
        return try await doJavaScriptLarge(code, following: &target, ranIn: &ranIn, firstMatch: firstMatch, warnWriter: warnWriter,
                                           profile: profile, slot: givenSlot)
    }

    /// As above for a command that reads on afterwards, also when the call throws (#233). `ranIn` becomes the tab the
    /// code was run in, and stays nil when it was run in none. `target` becomes the tab of the last read: that is
    /// another one when the code itself took its tab away from the pattern, and nothing of this call is there.
    /// `resultIsThere` is called when the length of a result was read: the code ran then, whatever becomes of the page.
    static func doJavaScriptLarge(
        _ code: String,
        following target: inout TargetDocument,
        ranIn: inout TargetDocument?,
        firstMatch: Bool = false,
        warnWriter: ((String) -> Void)? = nil,
        profile: String? = nil,
        slot givenSlot: ResultSlot? = nil,
        resultIsThere: () -> Void = {}
    ) async throws -> String {
        // #231: a raw `.urlMatch` / `.documentIndex` is resolved ONCE here, as `doJavaScript` does at
        // its own boundary, so the reads that follow address the tab the first read used. Left raw,
        // each follow-up read re-resolved without `firstMatch` and an ambiguous `--url` failed on
        // the second read (`snapshot --first-match` on a page large enough to be read in chunks).
        // The warning is emitted by this one resolution, not by the reads.
        //
        // #372: with a profile, a positional target (`.frontWindow`, `.windowIndex`, `.windowTab`) is
        // resolved ONCE here too. "Window N" means the profile's window N only while the profile is passed
        // along, and the reads after the store do not pass it: they went to Safari's own window N (or its
        // front window), where nothing was stored. The resolution names the window by its id (by Safari's
        // own number for a record without an id), so every round trip below addresses the one the store
        // does. The profile has been applied by then, and the store is not given it again: given it, the
        // store would count a number that is already Safari's own within the profile a second time, and
        // would list the windows once more to check an id that was read from the profile's windows a moment
        // ago. A target that already names a window by id is left alone, and the store is given the profile
        // with it as before.
        var storeProfile = profile
        switch target {
        case .urlMatch, .documentIndex:
            target = try await resolveToConcreteTarget(
                target, firstMatch: firstMatch, warnWriter: warnWriter, profile: profile)
        case .frontWindow, .windowIndex, .windowTab:
            if profile != nil {
                target = try await resolveToConcreteTarget(
                    target, firstMatch: firstMatch, warnWriter: warnWriter, profile: profile)
                storeProfile = nil
            }
        case .windowID, .resolvedTab, .anchoredCurrentTab:
            break
        }

        let slot = givenSlot ?? ResultSlot.make()
        let ownsSlot = givenSlot == nil
        do {
            // Park the result in the slot. `storeProfile` is nil when the resolution above applied the profile (#372).
            // #233: every round trip goes to the tab the one before it was answered by. What is stored is in that
            // tab, so a tab that is looked up again after the store has none of it, and the read fails.
            _ = try await doJavaScript(slot.storeScript(code), following: &target, firstMatch: firstMatch, warnWriter: warnWriter, profile: storeProfile)
            ranIn = target
            // The reads get no `warnWriter`: the tab was named by now, and what another one answers is not used.

            let lenStr = try await doJavaScript(slot.lengthScript, following: &target, firstMatch: firstMatch)
            // #76 INVARIANT: for a caller that passed its own slot, an unset length and an empty result both come
            // back as "" and the slot is NOT removed here — JSCommand.runLargePath reads the slot's progress
            // afterward to tell "the code ran and its result is empty" from "the wrapper never started", and
            // removes the slot itself.
            let length = ResultSlot.parseLength(lenStr)
            if length != nil { resultIsThere() }   // also 0: an empty result, or one of code that threw
            guard let totalLen = length, totalLen > 0 else {
                // #569: the script always answers something. A caller with a slot of its own looks at that itself.
                if ownsSlot, lenStr.isEmpty { throw PageAnswer.silentWhenRead }
                // #272, #569: a slot of this call's own whose length is unset is either gone (the page was replaced
                // between the store and this read, or the slot was reclaimed after a stall) or there with nothing
                // stored, because the expression threw. Both are errors. Only this branch reads the progress, one more
                // round trip; an empty result (length 0) does not.
                if ownsSlot, lenStr.trimmingCharacters(in: .whitespacesAndNewlines) == JSWrapper.lenUnsetSentinel {
                    let progress = try await doJavaScript(slot.progressScript, following: &target, firstMatch: firstMatch)
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    guard progress == "gone" else { throw progress.isEmpty ? PageAnswer.silentWhenRead : PageAnswer.threwWhenRead }
                    throw SafariBrowserError.appleScriptFailed(
                        "\(ResultSlot.incompleteTransferPrefix): the result slot was gone when its length was read "
                            + "(the page was replaced while the command ran, or the slot was removed after the call stalled). "
                            + "Nothing was read back, and the expression was not run again.")
                }
                if ownsSlot { await removeResultSlot(slot, target: target, firstMatch: firstMatch) }
                return ""
            }
            let result = try await readResultSlot(slot, length: totalLen, target: target, firstMatch: firstMatch)
            if ownsSlot { await removeResultSlot(slot, target: target, firstMatch: firstMatch) }
            return result
        } catch {
            if ownsSlot { await removeResultSlot(slot, target: target, firstMatch: firstMatch, after: error) }
            throw error
        }
    }

    /// Remove a slot its caller made, best effort: a failed removal never changes what the call reports.
    ///
    /// Not tried after a timeout. The page's main thread is busy then, so the removal would wait out a
    /// timeout of its own and the user would wait twice as long for the same error. Whatever the slot
    /// holds stays until a later call that makes a slot reclaims it (unused for ten minutes, `ResultSlot.sweepExpression`, #193) or the page is left.
    static func removeResultSlot(
        _ slot: ResultSlot,
        target: TargetDocument,
        firstMatch: Bool = false,
        after error: Error? = nil
    ) async {
        if let error, !ResultSlot.removalIsWorthTrying(after: error) { return }
        _ = try? await DaemonRequestContext.cleaningUp {
            try await doJavaScript(slot.cleanupScript, target: target, firstMatch: firstMatch)
        }
    }

    /// Read a parked result back, one framed chunk per `do JavaScript`, and check every chunk.
    /// A chunk that is missing, cut or altered is an error (`ResultSlot.parseFrame`); it is never
    /// joined into the result as a shorter text. The result then loses ONE trailing newline, which
    /// is what the runner has always done to the end of the last chunk, so what is printed is what
    /// it was; a newline at the end of an earlier chunk now stays (it used to be removed too).
    ///
    /// Does not remove the slot: whoever made it does.
    static func readResultSlot(
        _ slot: ResultSlot,
        length totalLen: Int,
        target initialTarget: TargetDocument,
        firstMatch: Bool = false
    ) async throws -> String {
        var target = initialTarget
        var result = ""
        var offset = 0
        while offset < totalLen {
            let raw = try await doJavaScript(
                slot.readScript(offset: offset, total: totalLen), following: &target, firstMatch: firstMatch)
            let frame = try ResultSlot.parseFrame(raw, offset: offset, total: totalLen)
            result += frame.text
            offset = frame.end
        }
        return JSWrapper.droppingOneTrailingNewline(result)
    }

    // MARK: - Page Info

    /// Read the URL of the target document. Uses a document-scoped
    /// AppleScript reference (via `resolveDocumentReference`) so the query
    /// bypasses any modal file dialog sheet blocking Safari's front window
    /// (#21).
    static func getCurrentURL(
        target: TargetDocument = .frontWindow,
        firstMatch: Bool = false,
        warnWriter: ((String) -> Void)? = nil,
        profile: String? = nil,
        stepChecks: AnchoredStepChecks? = nil
    ) async throws -> String {
        // #168: an anchored current tab is read with the same current-tab
        // check `dispatchJS` gives `js` (#180), in the same AppleScript. A bare
        // `tab T of window id W` would read whatever tab slid into position T.
        // The dialog probe `resolveScriptTarget` ran for this target still runs
        // (verify R2): a wait stuck behind a dialog must keep warning.
        if case .anchoredCurrentTab(let windowID, let tab, _) = target {
            BlockingDialogGate.shared.check(.id(windowID))
            // #353: a window-level command's read also makes the other checks of a step in a named tab.
            // Without them the text is the script `wait` sent before #353, indentation included: the
            // daemon's compile cache keys on the text.
            let statements = ["set _w to window id \(windowID)"]
                + anchoredStepStatements(windowID: windowID, tab: tab, checks: stepChecks)
                + ["get URL of tab \(tab) of _w"]
            let script = (["tell application \"Safari\""] + statements.map { "    " + $0 } + ["end tell"])
                .joined(separator: "\n")
            return try await runTargetedAppleScript(script, target: target)
        }
        let docRef = try await resolveToAppleScript(
            target,
            firstMatch: firstMatch,
            warnWriter: warnWriter,
            profile: profile
        )
        return try await runTargetedAppleScript("""
            tell application "Safari"
                get URL of \(docRef)
            end tell
            """, target: target, profile: profile)
    }

    /// #168 verify R2: a URL-pattern target resolved exactly as
    /// `resolveToAnchoredTarget` resolves it — one enumeration, the pattern
    /// picked in it, the dialog probe, the identity-anchored tab — together
    /// with the resolved window's tab URLs from that same enumeration. `wait`
    /// follows its tab from that list; reading it again afterwards would miss
    /// a tab that moved in between.
    static func resolveURLTargetWithWindowURLs(
        _ target: TargetDocument,
        firstMatch: Bool = false,
        warnWriter: ((String) -> Void)? = nil,
        profile: String? = nil
    ) async throws -> (target: TargetDocument, windowURLs: [String]?) {
        try await PerformanceTrace.spanAsync(.nativeTarget) {
            let windows = try await listAllWindows()
            let resolved = try resolveNativeTargetInWindows(target, windows: windows, firstMatch: firstMatch,
                                                            warnWriter: warnWriter, profile: profile)
            BlockingDialogGate.shared.check(windowKey(for: resolved))
            let window = resolved.windowID.flatMap { id in windows.first { $0.windowID == id } }
            let urls = window?.tabs.sorted { $0.tabIndex < $1.tabIndex }.map(\.url)
            return (concreteTarget(from: resolved, original: target, profile: profile), urls)
        }
    }

    /// #168: the URLs of every tab of one window, in tab order, in one Apple
    /// event. A tab without a URL reads as "", as in `listAllWindows`.
    ///
    /// #366: the script answers with the list itself, read as AppleScript source form (#355) and
    /// decoded by `decodeTabURLs`. It used to join the URLs with U+001D and the Swift side split
    /// on it, so a URL holding U+001D would have become two entries and moved every later URL
    /// one tab position along. Whether Safari's `URL of tab` can hold U+001D is not measured.
    static func tabURLs(windowID: Int) async throws -> [String] {
        let text = try await runAppleScriptSourceForm(tabURLsScript(windowID: windowID))
        return try decodeTabURLs(text, windowID: windowID)
    }

    /// #475: runs code once in a tab that the caller follows through its window's URLs. `counts` is false when the tab
    /// showed another address than `url`, the one it had in the list the caller just read: the answer is that of
    /// another page then.
    /// The address is read in the same AppleScript, just before the code runs. It comes back with the answer and is not
    /// sent along, since a script can be seen in the list of processes.
    ///
    /// Unlike `doJavaScript(_:target:)` this never looks the pattern up again. `matcher` is checked in the script as
    /// well (a regular expression just before it, since AppleScript has none), and `isTargetDangleError` is true for
    /// that error.
    static func doJavaScript(
        _ code: String, inTab tab: Int, ofWindowID windowID: Int, whileItShows url: String, matcher: UrlMatcher
    ) async throws -> (answer: String, counts: Bool) {
        let target = TargetDocument.resolvedTab(windowID: windowID, tabInWindow: tab, rematch: matcher, profile: nil)
        let place = try await resolveScriptTarget(target)
        try BlockingDialogGate.shared.throwIfBlocked(place.key)
        let reply = try await dispatchJS(
            code, docRef: place.reference, target: target,
            dialogKey: place.key, diagnosticTarget: place.diagnosticTarget, warnWriter: nil, captureURL: true)
        let front = url + "\u{1D}"  // as `doJavaScriptStatement` writes it
        if reply.hasPrefix(front) { return (String(reply.dropFirst(front.count)), true) }
        return (JSWrapper.splitCapturedURL(reply).output, false)
    }

    /// The script `tabURLs(windowID:)` runs. The list is evaluated into a variable first, as the
    /// enumeration does: handing out the element reference itself fails with -1700 on Safari when
    /// it is iterated (live check, #168).
    static func tabURLsScript(windowID: Int) -> String {
        """
        tell application "Safari"
            set urls to URL of every tab of window id \(windowID)
            return urls
        end tell
        """
    }

    /// Decode the answer of `tabURLsScript` (#366): a list whose items are text or
    /// `missing value` (a tab without a URL, read as ""). One entry per item, with the characters
    /// Safari reported. Any other shape fails the read; the message names positions and kinds
    /// only, never a URL (#227).
    static func decodeTabURLs(_ text: String, windowID: Int) throws -> [String] {
        func unreadable(_ reason: String) -> SafariBrowserError {
            .appleScriptFailed("the tab URLs of window id \(windowID) could not be read: \(reason)")
        }
        let value: AppleScriptValue
        do {
            value = try AppleScriptSourceForm.parse(text)
        } catch let error as AppleScriptSourceForm.ParseError {
            throw unreadable(error.description)
        }
        guard case .list(let items) = value else {
            throw unreadable("the answer is not a list")
        }
        return try items.enumerated().map { offset, item -> String in
            switch item {
            case .text(let url): return url
            case .missingValue: return ""
            default: throw unreadable("item \(offset + 1) is not text")
            }
        }
    }

    /// Read the title of the target document. Document-scoped for modal bypass (#21).
    static func getCurrentTitle(
        target: TargetDocument = .frontWindow,
        firstMatch: Bool = false,
        warnWriter: ((String) -> Void)? = nil,
        profile: String? = nil
    ) async throws -> String {
        let docRef = try await resolveToAppleScript(
            target,
            firstMatch: firstMatch,
            warnWriter: warnWriter,
            profile: profile
        )
        return try await runTargetedAppleScript("""
            tell application "Safari"
                get name of \(docRef)
            end tell
            """, target: target, profile: profile)
    }

    /// Read the plain-text content of the target document. Document-scoped for modal bypass (#21).
    static func getCurrentText(
        target initialTarget: TargetDocument = .frontWindow,
        firstMatch: Bool = false,
        warnWriter: ((String) -> Void)? = nil,
        profile: String? = nil
    ) async throws -> String {
        var target = initialTarget
        return try await getCurrentText(following: &target, firstMatch: firstMatch, warnWriter: warnWriter, profile: profile)
    }

    /// As above; `target` becomes the tab the text was read from (#233).
    static func getCurrentText(
        following target: inout TargetDocument,
        firstMatch: Bool = false,
        warnWriter: ((String) -> Void)? = nil,
        profile: String? = nil
    ) async throws -> String {
        let (text, scriptTarget) = try await withTabRetry(
            following: &target, firstMatch: firstMatch, warnWriter: warnWriter, profile: profile
        ) { target, script in
            try await checkRegexTarget(target, docRef: script.reference, dialogKey: script.key,
                                       diagnosticTarget: script.diagnosticTarget, warnWriter: warnWriter, profile: profile)
            let text = try await readProperty("text", of: script.reference, checking: target) {
                try await runTargetedAppleScript($0, target: target, dialogKey: script.key,
                                                 diagnosticTarget: script.diagnosticTarget, warnWriter: warnWriter, profile: profile)
            }
            if text.isEmpty { try refuseIfDialogHoldsText(script.key) }
            return (text, script)
        }
        if text.isEmpty { await emitBackgroundTabHint(for: scriptTarget.diagnosticTarget, after: .emptyText, warnWriter: warnWriter) }
        return text
    }

    private static func refuseIfDialogHoldsText(_ key: BlockingDialogGate.WindowKey) throws {
        // #89: this is the worst of the dialog symptoms — an empty string with
        // exit 0. A script reading it concludes "the page has no content",
        // which is the opposite of the truth: the page is fine and a dialog is
        // holding it. An empty page is legitimate too, so the probe only runs
        // when the result is empty, and only reclassifies when a dialog is
        // actually found.
        BlockingDialogGate.shared.check(key, forceRefresh: true)
        try BlockingDialogGate.shared.throwIfBlocked(key)
    }

    /// JavaScript with `marked(t)`: whether a title has the marker pair, as `MarkerConstants.hasMarker` says it.
    private static func inPageWithMarker(_ body: String) -> String {
        "(function(){ var b = \(MarkerConstants.prefix.jsStringLiteral), a = \(MarkerConstants.suffix.jsStringLiteral); "
            + "function marked(t){ return t.length >= b.length + a.length && t.slice(0, b.length) === b && t.slice(-a.length) === a; } "
            + body + " })()"
    }

    /// A tab that `--mark-tab` marked, as it is found again (#476).
    struct MarkedTab: Sendable {
        /// What was left in the page for this command alone: both titles. Only the page that was marked has it, so
        /// neither the place, nor the address, nor a title that is the same tells which tab it is.
        let slot = ResultSlot.make()
        /// What the command was given, and the one tab that was settled on before anything was written.
        fileprivate let named: SafariBridge.TargetDocument, settled: SafariBridge.TargetDocument
        fileprivate let profile: String?
        /// Where it is, once it was marked. Nil when Safari gave no id for its window: by its position alone another
        /// tab could be meant at the next step, so nothing is marked then.
        fileprivate var place: Place?
        /// The page said that it has the marker. One that is still loading runs no script and says nothing.
        fileprivate var isMarked = false
        /// The address it showed when it was marked.
        fileprivate var url: String?
        /// Nothing comes back for what was left in the page, so the operation takes it away (`--mark-tab-persist`).
        fileprivate let persists: Bool

        fileprivate struct Place: Sendable {
            let windowID: Int, tab: Int
            /// The URL flag, which its address has to match.
            let matcher: UrlMatcher?
            let profile: String?

            /// Nil for a target that a position names.
            init?(_ target: SafariBridge.TargetDocument, profile: String?) {
                switch target {
                case .anchoredCurrentTab(let windowID, let tab, _), .windowID(let windowID, let tab?, _):
                    (self.windowID, self.tab, matcher, self.profile) = (windowID, tab, nil, profile)
                case .resolvedTab(let windowID, let tab, let matcher, let within):
                    (self.windowID, self.tab, self.matcher, self.profile) = (windowID, tab, matcher, within)
                default: return nil
                }
            }
        }

        /// The operation was to go to this tab, and it is not there any more, or shows another page. The page is known by
        /// what the mark left in it, so one that was loaded anew is another one.
        fileprivate var changed: SafariBrowserError {
            guard case .anchoredTargetChanged(let place) = placeChanged else { return placeChanged }
            return .markedTabGone(target: place)
        }
        private var placeChanged: SafariBrowserError {
            if let matcher = place?.matcher { return .anchoredTargetChanged(target: "it matched \(matcher.description)") }
            // A number that was given names one tab, as if it had been looked up.
            var place = settled
            if case .windowID(let windowID, let tab?, _) = settled { place = .resolvedTab(windowID: windowID, tabInWindow: tab, rematch: nil, profile: nil) }
            return JSCommand.anchoredFailure(.documentNotFound(pattern: "", availableDocuments: []), original: named, anchored: place)
        }
    }

    /// Puts the marker pair around the title, unless it is there, in one step in the page (#476): a title that was read
    /// first could be written to another tab than the one it was read from. With `remember`, the page keeps both titles
    /// for `takeOffTitleMarker`: a title that went through `osascript` comes back with its accents taken apart.
    ///
    /// The target is settled on one tab first (`tabToMark`), so the mark, what the operation does and the restore are
    /// about that tab (#534, #545, #555). The current tab of a window is marked only while it is the current one.
    private static func putTitleMarker(
        on named: TargetDocument, remember: Bool, persists: Bool, firstMatch: Bool, warnWriter: ((String) -> Void)?, profile: String?
    ) async throws -> MarkedTab {
        var settled = try await tabToMark(named, firstMatch: firstMatch, warnWriter: warnWriter, profile: profile)
        var marked = MarkedTab(named: named, settled: settled, profile: profile, place: .init(settled, profile: profile), persists: persists)
        guard marked.place != nil else {
            // A target that is not there has the error it has without a marker. What an address or a number of all tabs
            // names was found just now.
            switch named {
            case .urlMatch, .documentIndex: break
            default: _ = try await doJavaScript("''", target: named, firstMatch: firstMatch, warnWriter: warnWriter, profile: profile)
            }
            return marked
        }
        let keep = remember ? "\(marked.slot.reference) = { u: \(ResultSlot.stampExpression), was: t, now: m }; " : ""
        do {
            let reply = try await doJavaScript(
                inPageWithMarker("var t = document.title, m = marked(t) ? t : b + t + a; \(keep)if (m !== t) document.title = m; return 'MARKED';"),
                following: &settled, firstMatch: firstMatch, warnWriter: warnWriter, profile: profile, captureURL: true)
            let said = JSWrapper.splitCapturedURL(reply)
            (marked.url, marked.isMarked) = (said.url, !said.output.isEmpty)
        } catch let error as SafariBrowserError {
            throw JSCommand.anchoredFailure(error, original: named, anchored: marked.settled)
        }
        // From here on it is this tab, whether it is the current one or not: the operation can make another one current.
        // One that left the pattern before the mark was looked up once more.
        marked.place = .init(settled, profile: profile) ?? marked.place
        return marked
    }

    /// The tab that `named` is now, by the id of its window and its number, or a target without the id when Safari does not
    /// say it. A position that comes here has none: its id could not be read when the command started (#354).
    private static func tabToMark(
        _ named: TargetDocument, firstMatch: Bool, warnWriter: ((String) -> Void)?, profile: String?
    ) async throws -> TargetDocument {
        switch named {
        case .windowIndex, .windowTab, .windowID(_, _?, _), .resolvedTab, .anchoredCurrentTab: return named
        case .windowID(let windowID, nil, let pinnedFrom):
            if profile != nil, pinnedFrom?.wasChecked(windowID: windowID, against: profile) != true {
                _ = try await resolveNativeTarget(from: named, firstMatch: firstMatch, warnWriter: warnWriter, profile: profile)
            }
            return await readWindowAnchor(windowID: windowID).map {
                .anchoredCurrentTab(windowID: windowID, tabInWindow: $0.currentTabIndex, profile: profile)
            } ?? named
        case .frontWindow:
            return try await resolveToAnchoredTarget(named, firstMatch: firstMatch, warnWriter: warnWriter, profile: profile)
        case .urlMatch, .documentIndex:
            // The list alone says which tab it is. When it has no id, one that is asked for afterwards can be that of
            // another window, and nothing would hold the address to the flag any more.
            return try await resolveToConcreteTarget(named, firstMatch: firstMatch, warnWriter: warnWriter, profile: profile)
        }
    }

    /// Runs `body`, the inside of a function that answers with text, in the tab that was marked, or nowhere (#545). What
    /// was left in the page is looked for in the same step. The tab is looked for at its place, and then among the tabs of
    /// its window that the URL flag matches or, without one, that have the address it had. One that has left the pattern
    /// is not taken.
    ///
    /// The page says that it is the marked one, so an answer of nothing is no success: a tab that is still loading runs no
    /// script. The search goes on after it.
    static func doJavaScript(_ body: String, in marked: MarkedTab) async throws -> String {
        guard let place = marked.place else {
            throw SafariBrowserError.appleScriptFailed(
                "Safari did not say which window or tab this is, so it was not marked and nothing was done: another tab could be in its place at the next step. Run the command again, or without the marker (--mark-tab, --mark-tab-persist or SAFARI_BROWSER_MARK_TAB)")
        }
        guard marked.isMarked else {
            throw SafariBrowserError.appleScriptFailed(
                "the tab gave no answer when it was to be marked, as one that is still loading does, so nothing was done. Wait until it has loaded, and run the command again")
        }
        let slot = marked.slot.reference, windowID = place.windowID
        let code = "(function(){ if (!\(slot)) return 'ELSEWHERE'; \(marked.persists ? "delete \(slot); " : "")"
            + "try { return 'HERE' + (function(){ \(body) })(); } catch (e) { return 'FAILED' + e; } })()"
        var isSilent = false
        /// What `body` answered, or nil from a page that is not the marked one, or that says nothing.
        func answer(in reply: String) throws -> String? {
            // By its bytes: an accent at the beginning of the text makes one character with the last letter of the word.
            func text(behind word: String) -> String? { reply.utf8.starts(with: word.utf8) ? String(decoding: reply.utf8.dropFirst(word.utf8.count), as: UTF8.self) : nil }
            if let answer = text(behind: "HERE") { return answer }
            if let error = text(behind: "FAILED") { throw SafariBrowserError.appleScriptFailed("JavaScript error: \(TerminalText.visible(error))") }
            if reply != "ELSEWHERE" { isSilent = true }
            return nil
        }
        /// It was found nowhere.
        func lost() -> SafariBrowserError {
            guard isSilent else { return marked.changed }
            return .appleScriptFailed("a tab that can be the marked one gave no answer, as one that is still loading does, so it is not known whether this was done in it. Look at the page before you run the command again")
        }
        func take(tab: Int) async throws -> String? {
            let target = TargetDocument.resolvedTab(windowID: windowID, tabInWindow: tab, rematch: place.matcher, profile: place.profile)
            let script = try await resolveScriptTarget(target, profile: marked.profile)
            try BlockingDialogGate.shared.throwIfBlocked(script.key)
            do {
                return try answer(in: try await dispatchJS(code, docRef: script.reference, target: target, dialogKey: script.key,
                                                           diagnosticTarget: script.diagnosticTarget, warnWriter: nil, profile: marked.profile))
            } catch let error as SafariBrowserError where isTargetDangleError(error) { return nil }
        }
        // A place that shows nothing is no error yet, so nobody reads a list of the tabs that are open.
        return try await $listsTabsOnMiss.withValue(false) {
            if let answer = try await take(tab: place.tab) { return answer }
            var urls: [String] = []
            do { urls = try await tabURLs(windowID: windowID) } catch let error as SafariBrowserError where isTargetDangleError(error) {}
            for (index, url) in urls.enumerated() where index + 1 != place.tab && (place.matcher?.matches(url) ?? (url == marked.url)) {
                if let answer = try await take(tab: index + 1) { return answer }
            }
            throw lost()
        }
    }

    /// Takes the marker pair off the title, when it has one, in one step in the page (#233): a title that was read
    /// first could change before it is written, or be written to another tab than the one it was read from.
    static func removeTitleMarker(
        target: TargetDocument, firstMatch: Bool, warnWriter: ((String) -> Void)?, profile: String?
    ) async throws {
        _ = try await doJavaScript(
            inPageWithMarker("var t = document.title; if (marked(t)) document.title = t.slice(b.length, t.length - a.length); return '';"),
            target: target, firstMatch: firstMatch, warnWriter: warnWriter, profile: profile)
    }

    /// Read `document.title` via JS, for `tab is-marked`. The user-facing `getCurrentTitle` returns Safari's window
    /// title (which prepends the macOS username), so it is NOT suitable to look for the marker.
    ///
    /// #329: the title comes back framed (`documentTitleScript`), because the
    /// daemon trims whitespace from both ends of every answer and Foundation's
    /// whitespace set includes U+200B, the marker itself: unframed, a
    /// daemon-routed read lost the marker, the restore saw "title changed" and
    /// left the marker on the tab.
    static func getDocumentTitle(
        target: TargetDocument = .frontWindow,
        firstMatch: Bool = false,
        warnWriter: ((String) -> Void)? = nil,
        profile: String? = nil
    ) async throws -> String {
        let reply = try await doJavaScript(
            documentTitleScript,
            target: target,
            firstMatch: firstMatch,
            warnWriter: warnWriter,
            profile: profile
        )
        return parseDocumentTitleReply(reply)
    }

    /// `document.title` between a fixed prefix and U+001E, so neither end of the
    /// title is an end of the answer: the stateless runner removes a trailing
    /// newline and the daemon trims all whitespace (U+001E is neither).
    static let documentTitleFramePrefix = "SBT:"
    static let documentTitleScript = "'\(documentTitleFramePrefix)' + document.title + '\\u001e'"

    /// The title inside the frame. A reply without the frame (a tab that runs no
    /// scripts answers nothing) is returned as it came, as before #329.
    /// Read by Unicode scalar: a title starting with a combining mark fuses with
    /// the prefix's colon into one `Character` (#255).
    static func parseDocumentTitleReply(_ reply: String) -> String {
        let scalars = reply.unicodeScalars
        let prefix = documentTitleFramePrefix.unicodeScalars
        guard scalars.starts(with: prefix), scalars.count > prefix.count,
              scalars.last == JSWrapper.inlineTerminator else { return reply }
        return String(String.UnicodeScalarView(scalars.dropFirst(prefix.count).dropLast()))
    }

    /// Wrapper that orchestrates the marker wrap/run/unwrap lifecycle for
    /// `--mark-tab` opt-in commands per Requirement: Ephemeral marker
    /// default. Honors three modes:
    /// - `.off`: runs `operation` directly, no title mutation
    /// - `.ephemeral`: wraps before, unwraps after (with title-race
    ///   detection on cleanup); cleanup runs on both success and error
    /// - `.persist`: wraps before, leaves marker in place at exit
    ///
    /// The operation resolves its target for itself (`exec`, whose steps can each have one of their own).
    static func markTabIfRequested<T>(
        target: TargetDocument,
        mode: TargetOptions.MarkTabMode,
        firstMatch: Bool = false,
        warnWriter: ((String) -> Void)? = nil,
        profile: String? = nil,
        operation: () async throws -> T
    ) async throws -> T {
        try await markTab(target: target, mode: mode, followed: false, firstMatch: firstMatch, warnWriter: warnWriter, profile: profile) { _ in
            try await operation()
        }
    }

    /// As `markTabIfRequested`, for an operation that goes to the tab that was marked, with
    /// `doJavaScript(_:in:)` (#545). It gets `nil` when none is.
    static func withMarkedTab<T>(
        target: TargetDocument, mode: TargetOptions.MarkTabMode, firstMatch: Bool, warnWriter: ((String) -> Void)?, profile: String?,
        operation: (MarkedTab?) async throws -> T
    ) async throws -> T {
        try await markTab(target: target, mode: mode, followed: true, firstMatch: firstMatch, warnWriter: warnWriter, profile: profile, operation: operation)
    }

    private static func markTab<T>(
        target: TargetDocument, mode: TargetOptions.MarkTabMode, followed: Bool, firstMatch: Bool,
        warnWriter: ((String) -> Void)?, profile: String?, operation: (MarkedTab?) async throws -> T
    ) async throws -> T {
        switch mode {
        case .off:
            return try await operation(nil)

        case .persist:
            // A cancelled request does not wrap a title for a caller that has gone.
            try Task.checkCancellation()
            let marked = try await putTitleMarker(
                on: target, remember: followed, persists: true, firstMatch: firstMatch, warnWriter: warnWriter, profile: profile)
            if !followed { sayWhenItWasNotMarked(marked) }
            return try await operation(marked)

        case .ephemeral:
            // As for `.persist`; the restore below still runs when the operation is cancelled.
            try Task.checkCancellation()
            let marked = try await putTitleMarker(
                on: target, remember: true, persists: false, firstMatch: firstMatch, warnWriter: warnWriter, profile: profile)
            if !followed { sayWhenItWasNotMarked(marked) }
            do {
                let result = try await operation(marked)
                await DaemonRequestContext.cleaningUp { await takeOffTitleMarker(marked) }
                return result
            } catch {
                // Cleanup runs even when the operation throws — preserve
                // the original error after best-effort restore.
                await DaemonRequestContext.cleaningUp { await takeOffTitleMarker(marked) }
                throw error
            }
        }
    }

    /// Puts the title back in the tab that was marked, if it is still the marked one: the look at the page, the check and
    /// the write are one step in the page. The tab is looked for at its place, and when that shows another page, among the
    /// tabs of its window that have the address it had or that the pattern matches: it can have moved (#476). No other
    /// title is touched, and nothing is forced: otherwise one line says so. A page that does not answer is not asked
    /// again. It never fails, since the operation is over and its outcome is that of the command.
    private static func takeOffTitleMarker(_ marked: MarkedTab) async {
        guard let place = marked.place else { return }
        let slot = marked.slot.reference
        let code = "(function(){ var s = \(slot); if (!s) return 'ELSEWHERE'; delete \(slot); "
            + "if (document.title !== s.now) return 'CHANGED'; if (s.now !== s.was) document.title = s.was; return 'RESTORED'; })()"
        /// Whether the search is over, and with what.
        func take(tab: Int) async -> Bool? {
            let target = TargetDocument.resolvedTab(windowID: place.windowID, tabInWindow: tab, rematch: nil, profile: place.profile)
            do {
                let answer = try await doJavaScript(code, target: target, profile: marked.profile)
                return answer == "RESTORED" ? true : answer == "CHANGED" ? false : nil
            } catch {
                // A place that is not there, or a page whose address changed meanwhile: it can be elsewhere.
                return (error as? SafariBrowserError).map(isTargetDangleError) == true ? nil : false
            }
        }
        func search() async -> Bool {
            if let done = await take(tab: place.tab) { return done }
            for (index, url) in ((try? await tabURLs(windowID: place.windowID)) ?? []).enumerated()
            where index + 1 != place.tab && (url == marked.url || place.matcher?.matches(url) == true) {
                if let done = await take(tab: index + 1) { return done }
            }
            return false
        }
        // A miss is no error here, so nobody reads a list of the tabs that are open (#515).
        if await !$listsTabsOnMiss.withValue(false, operation: search), marked.isMarked {
            emitDiagnosticLine("[mark-tab: title changed during operation; original not restored]", warnWriter: nil)
        }
    }

    /// The steps of `exec` run all the same: one of them can wait for the page.
    private static func sayWhenItWasNotMarked(_ marked: MarkedTab) {
        guard !marked.isMarked else { return }
        let why = marked.place == nil ? "Safari did not say which window or tab this is" : "the tab gave no answer, as one that is still loading does"
        emitDiagnosticLine("[mark-tab: \(why); its title was not marked]", warnWriter: nil)
    }

    /// Whether a target that is not found becomes the error that lists the open tabs, for which all windows are read.
    @TaskLocal private static var listsTabsOnMiss = true

    /// Read the HTML source of the target document. Document-scoped for modal bypass (#21). A tab resolved from a URL
    /// pattern is checked in the same script and looked up once more, as for its text (#476).
    static func getCurrentSource(
        target initialTarget: TargetDocument = .frontWindow,
        firstMatch: Bool = false,
        warnWriter: ((String) -> Void)? = nil,
        profile: String? = nil
    ) async throws -> String {
        var target = initialTarget
        return try await withTabRetry(following: &target, firstMatch: firstMatch, warnWriter: warnWriter, profile: profile) { target, script in
            // `get source` runs nothing in the page, so a dialog in another window does not hold it (#553).
            try await checkRegexTarget(target, docRef: script.reference, dialogKey: script.key, looksAtOtherWindows: false,
                                       diagnosticTarget: script.diagnosticTarget, warnWriter: warnWriter, profile: profile)
            return try await readProperty("source", of: script.reference, checking: target) {
                try await runTargetedAppleScript($0, target: target, profile: profile)
            }
        }
    }

    /// Reads `text` or `source`; for a command that reads the page also whether it is drawn (#321).
    private static func readProperty(_ name: String, of ref: String, checking target: TargetDocument,
                                     run: (String) async throws -> String) async throws -> String {
        guard let watch = PageVisibilityWatch.current, watch.asks else {
            return try await run(propertyReadScript(name, docRef: ref, checking: target, visibility: false))
        }
        return watch.take(try await run(propertyReadScript(name, docRef: ref, checking: target, visibility: true)))
    }

    /// The AppleScript that reads a property of a tab (pure). A tab resolved from a URL pattern is checked
    /// in the same script, as `jsDispatchScript` does (#233, #476): `text of` reads whatever page the tab
    /// shows by then. The check and the read are two Apple events, not one atomic step. With `visibility`, the state of
    /// the page follows what was read.
    static func propertyReadScript(_ name: String, docRef: String, checking target: TargetDocument?, visibility: Bool) -> String {
        var check = ""
        if case .resolvedTab(_, _, .some(let matcher), _) = target, let guardClause = urlGuardClause(for: matcher) {
            check = """

                    set _t to \(docRef)
                    \(guardClause)
                """
        }
        let read = visibility ? """
                set _r to \(name) of \(check.isEmpty ? docRef : "_t")
                \(PageVisibilityWatch.returnStatement(in: docRef))
            """ : "    get \(name) of \(check.isEmpty ? docRef : "_t")"
        let begin = visibility ? "\n    \(PageVisibilityWatch.clockStatement)\n    " + PageVisibilityWatch.addressStatement(in: docRef, captured: false) : ""
        return """
        tell application "Safari"\(begin)\(check)
        \(read)
        end tell
        """
    }

    /// The state alone, for a command whose answer cannot carry it (#321), and the address of the page that gave it:
    /// at most 2 seconds in all, both empty when they could not be read. The caller knows what the page has to be; one
    /// that knows it by a mark leaves the address out, because a daemon logs what a script answers.
    static func readVisibility(in ref: String, asking question: String = "document.visibilityState", address: Bool = true) async -> (state: String, url: String) {
        guard let reply = try? await runAppleScript("""
                  tell application "Safari"
                      with timeout of 2 seconds
                          set _v to do JavaScript "\(question.escapedForAppleScript)" in \(ref)
                          if _v is not "visible" and _v is not "hidden" then return ""
                          set _u to \(address ? "URL of \(ref)" : "\"\"")
                      end timeout
                  end tell
                  if _u is missing value then set _u to ""
                  set _v to _v & (character id 29) & _u
                  return _v
                  """, timeout: 2) else { return ("", "") }
        let parts = reply.split(separator: "\u{1D}", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
        return parts.count == 2 ? (parts[0], parts[1]) : ("", "")
    }

    // MARK: - Document / Tab Management

    struct TabInfo: Sendable {
        let index: Int
        let title: String
        let url: String
        let windowID: Int?

        init(index: Int, title: String, url: String, windowID: Int? = nil) {
            self.index = index; self.title = title; self.url = url; self.windowID = windowID
        }
    }

    /// Metadata for a Safari tab, used by `listAllDocuments()` and
    /// `DocumentsCommand` to surface targeting candidates for `--url`,
    /// `--window + --tab-in-window`, and `--document`. Tab-level source
    /// of truth per the `human-emulation` principle (tab bar is ground
    /// truth — every tab in every window is individually addressable).
    ///
    /// - `index`: 1-based global counter across all windows in (window,
    ///   tab-in-window) enumeration order. Accepted by `--document N`.
    /// - `window`: AppleScript `window N` index (1-based).
    /// - `tabInWindow`: AppleScript `tab T of window N` index (1-based).
    ///   Accepted by `--window N --tab-in-window M`.
    /// - `isCurrent`: true when this tab is the current (frontmost) tab
    ///   of its window.
    struct DocumentInfo: Sendable {
        let index: Int
        let window: Int
        let tabInWindow: Int
        let title: String
        let url: String
        let isCurrent: Bool
        /// Active Safari profile name for this tab's window: what the name
        /// of the window has in front of the title of its current tab
        /// (`<profile> — <title>`, em-dash U+2014). `nil` when nothing is
        /// in front of it (`UrlMatcher.profile`, #364).
        ///
        /// Per-window value (every tab in the same window shares the
        /// same profile);propagated by `flattenWindowsToDocuments` from
        /// `WindowInfo.profile`. Issue #47.
        let profile: String?
        let windowID: Int?

        /// Backwards-compatible initializer with `profile` defaulting
        /// to `nil`. Existing test fixtures and external callers that
        /// don't care about profile keep working without explicit
        /// `profile:` arg. Issue #47.
        init(
            index: Int,
            window: Int,
            tabInWindow: Int,
            title: String,
            url: String,
            isCurrent: Bool,
            profile: String? = nil,
            windowID: Int? = nil
        ) {
            self.index = index
            self.window = window
            self.tabInWindow = tabInWindow
            self.title = title
            self.url = url
            self.isCurrent = isCurrent
            self.profile = profile
            self.windowID = windowID
        }
    }

    /// Flatten a `[WindowInfo]` enumeration into `[DocumentInfo]` with
    /// stable global indices. Pure function — unit-testable without
    /// Safari. Respects window-then-tab ordering: window 1's tabs come
    /// before window 2's tabs. Global `index` is a 1-based counter over
    /// the flattened sequence.
    static func flattenWindowsToDocuments(_ windows: [WindowInfo]) -> [DocumentInfo] {
        var docs: [DocumentInfo] = []
        var globalIndex = 1
        for window in windows {
            for tab in window.tabs {
                docs.append(DocumentInfo(
                    index: globalIndex,
                    window: window.windowIndex,
                    tabInWindow: tab.tabIndex,
                    title: tab.title,
                    url: tab.url,
                    isCurrent: tab.isCurrent,
                    profile: window.profile,
                    windowID: window.windowID
                ))
                globalIndex += 1
            }
        }
        return docs
    }

    /// List every Safari tab across all windows. Ordering is stable:
    /// windows by ascending index, tabs within a window by ascending
    /// tab-in-window index. Backed by `listAllWindows` so that
    /// enumeration is consistent with the native-path resolver (per the
    /// `human-emulation` ground-truth requirement — `documents`
    /// subcommand and `upload --native` see the same universe of tabs).
    ///
    /// #389: for a caller that only lists (the `documents` step of `exec`), so the list is read with
    /// `listAllWindowsRereadingOnChange`, as the `documents` command reads it.
    static func listAllDocuments() async throws -> [DocumentInfo] {
        let windows = try await listAllWindowsRereadingOnChange()
        return flattenWindowsToDocuments(windows)
    }

    // MARK: - Native Path Resolver (#26)

    /// A tab within a window. Used only by `listAllWindows` /
    /// `pickNativeTarget` — distinct from the public `TabInfo` so the
    /// native-path resolver owns its own shape and `isCurrent` flag.
    struct TabInWindow: Sendable, Equatable {
        let tabIndex: Int
        let url: String
        let title: String
        let isCurrent: Bool
    }

    /// All tabs of a single Safari window, with the current-tab pointer
    /// already resolved. Produced by `listAllWindows` and consumed by
    /// `pickNativeTarget`.
    struct WindowInfo: Sendable, Equatable {
        let windowIndex: Int
        /// The current tab's index, 1…tabs.count. A window without tabs carries 1. A window with
        /// tabs but no current tab (its tab opened while the enumeration read it, #355) carries 0,
        /// never 1, so a resolver that compares a tab with this index always switches to the tab.
        let currentTabIndex: Int
        let tabs: [TabInWindow]
        /// Active Safari profile name for this window: what its `name` has
        /// in front of the title of the current tab, `<profile> — <title>`
        /// in Safari 17+ (`UrlMatcher.profile`, #364). `nil` when nothing
        /// is in front of it. Issue #47.
        let profile: String?
        /// Stable AppleScript `id` of the window (#79). Unlike
        /// `windowIndex` (a z-order position that dangles when the user
        /// clicks another window), the id stays fixed for the window's
        /// lifetime, so `tab T of window id W` references survive z-order
        /// churn. `nil` when the enumeration carried `missing value` (Safari answered `missing value` for the id, or a window with no tabs whose id could not be read); since #355 a record that is not six elements fails the enumeration.
        let windowID: Int?

        /// Backwards-compatible initializer with `profile` / `windowID`
        /// defaulting to `nil`. Existing test fixtures and callers that
        /// don't care about them keep working without explicit args.
        init(
            windowIndex: Int,
            currentTabIndex: Int,
            tabs: [TabInWindow],
            profile: String? = nil,
            windowID: Int? = nil
        ) {
            self.windowIndex = windowIndex
            self.currentTabIndex = currentTabIndex
            self.tabs = tabs
            self.profile = profile
            self.windowID = windowID
        }
    }

    /// Output of the native-path resolver. `windowIndex` is the Safari
    /// AppleScript `window N` index. `tabIndexInWindow` is `nil` when no
    /// tab switch is needed — either the target is already the current
    /// tab, or the target request didn't specify a tab (`.frontWindow` /
    /// `.windowIndex`). The native `upload` paths and `pdf` make that tab
    /// current before raising / keystroking (`bringTabForwardStatements`).
    struct ResolvedWindowTarget: Sendable, Equatable {
        let windowIndex: Int
        let tabIndexInWindow: Int?
        /// Stable AppleScript window id of the resolved window (#79).
        /// `nil` when the enumeration carried no id (`missing value`) or targets resolved
        /// without enumeration — reference production falls back to the
        /// positional form.
        let windowID: Int?
        /// Concrete tab index of the resolved match (#79) — set even
        /// when the match is the window's current tab (where
        /// `tabIndexInWindow` collapses to nil because no tab switch is
        /// needed). Identity-anchored references need the concrete
        /// index; without it the ref would track the user's tab
        /// switching via `current tab`.
        let anchorTabIndex: Int?
        /// The address of the tab a URL target matched, as this resolution read it (#241).
        let address: String?

        /// Backwards-compatible initializer — existing construction
        /// sites and test fixtures that don't carry identity fields
        /// keep working unchanged.
        init(
            windowIndex: Int,
            tabIndexInWindow: Int?,
            windowID: Int? = nil,
            anchorTabIndex: Int? = nil,
            address: String? = nil
        ) {
            self.windowIndex = windowIndex
            self.tabIndexInWindow = tabIndexInWindow
            self.windowID = windowID
            self.anchorTabIndex = anchorTabIndex
            self.address = address
        }
    }

    /// Pure resolver core. Maps a `TargetDocument` to a concrete
    /// `ResolvedWindowTarget` given a pre-enumerated list of Safari
    /// windows. All AppleScript I/O happens in `listAllWindows`; this
    /// function is fully unit-testable without a live Safari
    /// (WindowIndexResolverTests).
    ///
    /// Fail-closed on ambiguity: `.urlContains` matches > 1 window throw
    /// `ambiguousWindowMatch` rather than silently picking one (#26
    /// design decision: Multi-match fail-closed with `ambiguousWindowMatch`
    /// error — deterministic behavior is worth more to automation than
    /// convenience of first-match).
    ///
    /// `profile` (Issue #47) is an optional pre-filter applied **before**
    /// the switch on `TargetDocument`. When set, only windows whose
    /// `WindowInfo.profile` equals the argument are considered candidates;
    /// the rest are dropped from the local `candidates` array. `nil` (the
    /// default) preserves legacy behavior — every window is a candidate.
    /// Filtering at this single chokepoint keeps `TargetDocument` enum
    /// shape unchanged (5+ existing switch sites are unaffected).
    ///
    /// - Throws: `SafariBrowserError.documentNotFound` for zero matches
    ///   or out-of-range index. Error pattern includes `(profile: "X")`
    ///   suffix when a profile filter is active so the user sees which
    ///   filter dropped the match. `SafariBrowserError.ambiguousWindowMatch`
    ///   for multi-match URL patterns (filtered candidate set).
    static func pickNativeTarget(
        _ target: TargetDocument,
        in windows: [WindowInfo],
        profile: String? = nil
    ) throws -> ResolvedWindowTarget {
        // Apply profile filter at the entry, before the case-by-case
        // resolution logic. nil = legacy behavior (all windows count).
        // #352: a window id is checked against the profile by `checkWindowID`,
        // whose miss names only that profile's windows.
        if case .windowID(let windowID, _, let pinnedFrom) = target, let profile {
            try checkWindowID(windowID, profile: profile, in: windows, pinnedFrom: pinnedFrom)
        }
        let candidates: [WindowInfo]
        if let profile = profile {
            candidates = windows.filter { $0.profile == profile }
            if candidates.isEmpty {
                // #362 verify F2: every window listed belongs to another profile, so a Safari number copied
                // into `--window N --profile <that profile>` counts that profile's windows and can select
                // another one. Each entry also names its window's id, which selects it with or without
                // `--profile`; `targetingHint` gives this miss its own hint, keyed on the pattern.
                // #374: the id note comes before the bracketed profile. The profile is parsed from the window
                // name, so it can hold any text a page title holds; everything before the bracket is written
                // here from numbers, and that is the part `profileMissHint` reads the id from.
                let available = windows.map { w -> String in
                    let cur = w.tabs.first(where: { $0.isCurrent }).map { URLText.redactURL($0.url) } ?? "(unknown)"
                    let p = w.profile ?? SafariBrowserError.noProfileLabel
                    return "\(entryLabel(window: w.windowIndex, tab: nil, windowID: w.windowID, scoped: true)) [\(p)]: \(cur)"
                }
                throw SafariBrowserError.documentNotFound(
                    pattern: SafariBrowserError.profileMissPrefix + profile + "\")",
                    availableDocuments: available
                )
            }
        } else {
            candidates = windows
        }
        return try pickNativeTargetCore(target, in: candidates, scope: profile)
    }

    /// #352: the window whose stable AppleScript id is `windowID`, among the
    /// windows of `profile` when one is given. Fails closed with
    /// `documentNotFound` when no such window exists or it belongs to another
    /// profile; the listing names only the windows that were candidates, so a
    /// profile mismatch never prints another profile's tab URLs.
    @discardableResult
    static func checkWindowID(
        _ windowID: Int, profile: String?, in windows: [WindowInfo], pinnedFrom: PinnedFrom? = nil
    ) throws -> WindowInfo {
        let candidates = profile.map { p in windows.filter { $0.profile == p } } ?? windows
        if let window = candidates.first(where: { $0.windowID == windowID }) { return window }
        let scope = profile.map { " (profile: \"\($0)\")" } ?? ""
        // #354: a window id read from `--window N` at command start is named by that N.
        let named = windowIDDescription(windowID, tab: nil, pinnedFrom: pinnedFrom)
        if let profile, candidates.isEmpty {
            // Not the generic profile-miss listing, which names every other
            // profile's windows and tabs.
            throw SafariBrowserError.documentNotFound(
                pattern: "\(named)\(scope)",
                availableDocuments: ["(no window of profile \"\(profile)\" is open)"])
        }
        guard profile != nil else {
            // An id names one window: no other window's tab is listed for it.
            throw SafariBrowserError.documentNotFound(
                pattern: named, availableDocuments: [windowIDMissNote(pinnedFrom: pinnedFrom, tabs: false)])
        }
        throw SafariBrowserError.documentNotFound(
            pattern: "\(named)\(scope)",
            availableDocuments: windowIDCandidateEntries(candidates))
    }

    /// Inner core (private) — unchanged switch logic operating on the
    /// already-filtered candidate list. Extracted so the entry point's
    /// profile-filter responsibility stays separate from per-case
    /// resolution details. Issue #47.
    /// Available-window summary for the ordinal-addressed cases
    /// (`.windowIndex` / `.windowTab`), whose `pattern` quotes the
    /// ordinal the caller typed. Labelling the list by Safari's own
    /// window index while the pattern quotes an ordinal produced
    /// self-contradictory errors once the two could diverge — "window 4
    /// not found" printed directly above "window 4: https://…". Label by
    /// the same ordinal the pattern uses, and name Safari's index only
    /// when a profile filter makes them differ.
    private static func candidateSummary(_ windows: [WindowInfo]) -> [String] {
        windows.enumerated().map { (offset, w) -> String in
            let ordinal = offset + 1
            let label = ordinal == w.windowIndex
                ? "window \(ordinal)"
                : "window \(ordinal) (Safari window \(w.windowIndex))"
            guard !w.tabs.isEmpty else { return "\(label): (0 tabs)" }
            let cur = w.tabs.first(where: { $0.isCurrent }).map { URLText.redactURL($0.url) } ?? "(unknown)"
            return "\(label): \(cur)"
        }
    }

    /// Every tab of `windows`, or of `profile`'s windows when a resolved target carries one. `scope` is the
    /// profile the resolver already narrowed `windows` to, if any.
    private static func listing(_ windows: [WindowInfo], within profile: String?, scope: String?) -> [String] {
        let scoped = windows.filter { profile == nil || $0.profile == profile }
        if let profile, scoped.isEmpty { return ["(no window of profile \"\(profile)\" is open)"] }
        let named = (profile ?? scope) != nil
        return orNote(scoped.flatMap { w in
            w.tabs.map {
                "\(entryLabel(window: w.windowIndex, tab: $0.tabIndex, windowID: w.windowID, scoped: named)): \(URLText.redactURL($0.url))"
            }
        }, scope: profile ?? scope)
    }

    /// #373: what a listing narrowed by `--profile` says when it has no tab to name. An empty listing renders as
    /// `(no Safari documents are currently open)`, a claim nobody checked: Safari has windows open, that
    /// profile's among them. The note says what the enumeration found, and is built here, at the producers,
    /// like every entry (#227). Every caller has a window of `profile` in hand when it uses it.
    static func noTabNote(profile: String) -> String {
        "(no window of profile \"\(profile)\" has a tab)"
    }

    /// #373: the same for a listing of one window's tabs, when that window has none.
    static let windowWithoutTabsNote = "(the window has no tabs)"

    /// #373: `entries`, or, when there is none and the listing is narrowed by the profile `scope`, the one note
    /// that says so: about the one window the listing is of (`oneWindow`), or about the profile's windows.
    /// Without a profile an empty listing stays empty, as before.
    private static func orNote(_ entries: [String], scope: String?, oneWindow: Bool = false) -> [String] {
        guard let scope, entries.isEmpty else { return entries }
        return [oneWindow ? windowWithoutTabsNote : noTabNote(profile: scope)]
    }

    /// #362: the label of an entry in a `documentNotFound` listing. The numbers stay Safari's own, the ones
    /// `documents` prints (document-listing, "Discovery aid"). A listing narrowed by a profile also names
    /// each window's id: with `--profile`, `--window N` counts only that profile's windows, so a Safari
    /// number copied into it can select another window, while `--window-id W` selects the listed one with
    /// or without `--profile`. A record without an id (`missing value`) has no id, and its label says so. Built here, at the
    /// producers, because a daemon prints the payload, not the rendered message (#227).
    static func entryLabel(window: Int, tab: Int?, windowID: Int?, scoped: Bool) -> String {
        let label = tab.map { "window \(window) tab \($0)" } ?? "window \(window)"
        guard scoped else { return label }
        return label + " " + windowIDNote(windowID)
    }

    /// #362: how a listing entry names its window's id, `(window id 4711)`, or says that the enumeration record
    /// has none, `(no window id)`; `SafariBrowserError.listingWindowIDs` reads these two spellings.
    static func windowIDNote(_ windowID: Int?) -> String {
        guard let windowID, windowID > 0 else { return "(no window id)" }
        return "(window id \(windowID))"
    }

    private static func pickNativeTargetCore(
        _ target: TargetDocument,
        in windows: [WindowInfo],
        scope: String? = nil
    ) throws -> ResolvedWindowTarget {
        // #362: `scope` is the profile `windows` was narrowed to; its listings name window ids.
        let scoped = scope != nil
        switch target {
        case .frontWindow:
            // Trivial case — skipped by the async orchestrator anyway,
            // but covered here so the pure function is total over all
            // TargetDocument cases.
            //
            // Issue #47 fix: when called via pickNativeTarget(profile:),
            // `windows` here is the post-filter candidate list, not all
            // Safari windows. Returning a hardcoded `windowIndex: 1`
            // would refer to Safari's actual W1 — which may not even
            // belong to the requested profile. Use the first candidate's
            // own AppleScript index instead. Empty windows is impossible
            // when called from pickNativeTarget (the caller throws
            // documentNotFound on empty filter result), but defend with
            // a fallback to preserve totality of this pure function.
            guard let first = windows.first else {
                return ResolvedWindowTarget(windowIndex: 1, tabIndexInWindow: nil)
            }
            return ResolvedWindowTarget(windowIndex: first.windowIndex, tabIndexInWindow: nil, windowID: first.windowID)

        case .resolvedTab(let windowID, let tab, _, let carried),
             .anchoredCurrentTab(let windowID, let tab, let carried):
            // Already-concrete identity target (#79) re-entering the
            // resolver (defensive totality — production flows render it
            // directly via resolveDocumentReference). Map the stable id
            // back to the current z-order index; a missing id means the
            // window closed since resolution.
            guard let window = windows.first(where: { $0.windowID == windowID }) else {
                throw SafariBrowserError.documentNotFound(
                    pattern: "window id \(windowID) tab \(tab)",
                    availableDocuments: listing(windows, within: carried, scope: scope)
                )
            }
            return ResolvedWindowTarget(
                windowIndex: window.windowIndex,
                tabIndexInWindow: window.currentTabIndex == tab ? nil : tab,
                windowID: windowID,
                anchorTabIndex: tab
            )

        case .windowID(let windowID, let tab, let pinnedFrom):
            // #352: by stable id only — a missing id is an error, never the
            // front window. `windows` is already the profile's candidates.
            let window = try checkWindowID(windowID, profile: nil, in: windows, pinnedFrom: pinnedFrom)
            if let tab, tab < 1 || tab > window.tabs.count {
                throw SafariBrowserError.documentNotFound(
                    pattern: windowIDDescription(windowID, tab: tab, pinnedFrom: pinnedFrom),
                    availableDocuments: orNote(window.tabs.map {
                        "window id \(windowID) tab \($0.tabIndex): \(URLText.redactURL($0.url))"
                    }, scope: scope, oneWindow: true)
                )
            }
            // No anchor without `--tab-in-window`: the target is the window's
            // current tab at each Apple event, `document of window id W`, as
            // for `--window N --profile`; pinning the index the enumeration
            // saw would silently follow a position instead.
            return ResolvedWindowTarget(
                windowIndex: window.windowIndex,
                tabIndexInWindow: tab.flatMap { $0 == window.currentTabIndex ? nil : $0 },
                windowID: windowID,
                anchorTabIndex: tab
            )

        case .windowIndex(let n):
            if n < 1 || n > windows.count {
                throw SafariBrowserError.documentNotFound(
                    pattern: "window \(n)",
                    availableDocuments: candidateSummary(windows)
                )
            }
            // Issue #47 fix: `n` is 1-based into the (possibly filtered)
            // candidate list, NOT into Safari's full window collection.
            // Map back to the candidate's actual AppleScript window
            // index so `--window 1 --profile X` lands on profile X's
            // first window even if it's Safari's W3.
            return ResolvedWindowTarget(
                windowIndex: windows[n - 1].windowIndex,
                tabIndexInWindow: nil,
                windowID: windows[n - 1].windowID
            )

        case .documentIndex(let n):
            // Guard against .documentIndex(0) / negative — would land on
            // tabs[-1] once `remaining <= window.tabs.count` was trivially
            // true. `TargetOptions.validate()` already rejects <= 0 at the
            // CLI layer, but this function is a public pure entry point
            // that tests and future callers can exercise directly, so
            // surface a clean `documentNotFound` here rather than
            // trapping.
            if n < 1 {
                throw SafariBrowserError.documentNotFound(
                    pattern: "document \(n)",
                    availableDocuments: orNote(windows.flatMap { w in
                        w.tabs.map {
                            "\(entryLabel(window: w.windowIndex, tab: $0.tabIndex, windowID: w.windowID, scoped: scoped)): \(URLText.redactURL($0.url))"
                        }
                    }, scope: scope)
                )
            }
            // Map flat document index → (window, tab in window) by
            // walking windows in index order and counting tabs. We treat
            // `--document N` as "the N-th tab across all windows in
            // spatial/window-index order", which is more predictable
            // for automation than Safari's MRU-ordered document
            // collection. For users who need Safari's exact document-
            // index semantics, the JS path (document-scoped AppleScript
            // via TargetOptions.resolve) retains the original behavior.
            var remaining = n
            for window in windows {
                if remaining <= window.tabs.count {
                    let tab = window.tabs[remaining - 1]
                    return ResolvedWindowTarget(
                        windowIndex: window.windowIndex,
                        tabIndexInWindow: tab.isCurrent ? nil : tab.tabIndex,
                        windowID: window.windowID,
                        anchorTabIndex: tab.tabIndex
                    )
                }
                remaining -= window.tabs.count
            }
            let totalTabs = windows.reduce(0) { $0 + $1.tabs.count }
            let availableSummary = windows.map { w -> String in
                let cur = w.tabs.first(where: { $0.isCurrent }).map { URLText.redactURL($0.url) } ?? "(unknown)"
                return "\(entryLabel(window: w.windowIndex, tab: nil, windowID: w.windowID, scoped: scoped)): \(cur) (\(w.tabs.count) tab(s))"
            }
            throw SafariBrowserError.documentNotFound(
                pattern: "document \(n) (only \(totalTabs) tab(s) available)",
                availableDocuments: availableSummary
            )

        case .urlMatch(let matcher):
            var matches: [(windowIndex: Int, tabIndex: Int, url: String, isCurrent: Bool)] = []
            for window in windows {
                for tab in window.tabs where matcher.matches(tab.url) {
                    matches.append((
                        windowIndex: window.windowIndex,
                        tabIndex: tab.tabIndex,
                        url: tab.url,
                        isCurrent: tab.isCurrent
                    ))
                }
            }

            if matches.isEmpty {
                let allUrls = windows.flatMap { w in
                    w.tabs.map {
                        "\(entryLabel(window: w.windowIndex, tab: $0.tabIndex, windowID: w.windowID, scoped: scoped)): \(URLText.redactURL($0.url))"
                    }
                }
                throw SafariBrowserError.documentNotFound(
                    pattern: matcher.description,
                    availableDocuments: orNote(allUrls, scope: scope)
                )
            }

            if matches.count > 1 {
                throw SafariBrowserError.ambiguousWindowMatch(
                    pattern: matcher.description,
                    matches: matches.map { (windowIndex: $0.windowIndex, tabIndex: $0.tabIndex, url: URLText.redactURL($0.url)) },
                    // #370: candidates narrowed by a profile carry their windows' ids, because with
                    // `--profile` the Safari numbers above are not what `--window N` takes.
                    windowIDs: scoped ? matches.map { match in
                        windows.first(where: { $0.windowIndex == match.windowIndex })?.windowID
                    } : nil
                )
            }

            let match = matches[0]
            return ResolvedWindowTarget(
                windowIndex: match.windowIndex,
                tabIndexInWindow: match.isCurrent ? nil : match.tabIndex,
                windowID: windows.first(where: { $0.windowIndex == match.windowIndex })?.windowID,
                anchorTabIndex: match.tabIndex,
                address: match.url
            )

        case .windowTab(let w, let t):
            // Composite (window, tab-in-window) — same-URL escape hatch
            // (issue #28 gap #2). TargetOptions.validate() rejects
            // solo --tab-in-window and non-positive indices at the CLI,
            // but this pure function is a public entry point so it
            // still defends against bad inputs.
            if w < 1 || w > windows.count {
                throw SafariBrowserError.documentNotFound(
                    pattern: "window \(w) tab \(t)",
                    availableDocuments: candidateSummary(windows)
                )
            }
            let window = windows[w - 1]
            if t < 1 || t > window.tabs.count {
                let availableSummary = window.tabs.map { tab in
                    "\(entryLabel(window: window.windowIndex, tab: tab.tabIndex, windowID: window.windowID, scoped: scoped)): \(URLText.redactURL(tab.url))"
                }
                throw SafariBrowserError.documentNotFound(
                    pattern: "window \(w) tab \(t) (window has \(window.tabs.count) tab(s))",
                    availableDocuments: orNote(availableSummary, scope: scope, oneWindow: true)
                )
            }
            let tab = window.tabs[t - 1]
            // Issue #47 fix: `w` is 1-based into the (possibly filtered)
            // candidate list, `t` is 1-based into the candidate window's
            // own tabs array. Map back to the candidate's actual
            // AppleScript window + tab index so `--window 1
            // --tab-in-window 2 --profile X` resolves correctly even
            // when the filter shrunk a 5-window Safari to a single
            // candidate at original index 3.
            return ResolvedWindowTarget(
                windowIndex: window.windowIndex,
                tabIndexInWindow: tab.isCurrent ? nil : tab.tabIndex,
                windowID: window.windowID,
                anchorTabIndex: tab.tabIndex
            )
        }
    }

    /// Resolve a physical target and probe its stable identity. Positional
    /// windows use a bounded ID lookup; tab/URL/profile targets enumerate.
    ///
    /// Stateless — no caching between calls (#26 design decision:
    /// Stateless resolver — no cache). Safari's window state may change
    /// between invocations, and the AppleScript enumeration cost is
    /// dominated by roundtrip fixed overhead, not work, so caching
    /// trades very little for a real correctness risk.
    static func resolveNativeTarget(
        from target: TargetDocument,
        firstMatch: Bool = false,
        warnWriter: ((String) -> Void)? = nil,
        profile: String? = nil,
        probeDialog: Bool = true
    ) async throws -> ResolvedWindowTarget {
        return try await PerformanceTrace.spanAsync(.nativeTarget) {
            let resolved: ResolvedWindowTarget
            if profile != nil {
                resolved = try resolveNativeTargetInWindows(target, windows: await listAllWindows(),
                    firstMatch: firstMatch, warnWriter: warnWriter, profile: profile)
            } else {
                switch target {
                case .frontWindow:
                    resolved = ResolvedWindowTarget(windowIndex: 1, tabIndexInWindow: nil,
                                                    windowID: await readWindowID(index: 1))
                case .windowIndex(let index):
                    resolved = ResolvedWindowTarget(windowIndex: index, tabIndexInWindow: nil,
                                                    windowID: await readWindowID(index: index))
                case .windowID(let windowID, nil, let pinnedFrom?):
                    // #354 verify F21: an id `pinWindowAtStart` read needs only its position, which one small
                    // query gives; enumerating every tab of every window would cost what `.windowIndex` never did.
                    resolved = ResolvedWindowTarget(
                        windowIndex: try await readWindowIndex(windowID: windowID, pinnedFrom: pinnedFrom),
                        tabIndexInWindow: nil, windowID: windowID)
                case .urlMatch, .documentIndex, .windowTab, .resolvedTab, .anchoredCurrentTab, .windowID:
                    resolved = try resolveNativeTargetInWindows(target, windows: await listAllWindows(),
                        firstMatch: firstMatch, warnWriter: warnWriter, profile: profile)
                }
            }
            if probeDialog { BlockingDialogGate.shared.check(windowKey(for: resolved)) }
            return resolved
        }
    }

    /// Pure extraction of the post-enumeration branch in
    /// `resolveNativeTarget`. Exposed so tests can exercise the
    /// `pickNativeTarget` + `pickFirstMatchFallback` dispatch on a
    /// stubbed `[WindowInfo]` without touching AppleScript. Real code
    /// should call `resolveNativeTarget`; this helper exists for the
    /// `url-matching-pipeline` plumbing integration test.
    static func resolveNativeTargetInWindows(
        _ target: TargetDocument,
        windows: [WindowInfo],
        firstMatch: Bool = false,
        warnWriter: ((String) -> Void)? = nil,
        profile: String? = nil
    ) throws -> ResolvedWindowTarget {
        do {
            return try pickNativeTarget(target, in: windows, profile: profile)
        } catch let error as SafariBrowserError {
            // --first-match opt-in: recover from ambiguousWindowMatch
            // on `.urlMatch` by selecting the first match in
            // (window, tab) order, emitting a stderr warning that
            // lists all candidates. Only urlMatch supports this
            // fallback — documentIndex / windowTab ambiguity is a
            // structural bug, not user-chosen disambiguation.
            if firstMatch,
               case .urlMatch(let matcher) = target,
               case .ambiguousWindowMatch = error {
                return try pickFirstMatchFallback(
                    matcher: matcher,
                    in: windows,
                    warnWriter: warnWriter,
                    profile: profile
                )
            }
            throw error
        }
    }

    /// First-match opt-in helper. Scans windows in (windowIndex,
    /// tabIndex) order, returns the first tab whose URL satisfies
    /// `matcher`. When more than one match exists, emits a stderr
    /// warning via `warnWriter` listing every candidate so the user
    /// can audit which tab was chosen. Pure — the warning emission is
    /// injected so tests can capture without touching stderr.
    static func pickFirstMatchFallback(
        matcher: UrlMatcher,
        in windows: [WindowInfo],
        warnWriter: ((String) -> Void)? = nil,
        profile: String? = nil
    ) throws -> ResolvedWindowTarget {
        // Apply profile filter (Issue #47) before searching for matches.
        // Without this, the --first-match fallback path would silently
        // bypass --profile and pick a tab from the wrong profile.
        let candidates: [WindowInfo] = profile.map { p in
            windows.filter { $0.profile == p }
        } ?? windows
        var matches: [(windowIndex: Int, tab: TabInWindow)] = []
        for window in candidates {
            for tab in window.tabs where matcher.matches(tab.url) {
                matches.append((window.windowIndex, tab))
            }
        }
        guard let first = matches.first else {
            let allUrls = windows.flatMap { w in
                w.tabs.map { "window \(w.windowIndex) tab \($0.tabIndex): \(URLText.redactURL($0.url))" }
            }
            throw SafariBrowserError.documentNotFound(
                pattern: matcher.description,
                availableDocuments: allUrls
            )
        }
        if matches.count > 1 {
            let summary = matches.map { m in
                "  window \(m.windowIndex) tab \(m.tab.tabIndex): \(URLText.redactURL(m.tab.url))"
            }.joined(separator: "\n")
            let msg = "warning: --first-match resolved '\(matcher.description)' to "
                + "window \(first.windowIndex) tab \(first.tab.tabIndex) "
                + "(of \(matches.count) matches):\n\(summary)\n(\(URLText.shortenedNote))\n"
            warnWriter?(msg)
        }
        return ResolvedWindowTarget(
            windowIndex: first.windowIndex,
            tabIndexInWindow: first.tab.isCurrent ? nil : first.tab.tabIndex,
            windowID: candidates.first(where: { $0.windowIndex == first.windowIndex })?.windowID,
            anchorTabIndex: first.tab.tabIndex,
            address: first.tab.url
        )
    }

    /// Enumerate every Safari window with its tabs in a single AppleScript
    /// round trip. Exposed for unit-testing the script's structure
    /// (`ZeroTabWindowGuardTests`, `WindowEnumerationBatchingTests`); live
    /// execution is E2E-only.
    ///
    /// #355: the script returns an AppleScript list, one item per window:
    /// `{w, winID, winName, currentIdx, urls, names}`. It used to join every
    /// tab's fields into text with GS (U+001D) and RS (U+001E); page titles and
    /// window names keep those characters on a real Safari, so a page could
    /// forge rows, profiles and window ids. Now page text is only ever an
    /// AppleScript text value inside the list: the script never joins,
    /// replaces or reads its characters one by one, and its cost is linear in
    /// the titles' length. Page text is only compared, whole, inside
    /// `considering case`: the two URL lists (Verify R2) and the two names of a
    /// window (#364). Nothing is built from it (#379). `listAllWindows` receives the list as AppleScript source form
    /// (`osascript -s s` on the stateless path; the daemon converts the
    /// descriptor to the same text) and `decodeWindowEnumeration` checks its
    /// shape. Measurements: openspec change `structured-window-enumeration`,
    /// design.md.
    ///
    /// Performance: O(1) AppleScript round trips regardless of window / tab
    /// count, vs. the naive per-tab query approach which would dominate upload
    /// latency (10 windows × 5 tabs ≈ 70 round trips).
    ///
    /// #85: a window with 0 tabs has no `current tab`; reading it raises
    /// AppleScript -1728. We count tabs FIRST and skip only the tab-level
    /// reads, so one empty window (e.g. a freshly-opened profile window) can't
    /// blow up the whole enumeration that every window-targeting command
    /// depends on.
    ///
    /// The window itself is still emitted, as a tab-less shell record
    /// (current tab 0, empty lists) on the guard's else path. Do not
    /// "simplify" that branch away: dropping 0-tab windows makes the
    /// enumeration sparse, and the positional lookups in `pickNativeTargetCore`
    /// then resolve `--window N` to the wrong Safari window instead of failing
    /// loudly (#88 verify round 1). The shell record carries the same six
    /// elements as the window record — a dropped or shifted element silently
    /// strips the window's profile (#88 verify round 2), and the decoder
    /// rejects any other count.
    static let listAllWindowsScript = """
        tell application "Safari"
            set windowCount to count of windows
            set output to {}
            repeat with w from 1 to windowCount
                -- #379: the window's id is read first, and every later read
                -- names the window by that id. Read by position, a window
                -- raised between two reads paired one window's id with
                -- another's name (its profile) or tabs. Only the id read
                -- uses the position w. A window whose first id read raised
                -- is counted by position; with tabs, its id is read again
                -- without `try` (a read that raises fails the enumeration
                -- as it did before #379) and, when that gives an id, its
                -- tabs are counted again by the id. A window that still has
                -- no id (Safari answered `missing value`, or a 0-tab window
                -- whose id read raised) is read by position, as before #379.
                set winID to missing value
                try
                    set winID to id of window w
                end try
                if winID is missing value then
                    set tabCount to count of tabs of window w
                else
                    set tabCount to count of tabs of window id winID
                end if
                if tabCount > 0 then
                    if winID is missing value then
                        set winID to id of window w
                        if winID is not missing value then set tabCount to count of tabs of window id winID
                    end if
                end if
                if tabCount > 0 and winID is missing value then
                    -- Safari answered `missing value` for the id of a window
                    -- with tabs: no id to name it by, so it is read by
                    -- position, as before #379, with the same batched reads
                    -- and guard as a window read by its id (#180, Verify R2).
                    -- A window raised between two of these reads can still
                    -- lend this record its name or tabs.
                    -- #364: read again when something changed, as below.
                    set got to missing value
                    repeat with reading from 1 to 3
                        try
                            set winName to name of window w
                            set currentIdx to index of current tab of window w
                            set urls to {}
                            set names to {}
                            set stable to false
                            repeat 2 times
                                try
                                    set urls to URL of every tab of window w
                                    set names to name of every tab of window w
                                    set urls2 to URL of every tab of window w
                                    if (count of urls) is tabCount and (count of names) is tabCount then
                                        considering case
                                            if urls = urls2 then set stable to true
                                        end considering
                                    end if
                                end try
                                if stable then exit repeat
                            end repeat
                            if not stable then
                                set urls to {}
                                set names to {}
                                repeat with t from 1 to tabCount
                                    set end of urls to (URL of tab t of window w)
                                    set end of names to (name of tab t of window w)
                                end repeat
                            end if
                            set got to {winName, currentIdx, urls, names}
                            set winName2 to name of window w
                            set currentIdx2 to index of current tab of window w
                            considering case
                                if winName = winName2 and currentIdx = currentIdx2 then exit repeat
                            end considering
                            if reading is 3 then exit repeat
                            set tabCount to count of tabs of window w
                            if tabCount is 0 then exit repeat
                        on error msg number code
                            if got is missing value then error msg number code
                            exit repeat
                        end try
                    end repeat
                    set {winName, currentIdx, urls, names} to got
                    set end of output to {w, winID, winName, currentIdx, urls, names}
                else if tabCount > 0 then
                    -- #364: the name holds the title of the current tab. The name
                    -- and the number of that tab are read first, and again after
                    -- the titles. When one of them changed, the page changed its
                    -- title, another tab came to the front or the tabs were moved,
                    -- and the title that is taken off the name could be another
                    -- one. Three readings at most. Once one is complete, it stays
                    -- when a later read fails: the window may be gone by then.
                    -- When it was not the last one, the windows behind it moved
                    -- up: one of them is left out, the read of the last position
                    -- fails, and the listing with it (#537).
                    set got to missing value
                    repeat with reading from 1 to 3
                        try
                            -- Window-level title carries the profile prefix
                            -- (e.g. "個人 — Plaud Web") on Safari 17+ multi-profile
                            -- setups. Per-tab `name of tab` does NOT include the
                            -- prefix, so we read the window name once per window.
                            -- `missing value` is left for the decoder (→ "").
                            set winName to name of window id winID
                            set currentIdx to index of current tab of window id winID
                            -- #180: read every tab's URL / name with batched Apple
                            -- events per window instead of two per tab (109 tabs:
                            -- ~218 events → 3 per window in the common case, at most
                            -- 6 before the per-tab fallback; 2.6–4.9 s → 0.4–1.0 s
                            -- standalone, identical output). The per-tab loop survives only as the
                            -- fallback: a whole-window read that raises (a tab
                            -- mid-load / ghost tab) or comes back a different length
                            -- than tabCount (a tab closed between the two reads)
                            -- refills per tab — and then fails on the exact tab, as
                            -- the enumeration did before #180.
                            -- Verify R2: the URL list is read again after the names; a
                            -- same-count change between the two reads (one tab closed
                            -- and another opened, a tab dragged) would otherwise pair
                            -- a URL with another tab's title. Two attempts, then the
                            -- per-tab loop.
                            set urls to {}
                            set names to {}
                            set stable to false
                            repeat 2 times
                                try
                                    set urls to URL of every tab of window id winID
                                    set names to name of every tab of window id winID
                                    set urls2 to URL of every tab of window id winID
                                    if (count of urls) is tabCount and (count of names) is tabCount then
                                        considering case
                                            if urls = urls2 then set stable to true
                                        end considering
                                    end if
                                end try
                                if stable then exit repeat
                            end repeat
                            if not stable then
                                set urls to {}
                                set names to {}
                                repeat with t from 1 to tabCount
                                    set end of urls to (URL of tab t of window id winID)
                                    set end of names to (name of tab t of window id winID)
                                end repeat
                            end if
                            set got to {winName, currentIdx, urls, names}
                            set winName2 to name of window id winID
                            set currentIdx2 to index of current tab of window id winID
                            considering case
                                if winName = winName2 and currentIdx = currentIdx2 then exit repeat
                            end considering
                            if reading is 3 then exit repeat
                            set tabCount to count of tabs of window id winID
                            if tabCount is 0 then exit repeat
                        on error msg number code
                            if got is missing value then error msg number code
                            exit repeat
                        end try
                    end repeat
                    -- #355: the lists go into the record as they are; no
                    -- per-tab step touches a URL or a name.
                    set {winName, currentIdx, urls, names} to got
                    set end of output to {w, winID, winName, currentIdx, urls, names}
                else
                    -- Tab-less shell record (index 0, empty lists). A
                    -- 0-tab window must still occupy its slot: dropping it
                    -- entirely makes the enumeration sparse, and the
                    -- positional lookups in pickNativeTargetCore then resolve
                    -- `--window N` to the wrong Safari window instead of
                    -- failing loudly. The name read stays defensive — a ghost
                    -- window that cannot answer it degrades to an anonymous
                    -- slot (`missing value`) rather than killing enumeration.
                    -- With an id it is read by the id (#379); without one,
                    -- by the position, as before.
                    set winName to missing value
                    try
                        if winID is missing value then
                            set winName to name of window w
                        else
                            set winName to name of window id winID
                        end if
                    end try
                    set end of output to {w, winID, winName, 0, {}, {}}
                end if
            end repeat
            return output
        end tell
        """

    /// The windows and tabs Safari has open, in Safari's window order. The script's list arrives as
    /// AppleScript source form on both execution paths and is checked by
    /// `decodeWindowEnumeration` (#355), which fails the command rather than return rows from a
    /// list the script cannot have produced.
    static func listAllWindows() async throws -> [WindowInfo] {
        let text = try await runAppleScriptSourceForm(listAllWindowsScript)
        return try decodeWindowEnumeration(text)
    }

    /// How many times `listAllWindowsRereadingOnChange` reads the list before it gives up.
    static let listingReadAttempts = 3

    /// #389: `listAllWindows`, read again when the list changed while it was being read.
    ///
    /// `listAllWindowsScript` counts a window's tabs before each reading of it. A tab that closes after that leaves
    /// the count one too high: both whole-window reads come back shorter than the count and are refused, and the
    /// per-tab fallback then asks for a tab that is no longer there. Safari answers -1719 (an index past what is left)
    /// or -1728 (an object it cannot get). A second run reads a fresh count, so the answer is to read the whole
    /// list again, not to drop a row from a list whose other rows were read around the change. A list in which
    /// one window was read twice (`windowsChanged`: a window opened or was raised during the read) is read again
    /// for the same reason.
    ///
    /// The two codes do not say why the object was not there. A tab that Safari cannot read at all can answer
    /// the same way on every read, so the error after the last read states what was seen and names both causes. It
    /// counts the reads that ended that way: the reads before the last can have had one window twice instead
    /// (verify F1). When the last read is the one with a window twice, the decoder's error is thrown as it is.
    /// Any other failure (a timeout, an answer that is not a list) is not read again: it is thrown as it is, by
    /// the read it happens on. A tab that opens in a window after the last count of that window's tabs is not
    /// an error and is not read again. The list then lacks one tab of that window, as before: its last one when
    /// the tab opened before the window's tabs were read (the count is one too low), the new one when it
    /// opened after.
    ///
    /// For callers that only list (`documents`, `listAllDocuments`), and for `open --new-window --profile` before it
    /// presses the menu item, which needs to know every window that is there. A command that resolves a target
    /// reads with `listAllWindows`.
    static func listAllWindowsRereadingOnChange() async throws -> [WindowInfo] {
        var attempt = 1
        // Reads that ended with -1719 or -1728. When the last read is one of them, every read not counted here
        // had one window twice: any other failure was thrown at once.
        var notThere = 0
        while true {
            do {
                return try await listAllWindows()
            } catch let error as SafariBrowserError {
                switch error {
                case .appleScriptFailed(let message) where isObjectNotFound(message):
                    notThere += 1
                    guard attempt < listingReadAttempts else {
                        let seen = notThere == listingReadAttempts
                            ? "on each of \(listingReadAttempts) reads of its tabs"
                            : "on \(notThere) of \(listingReadAttempts) reads of its tabs, the last read included, "
                                + "and one window was read twice on the rest"
                        throw SafariBrowserError.appleScriptFailed(
                            "Safari answered that a tab or window was not there \(seen), "
                                + "so no list was read. A tab or window that closes during a read does this: run the command again. "
                                + "If the same error comes back every time, it can be a tab or window that Safari cannot read. "
                                + "Last error: \(message)")
                    }
                case .windowEnumerationCorrupt(_, .windowsChanged):
                    // Its own message says what happened and to run the command again.
                    guard attempt < listingReadAttempts else { throw error }
                default:
                    throw error
                }
                attempt += 1
            }
        }
    }

    /// List all tabs of the target window. `window: nil` means the front
    /// window (backward-compatible default). `tabs` / `switch-tab` only
    /// support window-level targeting because listing tabs at document
    /// granularity doesn't make sense.
    static func listTabs(window: Int? = nil, probeDialog: Bool = true) async throws -> [TabInfo] {
        if let window {
            return try await listTabs(in: resolveNativeTarget(from: .windowIndex(window), probeDialog: probeDialog), probeDialog: probeDialog)
        }
        return try await listFrontTabs(windowID: await frontWindowID())
    }

    /// #367: the id of the front window (window 1), or nil when none answered in 1 second. `tabs` and `tab <N>` with
    /// no flag read it once and then address the window by it, so a front window that closes during the command
    /// can be told from other failures.
    static func frontWindowID() async -> Int? {
        await readWindowID(index: 1)
    }

    /// #367: the tabs of the window `frontWindowID` read, by that id (`front window` when it read none).
    static func listFrontTabs(windowID id: Int?) async throws -> [TabInfo] {
        try await readTabs(windowRef: id.map { "window id \($0)" } ?? "front window", windowID: id)
    }

    static func listTabs(in resolved: ResolvedWindowTarget, probeDialog: Bool = true) async throws -> [TabInfo] {
        if probeDialog { BlockingDialogGate.shared.check(windowKey(for: resolved)) }
        let windowRef: String
        if let id = resolved.windowID, id > 0 { windowRef = "window id \(id)" }
        else { windowRef = "window \(resolved.windowIndex)" }
        return try await readTabs(windowRef: windowRef, windowID: resolved.windowID)
    }

    /// #265: one AppleScript run reads the window's tabs, as `listAllWindowsScript` reads every window's (#180,
    /// #355). It used to run `count of tabs`, then `name of tab i` and `URL of tab i` as two more runs per tab:
    /// 1 + 2N `osascript` processes (or daemon requests) for N tabs. The read keeps the enumeration's guard:
    /// `URL of every tab`, `name of every tab`, then the URLs again, accepted only when both lists have the
    /// tab count and the two URL reads agree (a tab closed, opened or dragged between the reads would pair a
    /// title with another tab's URL); two attempts, then one tab at a time, which fails on the exact tab as
    /// before. The answer is `{urls, names}` read as AppleScript source form (`decodeTabLists`), so no
    /// character of a title or URL separates anything. No window open at all answers two empty lists, as
    /// the count script answered "0" before.
    static func tabListsScript(windowRef: String) -> String {
        """
        tell application "Safari"
            if (count of windows) = 0 then return {{}, {}}
            set tabCount to count of tabs of \(windowRef)
            set urls to {}
            set names to {}
            if tabCount > 0 then
                set stable to false
                repeat 2 times
                    try
                        set urls to URL of every tab of \(windowRef)
                        set names to name of every tab of \(windowRef)
                        set urls2 to URL of every tab of \(windowRef)
                        if (count of urls) is tabCount and (count of names) is tabCount then
                            considering case
                                if urls = urls2 then set stable to true
                            end considering
                        end if
                    end try
                    if stable then exit repeat
                end repeat
                if not stable then
                    set urls to {}
                    set names to {}
                    repeat with t from 1 to tabCount
                        set end of urls to (URL of tab t of \(windowRef))
                        set end of names to (name of tab t of \(windowRef))
                    end repeat
                end if
            end if
            return {urls, names}
        end tell
        """
    }

    /// Decode the answer of `tabListsScript` (#265): a list of two lists of equal length, the URLs and the
    /// titles, whose items are text or `missing value` (read as empty, as the window enumeration reads it).
    /// Each title and URL is trimmed of surrounding whitespace and newlines, as the per-tab reads were. Any
    /// other shape is one the script cannot produce and fails the read; the message names counts and kinds
    /// only, never a title or URL (#227).
    static func decodeTabLists(_ text: String, windowRef: String, windowID: Int?) throws -> [TabInfo] {
        func unreadable(_ reason: String) -> SafariBrowserError {
            .appleScriptFailed("the tabs of \(windowRef) could not be read: \(reason)")
        }
        let value: AppleScriptValue
        do {
            value = try AppleScriptSourceForm.parse(text)
        } catch let error as AppleScriptSourceForm.ParseError {
            throw unreadable(error.description)
        }
        guard case .list(let fields) = value, fields.count == 2,
              case .list(let urls) = fields[0], case .list(let titles) = fields[1] else {
            throw unreadable("the answer is not a list of the URLs and the titles")
        }
        guard urls.count == titles.count else {
            throw unreadable("\(urls.count) URLs and \(titles.count) titles")
        }
        func field(_ value: AppleScriptValue, _ what: String) throws -> String {
            switch value {
            case .text(let text): return text.trimmingCharacters(in: .whitespacesAndNewlines)
            case .missingValue: return ""
            default: throw unreadable("\(what) is not text")
            }
        }
        var tabs: [TabInfo] = []
        for offset in urls.indices {
            let title = try field(titles[offset], "title \(offset + 1)")
            let url = try field(urls[offset], "URL \(offset + 1)")
            tabs.append(TabInfo(index: offset + 1, title: title, url: url, windowID: windowID))
        }
        return tabs
    }

    private static func readTabs(windowRef: String, windowID: Int? = nil) async throws -> [TabInfo] {
        let text = try await runAppleScriptSourceForm(tabListsScript(windowRef: windowRef))
        return try decodeTabLists(text, windowRef: windowRef, windowID: windowID)
    }

    /// Switch the target window's current tab to tab `index`. `window: nil`
    /// means the front window.
    /// #352: the window as `open --new-tab` names it — `.id` by stable id
    /// (the caller has checked it exists), `.index` by position, `.front`.
    /// #494: `foreground` raises the window and Safari too. Without an `index` the current tab stays.
    static func switchToTab(_ index: Int?, in window: NewTabWindow, foreground: Bool = false) async throws {
        let windowRef = window.reference
        try await runNewTabScript("""
            tell application "Safari"
            \(foreground ? showScript(index.map { "tab \($0) of \(windowRef)" } ?? "document of \(windowRef)")
                : index.map { "    set current tab of \(windowRef) to tab \($0) of \(windowRef)" } ?? "")
            end tell
            """, window: window)
    }

    /// `tab new` (#352): one script, the same window handling as `openURLInNewTab`. Behind the current tab, and
    /// Safari stays where it is, unless `foreground` (#494).
    static func openNewTab(in window: NewTabWindow, foreground: Bool = false) async throws -> TabPlace? {
        TabPlace(answer: try await runNewTabScript(openNewTabScript(window: window, foreground: foreground), window: window))
    }

    // MARK: - Screenshot

    /// Resolve a Core Graphics window ID for the target Safari browser
    /// window, plus the optional `AXUIElement` handle for downstream AX
    /// operations (bounds read/write for `screenshot --full`).
    ///
    /// **R7 architecture (#23 verify R6 → R7 C)**: both the `--window N`
    /// path and the default (no flag) path use AX when Accessibility is
    /// granted. Without Accessibility, the default path falls back to
    /// the legacy CG name-match resolver; `--window N` errors with
    /// `accessibilityNotGranted` (no safe legacy for targeted case).
    ///
    /// AX-based resolution eliminates the R1-R5 silent-wrong-window
    /// failure modes (bounds collision, title drift, raise races,
    /// cross-Space filter gaps) on BOTH paths when AX is available.
    ///
    /// Returns a tuple so `ScreenshotCommand --full` can use AX bounds
    /// ops on the same window it's about to capture — eliminating the
    /// R6 F42 cross-API window mismatch (resize AS `window N` while
    /// capturing AX's different CG ID). The axWindow is nil only when
    /// the legacy front-window fallback path is taken (no Accessibility
    /// + no explicit `--window`).
    ///
    /// #353: `window` is how the command names the window it resolved (`window id W`, or a position when no
    /// id was read); `missTarget` and `profile` word a miss. `nil` is the no-flag path.
    static func resolveWindowForCapture(
        window: ActingWindow? = nil,
        missTarget: TargetDocument? = nil,
        profile: String? = nil,
        session: GUISession = .live,
        trusted: Bool = AXIsProcessTrusted(),
        resolve: ((ActingWindow?) async throws -> (cgID: String, axWindow: AXUIElement?))? = nil
    ) async throws -> (cgID: String, axWindow: AXUIElement?) {
        try session.requireAvailable()
        if let resolve { return try await resolve(window) }
        if let window {
            return try await getWindowIDViaAX(window: window, missTarget: missTarget, profile: profile, trusted: trusted)
        }
        // Default path (no --window): prefer AX if granted, else legacy.
        if trusted {
            return try getFrontWindowIDViaAX()
        }
        return (try getFrontWindowID(), nil)
    }


    /// #23 verify R6→R7: AXUIElement SPI resolver for `--window N`.
    /// Returns both the CG window ID and the AX element handle so
    /// callers can do downstream AX operations (bounds read/write).
    ///
    /// **R7 fail-closed** (#23 verify R6 F41 + Codex P1): when bounds
    /// match against AX windows fails, the function throws
    /// `noSafariWindow` instead of silently falling back to "guess by
    /// AX-index = AS-index". The earlier fallback was susceptible to
    /// AS↔AX ordering drift and re-introduced the R5 silent-wrong-
    /// window class. R7 is strict: either bounds prove identity, or
    /// the call fails loudly.
    ///
    /// **R7 AX messaging timeout** (#23 verify R6 Codex P2): explicitly
    /// caps per-call AX messaging at 2 seconds (default is 6s). With
    /// up to ~10 AX calls per resolution, this bounds total hang at
    /// ~20s for pathological Safari states.
    /// Tab-independent existence probe for window N. Exposed for unit testing
    /// (ZeroTabWindowGuardTests). #86: the previous check read `current tab of
    /// window N`, which raises -1728 for a window that exists but has 0 tabs —
    /// a false negative. `id of window N` succeeds for any existing window
    /// regardless of tab count.
    static func windowExistenceValidationScript(windowIndex: Int) -> String {
        """
        tell application "Safari"
            set _ to id of window \(windowIndex)
        end tell
        """
    }

    /// #91: index of the one window whose title equals `target`, or nil when
    /// that does not identify exactly one.
    ///
    /// Returns nil for an empty target or an empty candidate title: an unknown
    /// title is not evidence of a match, and treating "both blank" as identity
    /// would silently pick a window on no evidence at all — the failure mode
    /// the bounds tiebreak was removed for.
    static func uniqueTitleMatchIndex(titles: [String], target: String) -> Int? {
        guard !target.isEmpty else { return nil }
        let matches = titles.enumerated().filter { !$0.element.isEmpty && $0.element == target }
        guard matches.count == 1 else { return nil }
        return matches[0].offset
    }

    /// #363: the script the screenshot path reads window N's bounds and name with. It answers a
    /// list of two texts, `{"x1,y1,x2,y2", name}`, which is read as AppleScript source form
    /// (`runAppleScriptSourceForm`, #355) and decoded by `decodeWindowBoundsAndName`. The name ends
    /// with the current tab's page title; it used to follow the bounds after a U+001F in one
    /// string, which the Swift side split on, so a title holding U+001F was cut there and the cut
    /// title could equal the title of another window with the same bounds.
    static func windowBoundsAndNameScript(windowIndex: Int) -> String {
        windowBoundsAndNameScript(windowReference: "window \(windowIndex)")
    }

    /// The same read for any window reference: `window N`, or `window id W` once a window-level
    /// command has resolved its target (#353).
    static func windowBoundsAndNameScript(windowReference: String) -> String {
        """
        tell application "Safari"
            set b to bounds of \(windowReference)
            set n to ""
            try
                set n to name of \(windowReference)
                if n is missing value then set n to ""
            end try
            \(windowBoundsAndNameReply)
        end tell
        """
    }

    /// What `windowBoundsAndNameScript` answers with, given the bounds in `b` and the name in `n`.
    /// On its own so a test can run it through `osascript` without Safari.
    static let windowBoundsAndNameReply =
        #"return {((item 1 of b) as string) & "," & ((item 2 of b) as string) & "," & ((item 3 of b) as string) & "," & ((item 4 of b) as string), n}"#

    /// Decode the answer of `windowBoundsAndNameScript` (#363): a list of exactly two elements,
    /// the bounds as text and the window name as text or `missing value` (an empty name). The name
    /// is returned with the characters Safari reported. Any other shape is one the script cannot
    /// produce and fails the read; the message names kinds and counts only, never the name (#227).
    static func decodeWindowBoundsAndName(_ text: String, windowIndex: Int) throws -> (bounds: String, name: String) {
        try decodeWindowBoundsAndName(text, windowReference: "window \(windowIndex)")
    }

    /// The decoder for any window reference (`window N`, `window id W`); the reference is what the
    /// message names.
    static func decodeWindowBoundsAndName(_ text: String, windowReference: String) throws -> (bounds: String, name: String) {
        func unreadable(_ reason: String) -> SafariBrowserError {
            .appleScriptFailed("the bounds and name of \(windowReference) could not be read: \(reason)")
        }
        let value: AppleScriptValue
        do {
            value = try AppleScriptSourceForm.parse(text)
        } catch let error as AppleScriptSourceForm.ParseError {
            throw unreadable(error.description)
        }
        guard case .list(let fields) = value, fields.count == 2, case .text(let bounds) = fields[0] else {
            throw unreadable("the answer is not a list of the bounds and the name")
        }
        switch fields[1] {
        case .text(let name): return (bounds, name)
        case .missingValue: return (bounds, "")
        default: throw unreadable("the name is not text")
        }
    }

    /// #363: window N's bounds (`"x1,y1,x2,y2"`) and name, one Apple event, read in source form.
    static func readWindowBoundsAndName(windowIndex: Int) async throws -> (bounds: String, name: String) {
        let text = try await runAppleScriptSourceForm(windowBoundsAndNameScript(windowIndex: windowIndex))
        return try decodeWindowBoundsAndName(text, windowIndex: windowIndex)
    }

    private static func getWindowIDViaAX(
        window: ActingWindow,
        missTarget: TargetDocument?,
        profile: String?,
        trusted: Bool
    ) async throws -> (cgID: String, axWindow: AXUIElement?) {
        guard trusted else {
            throw SafariBrowserError.accessibilityNotGranted
        }

        // Bounds and title of the window, read from Safari. By id the read says that the window is still open; by
        // position they are matched against the AX windows below.
        // #91: the window title comes along for the ride. Maximized windows
        // share bounds exactly, which is the daily state on a multi-profile
        // machine — bounds alone can never separate them, and the resulting
        // fail-closed made screenshot structurally unavailable in precisely
        // the sessions where visual ground truth mattered most. Titles do
        // separate them, and both AppleScript and Accessibility expose the
        // same one, so it is a real second axis rather than another guess.
        // #353: by window id it is one script (`readCaptureGeometry`), and a window that closed is
        // `documentNotFound`; by position it is the existence probe (#86) and then the read, as before.
        // #363: the two arrive as an AppleScript list read in source form, so
        // the name is a field of its own and no character in it is a separator.
        let fallbackTarget: TargetDocument
        switch window {
        case .id(let id): fallbackTarget = .windowID(id)
        case .position(let index): fallbackTarget = .windowIndex(index)
        }
        let (asBoundsRaw, asName) = try await readCaptureGeometry(
            window: window, missTarget: missTarget ?? fallbackTarget, profile: profile)
        let asTitle = asName.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = asBoundsRaw.split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
        guard parts.count == 4 else {
            throw SafariBrowserError.noSafariWindow
        }
        let asX = parts[0], asY = parts[1], asW = parts[2] - parts[0], asH = parts[3] - parts[1]

        // Resolve Safari's AX application.
        let axApp = try safariAXApplication()

        // Enumerate AX windows.
        var windowsValue: CFTypeRef?
        let windowsErr = AXUIElementCopyAttributeValue(axApp, kAXWindowsAttribute as CFString, &windowsValue)
        guard windowsErr == .success, let axWindows = windowsValue as? [AXUIElement], !axWindows.isEmpty else {
            // Safari has just said where the window is.
            throw window.windowID.map { SafariBrowserError.windowNotListedByAccessibility(windowID: $0) } ?? .noSafariWindow
        }

        // #391: by its id, which is the window number that `_AXUIElementGetWindow` gives and `screencapture -l` takes.
        // Position, size and title are what several windows can share, and what a page can change.
        if let id = window.windowID {
            return (String(id), try listedWindow(id, among: axWindows) { element in
                var number: CGWindowID = 0
                return _AXUIElementGetWindow(element, &number) == .success ? number : nil
            })
        }

        // Collect (axWindow, bounds, cgID) for every AX window.
        let candidates: [(ax: AXUIElement, x: Double, y: Double, w: Double, h: Double, cgID: CGWindowID, title: String)] =
            axWindows.compactMap { axWin in
                guard let (px, py) = axPoint(axWin, attribute: kAXPositionAttribute as CFString),
                      let (sw, sh) = axSize(axWin, attribute: kAXSizeAttribute as CFString) else {
                    return nil
                }
                var cgID: CGWindowID = 0
                let err = _AXUIElementGetWindow(axWin, &cgID)
                guard err == .success, cgID != 0 else { return nil }
                let title = axStringAttribute(axWin, kAXTitleAttribute as String) ?? ""
                return (axWin, px, py, sw, sh, cgID, title.trimmingCharacters(in: .whitespacesAndNewlines))
            }

        if candidates.isEmpty {
            throw SafariBrowserError.noSafariWindow
        }

        let tolerance = 1.0
        let boundsMatches = candidates.filter {
            abs($0.x - asX) <= tolerance && abs($0.y - asY) <= tolerance &&
            abs($0.w - asW) <= tolerance && abs($0.h - asH) <= tolerance
        }

        // Single bounds match → unambiguous.
        if boundsMatches.count == 1 {
            return (String(boundsMatches[0].cgID), boundsMatches[0].ax)
        }

        // R8 strict fail-closed (#23 verify R7 F53 + DA + Codex):
        // Multiple bounds matches means several Safari windows share
        // identical bounds (e.g., maximized). R7 tried to break the tie
        // by looking for `axWindows[windowIndex - 1]` in the match set —
        // but that silently assumes AS-index = AX-index, which DA and
        // Codex showed could return wrong window under ordering drift.
        // R8 removes the tiebreak entirely and throws a specific
        // `windowIdentityAmbiguous` error so the user knows the failure
        // mode and can work around (rearrange windows or use document-
        // scoped commands).
        if boundsMatches.count > 1 {
            // #91: try the title before giving up. This is not the R7 tiebreak
            // that was removed — that one assumed AS-index equals AX-index and
            // could return a wrong window under ordering drift. This compares
            // a value both sides report for the same window, so a match is
            // evidence of identity rather than an assumption about ordering.
            // An empty title proves nothing and is not matched on.
            if let only = uniqueTitleMatchIndex(
                titles: boundsMatches.map { $0.title }, target: asTitle) {
                return (String(boundsMatches[only].cgID), boundsMatches[only].ax)
            }
            // Still ambiguous: same bounds AND same (or unreadable) title.
            // Fail closed — a wrong window here is a screenshot of somebody
            // else's screen.
            let titles = shownTitles(boundsMatches.map(\.title))
            throw SafariBrowserError.windowIdentityAmbiguous(
                reason: "\(boundsMatches.count) Safari windows share bounds {\(asX),\(asY),\(asX + asW),\(asY + asH)}"
                    + " and could not be separated by title (titles: \(titles))"
            )
        }

        // Zero bounds match → AS and AX disagree. Fail loudly.
        throw SafariBrowserError.noSafariWindow
    }

    /// The window with that id, or an error: never one that only looks like it (#391).
    static func listedWindow<Window>(_ id: Int, among windows: [Window], number: (Window) -> CGWindowID?) throws -> Window {
        guard let found = windows.first(where: { number($0).map(Int.init) == id }) else {
            throw SafariBrowserError.windowNotListedByAccessibility(windowID: id)
        }
        return found
    }

    /// The titles of windows for an error. A title is a text of the page (#581).
    static func shownTitles(_ titles: [String]) -> String {
        titles.map { $0.isEmpty ? "(untitled)" : TerminalText.visible($0) }.joined(separator: " | ")
    }

    /// #23 verify R7→R9: AX-based front-window resolver with strict
    /// fail-closed semantics on the fallback path.
    ///
    /// Algorithm:
    ///   1. Try `kAXMainWindowAttribute` + filter (reject minimized,
    ///      zero-size) → return if valid
    ///   2. Enumerate `kAXWindowsAttribute`, filter each for validity
    ///   3. Zero valid candidates → `noSafariWindow`
    ///   4. Exactly one valid candidate → return it
    ///   5. Multiple valid candidates AND main-window failed to
    ///      resolve → `windowIdentityAmbiguous` (R9 fix for Codex F56)
    ///
    /// The R8 version iterated and returned the FIRST qualifying
    /// window — which assumed `axWindows[0]` is frontmost. That's
    /// established Hammerspoon/yabai/Rectangle convention but NOT
    /// Apple-documented. Codex R8 correctly flagged this as the last
    /// remaining silent heuristic in the `--window N` ecosystem. R9
    /// removes it: when main-window attribute can't disambiguate AND
    /// multiple candidates are visible, throw instead of guess.
    private static func getFrontWindowIDViaAX() throws -> (cgID: String, axWindow: AXUIElement?) {
        guard AXIsProcessTrusted() else {
            throw SafariBrowserError.accessibilityNotGranted
        }
        let axApp = try safariAXApplication()

        // Prefer main window. R9 now validates it passes the
        // non-minimized + non-zero-size filter BEFORE accepting (R8
        // DA F57 was that the mainWindow early return skipped the
        // filter that the fallback applied).
        var mainValue: CFTypeRef?
        if AXUIElementCopyAttributeValue(axApp, kAXMainWindowAttribute as CFString, &mainValue) == .success,
           let mainWin = mainValue,
           CFGetTypeID(mainWin) == AXUIElementGetTypeID() {
            // swiftlint:disable:next force_cast
            let axElement = mainWin as! AXUIElement
            if isValidFrontCandidate(axElement) {
                var cgID: CGWindowID = 0
                if _AXUIElementGetWindow(axElement, &cgID) == .success, cgID != 0 {
                    return (String(cgID), axElement)
                }
            }
        }

        // Fallback: enumerate kAXWindowsAttribute, filter, and require
        // EXACTLY one valid candidate. Multiple visible candidates with
        // mainWindow unavailable means we can't prove which is frontmost
        // — throw ambiguous instead of silently guessing.
        var windowsValue: CFTypeRef?
        guard AXUIElementCopyAttributeValue(axApp, kAXWindowsAttribute as CFString, &windowsValue) == .success,
              let axWindows = windowsValue as? [AXUIElement], !axWindows.isEmpty else {
            throw SafariBrowserError.noSafariWindow
        }

        let validCandidates = axWindows.filter(isValidFrontCandidate)

        switch validCandidates.count {
        case 0:
            throw SafariBrowserError.noSafariWindow
        case 1:
            let axWin = validCandidates[0]
            var cgID: CGWindowID = 0
            if _AXUIElementGetWindow(axWin, &cgID) == .success, cgID != 0 {
                return (String(cgID), axWin)
            }
            throw SafariBrowserError.noSafariWindow
        default:
            throw SafariBrowserError.windowIdentityAmbiguous(
                reason: "\(validCandidates.count) visible Safari windows exist and no unique frontmost candidate could be identified — cannot pick one without an unverified iteration-order assumption"
            )
        }
    }

    /// Filter helper for `getFrontWindowIDViaAX`: returns true if the
    /// AX window is a viable "front window" candidate — not minimized,
    /// not zero-size. Extracted to a single place so the mainWindow
    /// path and the fallback iteration apply identical validation.
    private static func isValidFrontCandidate(_ axWindow: AXUIElement) -> Bool {
        // Reject minimized windows.
        var minimizedValue: CFTypeRef?
        if AXUIElementCopyAttributeValue(axWindow, kAXMinimizedAttribute as CFString, &minimizedValue) == .success,
           let minimized = minimizedValue as? Bool, minimized {
            return false
        }
        // Reject zero-size / placeholder windows.
        guard let (w, h) = axSize(axWindow, attribute: kAXSizeAttribute as CFString), w > 0, h > 0 else {
            return false
        }
        return true
    }

    /// Find Safari's running process and return its AX application
    /// element, with a 2-second per-call messaging timeout applied.
    /// Throws `noSafariWindow` if Safari is not running.
    /// #89: what a blocking JavaScript dialog looks like from outside the tab.
    struct BlockingDialog: Sendable, Equatable {
        /// The dialog's own text, as shown to the user. Empty when Safari
        /// exposes no readable message (rare, but a dialog with no readable message
        /// is still a dialog and still blocks).
        let message: String
        /// Button titles, in the order Safari lists them. Used to tell the
        /// caller what would dismiss it — never to click anything.
        let buttons: [String]
        /// #328: where the entry probe found the node — one role (with its
        /// subrole) per level, from the window down. Roles only, never text.
        /// Printed by the debug line; empty when the finder does not record
        /// it (the scanner never does). Not part of equality: two sightings of
        /// the same dialog are the same dialog however they were reached.
        ///
        /// Equality is a safety check: `dialog dismiss` refuses to press unless
        /// the dialog it re-reads equals the one it listed (`decidePress`, #89).
        /// A field added later belongs in `==` unless, like `path`, it is
        /// diagnostic only; a `Hashable` conformance must hash the same fields.
        let path: [String]
        /// The texts that `message` is joined from, in their order (#493): for a dialog of a page, the heading that Safari
        /// writes and then what the page says. Empty when the finder does not record it. Not part of equality, because
        /// `message` is made of them; who decides by them looks at them again before the press.
        let parts: [String]
        /// Whether there is a field to write in, as a `prompt` has (#493). Not part of equality, as `parts`.
        let hasField: Bool
        /// The button that the dialog names as the one that cancels it (#339). Its title is empty when it has none, and
        /// `isListed` says whether it is one of `buttons`. Not part of equality: a press of a named button does not go by
        /// it, and one of this button compares it as well.
        struct Cancel: Sendable, Equatable { let title: String, isListed: Bool }
        let cancel: Cancel?
        /// Whether it is a sheet in which nothing can be read (#358): macOS draws the panel that saves a file, and Safari
        /// has only its frame. Not part of equality.
        let isEmptySheet: Bool
        /// Tells it from another dialog of the same words, within this process; nil when the finder does not record it.
        /// Without a text and without buttons two dialogs are equal, so a press of `cancel` goes by this too. Not part of
        /// equality, because a dialog that Safari puts up anew with the same words may be pressed by name.
        let identity: Identity?
        /// The element itself. A hash would not do: two elements can share one, and it is this that keeps `--cancel` from
        /// another panel. Whoever has this can compare it, which asks Safari nothing, and cannot get at the element: the
        /// elements themselves stay with the worker that read them.
        struct Identity: @unchecked Sendable, Equatable {
            private let element: AnyHashable
            init(_ element: AnyHashable) { self.element = element }
        }

        init(
            message: String, buttons: [String], path: [String] = [], parts: [String] = [], hasField: Bool = false,
            cancel: Cancel? = nil, isEmptySheet: Bool = false, identity: Identity? = nil
        ) {
            self.message = message
            self.buttons = buttons
            self.path = path
            self.parts = parts
            self.hasField = hasField
            self.cancel = cancel
            self.isEmptySheet = isEmptySheet
            self.identity = identity
        }

        static func == (lhs: Self, rhs: Self) -> Bool {
            lhs.message == rhs.message && lhs.buttons == rhs.buttons
        }
    }

    // MARK: - #126 entry-point probe (one window, short timeout)

    /// Which window a target names, in the gate's terms — `nil` when the
    /// target still needs an enumeration to know (`.urlMatch` /
    /// `.documentIndex`); the resolver supplies the key afterwards.
    static func windowKey(for target: TargetDocument) -> BlockingDialogGate.WindowKey? {
        switch target {
        case .frontWindow: return .front
        case .windowIndex(let n): return .index(n)
        case .windowTab(let window, _): return .index(window)
        case .resolvedTab(let windowID, _, _, _): return .id(windowID)
        case .anchoredCurrentTab(let windowID, _, _): return .id(windowID)
        case .windowID(let windowID, _, _): return .id(windowID)
        case .urlMatch, .documentIndex: return nil
        }
    }

    /// Probe one stable window ID with a bounded caller wait. AX read failures
    /// and incomplete traversals remain unprobed, distinct from clear.
    static func detectBlockingDialog(windowKey: BlockingDialogGate.WindowKey, budget: TimeInterval = 0.1) -> BlockingDialogState {
        BoundedDialogProbe.shared.check(windowKey: windowKey, budget: budget)
    }

    private static func axStringAttribute(_ element: AXUIElement, _ attribute: String) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success
        else { return nil }
        return value as? String
    }

    /// Outcome of asking a dialog's button to activate itself.
    /// What a strict scan found. Distinguishes "no dialog" from "cannot look"
    /// and from "more than one" — #89's own note forbids reporting the absence
    /// of a probe as the absence of a dialog, and #103 additionally must not
    /// pick between dialogs the user cannot see.
    enum DialogScan: Sendable, Equatable {
        case inspectionIncomplete
        case none
        case one(BlockingDialog)
        /// Messages of every window carrying a dialog, for a fail-closed error.
        case many(messages: [String])
        case accessibilityDenied
        case sessionLocked
        case sessionUnavailable
    }

    /// What a decision presses: one of the buttons by its place, or the one that the dialog names as cancelling it.
    enum DialogButton: Sendable, Equatable, ExpressibleByIntegerLiteral {
        case at(Int), cancel
        init(integerLiteral value: Int) { self = .at(value) }
    }

    enum DialogPressOutcome: Sendable, Equatable {
        case inspectionIncomplete
        case pressed
        case noDialogFound
        case accessibilityDenied
        case sessionLocked
        case sessionUnavailable
        case ambiguous(messages: [String])
        /// The decision function declined once it saw the dialog as it now
        /// reads — carried back so the caller can say *why* rather than only
        /// that nothing happened.
        case refused(current: BlockingDialog)
        case indexOutOfRange(buttonCount: Int)
        /// `certainlyNotDelivered` is false for `kAXErrorCannotComplete`, which
        /// Apple documents as "messaging has failed in some way **or the
        /// application has not yet responded**". A non-responding Safari is what
        /// a blocking dialog produces, so that error cannot be reported as
        /// proof that nothing happened.
        case pressUnconfirmed(axError: Int32, certainlyNotDelivered: Bool)
    }

    /// Strict scan for the `dialog` command: refuses to collapse several
    /// dialogs into one, and reports missing permission as missing permission.
    /// With `sharingTime` it is a look at what is there, after a scan that was not complete (#359); nothing may be pressed by it.
    static func observeBlockingDialogs(
        windowIDs: Set<Int>? = nil, sharingTime: Bool = false, session: GUISession = .live
    ) -> WindowDialogObservation {
        switch session.state {
        case .locked: return .unavailable(reason: "locked")
        case .unavailable: return .unavailable(reason: "unavailable")
        case .available: break
        }
        if sharingTime { return GlobalDialogProbe.shared.lookForDialogs(windowIDs: windowIDs) }
        return GlobalDialogProbe.shared.observe(windowIDs: windowIDs)
    }

    /// Press a dialog button via `AXPress`, but only after re-reading the dialog
    /// and letting `decide` rule on what it now says.
    ///
    /// `AXPress` asks the element to activate itself; it synthesises no key or
    /// mouse event, so the cursor does not move and this is not HID (see
    /// `docs/operation-paths.md`). It is still a real state change — which is
    /// why the only caller is a subcommand the user typed.
    ///
    /// The dialog is re-found here rather than carried in from the listing,
    /// because the page can replace it in between. An earlier version resolved a
    /// *position* against whatever was found now, which meant a replacement
    /// dialog with at least as many buttons got one pressed — #89's
    /// unread-confirmation hazard, reintroduced. `decide` receives the dialog as
    /// it currently reads and returns an index only if it still matches what the
    /// caller saw; every other answer presses nothing.
    static func pressDialogButton(
        expectedWindowID: Int? = nil,
        windowIDs: Set<Int>? = nil,
        session: GUISession = .live,
        press: (((BlockingDialog) -> DialogButton?) -> DialogPressOutcome)? = nil,
        deciding decide: (BlockingDialog) -> DialogButton?
    ) -> DialogPressOutcome {
        switch session.state {
        case .locked: return .sessionLocked
        case .unavailable: return .sessionUnavailable
        case .available: break
        }
        if let press { return press(decide) }
        return BoundedAXWorker.shared.withExclusive(fallback: .inspectionIncomplete) {
            DialogPressBoundary.current.perform(expectedWindowID, windowIDs, session, decide)
        }
    }

    private static func safariAXApplication() throws -> AXUIElement {
        guard let safariApp = NSWorkspace.shared.runningApplications.first(where: { $0.bundleIdentifier == "com.apple.Safari" }) else {
            throw SafariBrowserError.noSafariWindow
        }
        let axApp = AXUIElementCreateApplication(safariApp.processIdentifier)
        // #23 verify R6 Codex P2: explicit timeout so pathological
        // Safari hangs don't block the CLI for the 6s default per call.
        AXUIElementSetMessagingTimeout(axApp, 2.0)
        return axApp
    }

    /// Map an `AXError` to its Swift case name (e.g. `cannotComplete`,
    /// `attributeUnsupported`). `String(describing: AXError.foo)` does
    /// NOT produce the case name — it produces `"AXError(rawValue: -25204)"`
    /// because `AXError` is a C-bridged struct with `RawRepresentable<Int32>`,
    /// not a Swift enum. R9 commit message wrongly claimed `\(posErr)`
    /// emits the case name; this helper actually does (#23 verify R9 F60).
    private static func axErrorName(_ error: AXError) -> String {
        switch error {
        case .success: return "success"
        case .failure: return "failure"
        case .illegalArgument: return "illegalArgument"
        case .invalidUIElement: return "invalidUIElement"
        case .invalidUIElementObserver: return "invalidUIElementObserver"
        case .cannotComplete: return "cannotComplete"
        case .attributeUnsupported: return "attributeUnsupported"
        case .actionUnsupported: return "actionUnsupported"
        case .notificationUnsupported: return "notificationUnsupported"
        case .notImplemented: return "notImplemented"
        case .notificationAlreadyRegistered: return "notificationAlreadyRegistered"
        case .notificationNotRegistered: return "notificationNotRegistered"
        case .apiDisabled: return "apiDisabled"
        case .noValue: return "noValue"
        case .parameterizedAttributeUnsupported: return "parameterizedAttributeUnsupported"
        case .notEnoughPrecision: return "notEnoughPrecision"
        @unknown default: return "AXError(rawValue: \(error.rawValue))"
        }
    }

    /// Set `kAXPositionAttribute` and `kAXSizeAttribute` on an AX
    /// window element. Used by `screenshot --full` to resize the
    /// captured window to its full content size (#23 verify R6 F42).
    /// Operating directly on the AX element we resolved avoids the
    /// cross-API window-identity mismatch that plagued R1-R6 when
    /// bounds ops went through AS while captures went through CG.
    ///
    /// **R8 strict error propagation** (#23 verify R7 F54 + DA +
    /// Logic + Security + Codex convergent P1): previously discarded
    /// the AXError return. On fullscreen / minimized / split-view
    /// Safari windows, the AX setter rejects with `.cannotComplete`
    /// and the caller silently proceeds, producing a mis-sized
    /// `screenshot --full` capture. R8 checks both return codes and
    /// throws `axOperationFailed` with a descriptive error message so
    /// the user gets a clear failure instead of a wrong-dimensions
    /// file.
    static func setAXWindowBounds(_ element: AXUIElement, x: Double, y: Double, width: Double, height: Double) throws {
        var position = CGPoint(x: x, y: y)
        var size = CGSize(width: width, height: height)
        guard let posValue = AXValueCreate(.cgPoint, &position),
              let sizeValue = AXValueCreate(.cgSize, &size) else {
            throw SafariBrowserError.axOperationFailed("AXValueCreate returned nil for CGPoint/CGSize")
        }
        // Position first, then size — setting both in that order is the
        // standard AX pattern (some window servers may ignore size if
        // position is pending).
        let posErr = AXUIElementSetAttributeValue(element, kAXPositionAttribute as CFString, posValue)
        guard posErr == .success else {
            throw SafariBrowserError.axOperationFailed("set kAXPositionAttribute → \(axErrorName(posErr))")
        }
        let sizeErr = AXUIElementSetAttributeValue(element, kAXSizeAttribute as CFString, sizeValue)
        guard sizeErr == .success else {
            throw SafariBrowserError.axOperationFailed("set kAXSizeAttribute → \(axErrorName(sizeErr))")
        }
    }

    /// Maximum tree depth to search for AXWebArea. Empirically Safari
    /// 15+ places it at depth 6 from the window root:
    ///   Window → SplitGroup → TabGroup → Group → Group → ScrollArea → WebArea
    /// The limit is set to 10 as a buffer for future Safari tree
    /// shape changes and to avoid scanning the entire tree.
    private static let axWebAreaSearchDepthLimit = 10

    /// #29: locate the Safari web content area (the `AXWebArea`
    /// element) inside a window's AX tree and return its bounds in
    /// screen-coordinate points. Used by `screenshot --content-only`
    /// to compute the crop rectangle that excludes Safari chrome.
    ///
    /// The AXWebArea role is a WebKit convention, not a standard AX
    /// role constant — the comparison is against the literal string
    /// `"AXWebArea"` rather than a public `kAX...Role` symbol.
    ///
    /// Search strategy: shallowest-first within the first
    /// `axWebAreaSearchDepthLimit` levels. A depth limit contains
    /// worst-case recursion (malformed trees, deeply nested iframes)
    /// and matches observed Safari tree shape.
    ///
    /// **Sub-frame guard**: a found `AXWebArea` whose y-origin sits
    /// below the midpoint of the owning window is rejected. In normal
    /// Safari layouts chrome occupies <50% of window height; an
    /// AXWebArea origin below the midpoint almost certainly means we
    /// grabbed a sub-frame (iframe) rather than the main viewport,
    /// which would produce a silently wrong crop. Failing closed here
    /// is safer than emitting a wrong-dimensions PNG.
    static func getAXWebAreaBounds(_ axWindow: AXUIElement) throws -> CGRect {
        guard let webArea = findAXWebArea(axWindow, depth: axWebAreaSearchDepthLimit) else {
            throw SafariBrowserError.webAreaNotFound(
                reason: "no AXWebArea within depth \(axWebAreaSearchDepthLimit) of window AX tree"
            )
        }
        guard let (x, y) = axPoint(webArea, attribute: kAXPositionAttribute as CFString),
              let (w, h) = axSize(webArea, attribute: kAXSizeAttribute as CFString) else {
            throw SafariBrowserError.webAreaNotFound(reason: "AXWebArea located but position/size unreadable")
        }

        // Sub-frame guard: the AXWebArea must sit in the upper half of
        // the owning window. If its origin is below the window
        // midpoint, we almost certainly grabbed an iframe.
        if let (_, winY) = axPoint(axWindow, attribute: kAXPositionAttribute as CFString),
           let (_, winH) = axSize(axWindow, attribute: kAXSizeAttribute as CFString) {
            let offsetFromTop = y - winY
            if winH > 0, offsetFromTop > winH / 2 {
                throw SafariBrowserError.webAreaNotFound(
                    reason: "AXWebArea at \(Int(offsetFromTop))pt from window top (> 50% of \(Int(winH))pt height); likely a sub-frame, not the main viewport"
                )
            }
        }

        return CGRect(x: x, y: y, width: w, height: h)
    }

    /// Depth-limited search for an `AXWebArea` element. Checks direct
    /// children first (prefer shallowest match), then recurses.
    /// Returns nil when no match exists within the depth limit.
    private static func findAXWebArea(_ element: AXUIElement, depth: Int) -> AXUIElement? {
        if depth <= 0 { return nil }
        var childrenValue: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &childrenValue) == .success,
              let children = childrenValue as? [AXUIElement] else {
            return nil
        }
        // Shallowest-first: scan direct children before recursing so
        // the main webArea (usually 2–3 levels deep) wins over any
        // iframe webArea nested deeper.
        for child in children {
            var roleValue: CFTypeRef?
            if AXUIElementCopyAttributeValue(child, kAXRoleAttribute as CFString, &roleValue) == .success,
               let role = roleValue as? String, role == "AXWebArea" {
                return child
            }
        }
        for child in children {
            if let found = findAXWebArea(child, depth: depth - 1) {
                return found
            }
        }
        return nil
    }

    /// Read the current `kAXPositionAttribute` and `kAXSizeAttribute`
    /// of an AX window element as a single CGRect. Used by
    /// `screenshot --full` to save the original bounds before resizing
    /// for capture, then restore them after.
    static func getAXWindowBounds(_ element: AXUIElement) throws -> CGRect {
        guard let (x, y) = axPoint(element, attribute: kAXPositionAttribute as CFString),
              let (w, h) = axSize(element, attribute: kAXSizeAttribute as CFString) else {
            throw SafariBrowserError.noSafariWindow
        }
        return CGRect(x: x, y: y, width: w, height: h)
    }

    /// Read an AX point attribute (kAXPositionAttribute) into (x, y).
    /// Returns nil on any failure (missing attribute, wrong type).
    /// R7 hardening (#23 verify R6 logic+security P2): the
    /// `as! AXValue` cast is now gated by an explicit
    /// `CFGetTypeID(value) == AXValueGetTypeID()` check so corrupt AX
    /// state doesn't trap the process — the cast is provably safe.
    private static func axPoint(_ element: AXUIElement, attribute: CFString) -> (Double, Double)? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute, &value) == .success,
              let value,
              CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        let axValue = value as! AXValue  // safe: CFGetTypeID verified
        var point = CGPoint.zero
        guard AXValueGetValue(axValue, .cgPoint, &point) else { return nil }
        return (Double(point.x), Double(point.y))
    }

    /// Read an AX size attribute (kAXSizeAttribute) into (width, height).
    private static func axSize(_ element: AXUIElement, attribute: CFString) -> (Double, Double)? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute, &value) == .success,
              let value,
              CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        let axValue = value as! AXValue  // safe: CFGetTypeID verified
        var size = CGSize.zero
        guard AXValueGetValue(axValue, .cgSize, &size) else { return nil }
        return (Double(size.width), Double(size.height))
    }

    /// Legacy front-window resolver (used when `--window` is not set).
    /// Matches by exact title equality (not `hasPrefix`) because the old
    /// prefix match would mis-identify `"Example"` against
    /// `"Example — Extra"` — that was a latent bug surfaced by #23 verify.
    private static func getFrontWindowID() throws -> String {
        let frontBrowserWindowName: String? = {
            let proc = MCPCommandProcess()
            proc.executableURL = URL(filePath: "/usr/bin/osascript")
            // #94: the probe used to read `current tab of front window` before
            // the name. That made the name unreadable for a 0-tab front window
            // — the enclosing `try` swallowed the -1728 and the caller fell
            // through to the heuristic below. Window count is the liveness
            // check that was actually wanted; it does not depend on tabs.
            proc.arguments = ["-e", """
                tell application "Safari"
                    try
                        if (count of windows) = 0 then return ""
                        return name of front window
                    end try
                end tell
                """]
            let pipe = Pipe()
            proc.standardOutput = pipe
            proc.standardError = Pipe()
            try? proc.run()
            proc.waitUntilExit()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            return String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
        }()

        guard let windows = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] else {
            throw SafariBrowserError.noSafariWindow
        }

        // First pass: exact title match (no fuzzy prefix).
        if let name = frontBrowserWindowName, !name.isEmpty {
            for w in windows {
                guard let owner = w[kCGWindowOwnerName as String] as? String, owner == "Safari",
                      let layer = w[kCGWindowLayer as String] as? Int, layer == 0,
                      let wName = w[kCGWindowName as String] as? String,
                      wName == name,
                      let num = w[kCGWindowNumber as String] as? Int else { continue }
                return String(num)
            }
        }

        // Fallback: first Safari window with height > 100 (legacy behavior
        // preserved for the no-target case; --window N never lands here).
        //
        // #94: this is a guess, and it used to be a silent one — the caller got
        // a window id indistinguishable from a confirmed match. Say so. The
        // guess is still made (refusing here would break the no-target case in
        // environments where window names are unreadable, e.g. without Screen
        // Recording), but a wrong window is now attributable instead of
        // arriving as a mysteriously wrong screenshot.
        for w in windows {
            guard let owner = w[kCGWindowOwnerName as String] as? String, owner == "Safari",
                  let layer = w[kCGWindowLayer as String] as? Int, layer == 0,
                  let bounds = w[kCGWindowBounds as String] as? [String: Any],
                  let height = bounds["Height"] as? Int, height > 100,
                  let num = w[kCGWindowNumber as String] as? Int else { continue }
            FileHandle.standardError.write(Data("""
                warning: could not confirm which Safari window is frontmost \
                (window titles unreadable — commonly missing Screen Recording permission). \
                Falling back to the first Safari window taller than 100px; \
                if this is the wrong window, target it explicitly with --window N.\n
                """.utf8))
            return String(num)
        }
        throw SafariBrowserError.noSafariWindow
    }

    // MARK: - Shell Runner

    /// Default timeout for AppleScript / shell subprocesses. Prevents infinite hangs
    /// when Safari's Apple Event dispatcher or System Events is blocked (see #19).
    static let defaultProcessTimeout: TimeInterval = 30.0

    @discardableResult
    static func runShell(
        _ executable: String,
        _ arguments: [String],
        timeout: TimeInterval = SafariBridge.defaultProcessTimeout,
        stderrWriter: (@Sendable (String) -> Void)? = nil,
        importOwnTiming: Bool = false
    ) async throws -> String {
        try await runProcessWithTimeout(executable, arguments, timeout: timeout, stderrWriter: stderrWriter, importOwnTiming: importOwnTiming)
    }

    /// File-dialog logs are delivered after the subprocess finishes, including
    /// failure and timeout, and with them that the clipboard still has the path
    /// of the file (#549). Capture the request's writer before asynchronous I/O.
    @discardableResult
    static func runFileDialogScript(
        _ script: String,
        timeout: TimeInterval = SafariBridge.defaultProcessTimeout,
        warnWriter: (@Sendable (String) -> Void)? = nil
    ) async throws -> String {
        return try await PerformanceTrace.spanAsync(.fileDialog) {
            if let fileDialogStandIn { return try await fileDialogStandIn(script) }
            let writer = FileDialogDiagnostics.writer(warnWriter)
            do {
                return try await runShell("/usr/bin/osascript", ["-e", script], timeout: timeout,
                                          stderrWriter: { raw in
                    if let line = FileDialogDiagnostics.trace(raw) { writer(line) }
                    if let line = FileDialogDiagnostics.lostClipboard(raw) { writer(line) }
                })
            } catch SafariBrowserError.appleScriptFailed(let message) {
                // The error is all that `osascript` wrote, what the script logged for this program included.
                throw SafariBrowserError.appleScriptFailed(FileDialogDiagnostics.withoutMarks(message))
            }
        }
    }

    /// Takes the place of `osascript` for the script of a file dialog. nil: the script runs.
    ///
    /// Under XCTest nothing runs unless the test says so. After a mistake in the program a script that reaches Safari would
    /// raise a window of the person who runs the tests, and press keys there (#544).
    @TaskLocal static var fileDialogStandIn = defaultFileDialogStandIn(inATest: NSClassFromString("XCTestCase") != nil)

    static func defaultFileDialogStandIn(inATest: Bool) -> (@Sendable (String) async throws -> String)? {
        inATest ? { @Sendable _ in throw FileDialogInATest() } : nil
    }

    struct FileDialogInATest: LocalizedError {
        var errorDescription: String? { "The script of a file dialog was not run: this is a test that gave no stand-in for it." }
    }

    /// One pipe drains on a dispatch worker while the caller drains the other.
    /// The group establishes completion before the caller accesses captured data.
    /// Keep launch and wait on the original thread: Foundation's process run-loop
    /// bookkeeping can hang if an async suspension moves waitUntilExit elsewhere.
    private final class ProcessPipeRead: @unchecked Sendable {
        private let group = DispatchGroup()
        private var data = Data()
        init(_ handle: FileHandle) {
            group.enter()
            DispatchQueue.global(qos: .utility).async {
                self.data = handle.readDataToEndOfFile()
                self.group.leave()
            }
        }
        func collect() -> Data {
            group.wait()
            return data
        }
    }

    /// Thread-safe boolean flag used by `runProcessWithTimeout` to distinguish
    /// "watchdog killed the child" from "child died for any other reason".
    /// Prevents external signals (Ctrl+C, OOM killer, crash) being misreported as timeouts (#19 F2).
    private final class TimeoutFlag: @unchecked Sendable {
        private let lock = NSLock()
        private var _value = false
        func set() {
            lock.lock()
            _value = true
            lock.unlock()
        }
        var value: Bool {
            lock.lock()
            defer { lock.unlock() }
            return _value
        }
    }

    /// Minimum allowed timeout. Values below this round to 0 nanoseconds,
    /// which would make the watchdog fire before the subprocess could complete.
    private static let minimumProcessTimeout: TimeInterval = 0.001
    /// Maximum allowed timeout. One day is well beyond any legitimate Safari
    /// automation subprocess and keeps `timeout * 1e9` far below UInt64.max,
    /// so neither the Double multiply nor the UInt64 cast can trap (#19 R2-F1').
    private static let maximumProcessTimeout: TimeInterval = 86_400

    /// Run a subprocess with a wall-clock timeout.
    /// On timeout: SIGTERM → 1s grace → SIGKILL → throws `.processTimedOut`.
    /// Prevents `process.waitUntilExit()` from hanging forever when the child
    /// (osascript, /bin/sh) is blocked on Safari / System Events (see #19).
    static func runProcessWithTimeout(
        _ executable: String,
        _ arguments: [String],
        timeout: TimeInterval,
        stderrWriter: (@Sendable (String) -> Void)? = nil,
        importOwnTiming: Bool = false,
        input: Data? = nil
    ) async throws -> String {
        // #19 F1 + R2-F1' + R2-F1'': reject any timeout that can't survive the
        // UInt64(timeout * 1e9) conversion or that rounds to 0 nanoseconds.
        // Double.greatestFiniteMagnitude is finite but * 1e9 overflows to Inf,
        // which is why the old `isFinite && > 0` guard was insufficient.
        guard
            timeout.isFinite,
            timeout >= SafariBridge.minimumProcessTimeout,
            timeout <= SafariBridge.maximumProcessTimeout
        else {
            throw SafariBrowserError.invalidTimeout(timeout)
        }

        let process = MCPCommandProcess()
        process.executableURL = URL(filePath: executable)
        process.arguments = arguments

        let stdout = Pipe()
        let stderr = Pipe()
        process.standardOutput = stdout
        process.standardError = stderr
        // #493: a script that must not be in an argument. It is written on a thread of its own, because a child that
        // does not read would stop the writer before the watchdog below exists.
        let stdin = input.map { _ in Pipe() }
        if let stdin { process.standardInput = stdin }

        try PerformanceTrace.span(.processSpawn) { try process.run() }
        if let input, let writer = stdin?.fileHandleForWriting {
            _ = fcntl(writer.fileDescriptor, F_SETNOSIGPIPE, 1)
            DispatchQueue.global().async { try? writer.write(contentsOf: input); try? writer.close() }
        }

        // Watchdog: terminate subprocess if timeout expires.
        // Killing the process causes its stdout/stderr pipes to close, which unblocks
        // the readDataToEndOfFile() calls below.
        // #19 F2: set didTimeout BEFORE terminate() so the main thread can distinguish
        // our kill from external signals.
        let didTimeout = TimeoutFlag()
        let watchdog = Task.detached {
            try? await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000))
            if Task.isCancelled { return }
            if process.isRunning {
                didTimeout.set()
                process.terminate() // SIGTERM
                try? await Task.sleep(nanoseconds: 1_000_000_000) // 1s grace
                if process.isRunning {
                    process.forceKill()
                }
            }
        }

        // Drain concurrently: stderr can fill while stdout remains open.
        let (outputData, errorData) = PerformanceTrace.span(.processWait) {
            let errorRead = ProcessPipeRead(stderr.fileHandleForReading)
            let output = stdout.fileHandleForReading.readDataToEndOfFile()
            let errors = errorRead.collect()
            process.waitUntilExit()
            return (output, errors)
        }
        await MCPInvocationContext.finishAuxiliary(watchdog)

        let rawErrors = String(decoding: errorData, as: UTF8.self)
        let errors = importOwnTiming
            ? PerformanceTrace.consumingOwnSummaryLines(from: rawErrors, processID: process.processIdentifier)
            : rawErrors
        if !errors.isEmpty { stderrWriter?(errors) }

        // Only report processTimedOut when the watchdog actually fired AND the
        // subprocess didn't exit cleanly. The extra terminationStatus check
        // closes the μs-wide race (#19 R2-F2') where the child exits naturally
        // in the window between the watchdog's isRunning check and the main
        // thread observing termination — in that case terminationStatus is 0
        // and we should treat the run as successful, not a timeout.
        if didTimeout.value && process.terminationStatus != 0 {
            // #89: an osascript timeout against Safari is far more often a
            // blocking JS dialog than a genuine hang, and "Process timed out"
            // sends the reader looking at permissions, Spaces and Apple Events
            // instead. Probe once, here, where we already know something is
            // wrong — the cost only lands on a run that already failed.
            // Use ceil so sub-second timeouts don't render as "0 seconds".
            throw SafariBrowserError.processTimedOut(
                command: executable, // not its arguments: a script has the address of a page in it (#518)
                seconds: max(1, Int(timeout.rounded(.up)))
            )
        }

        if process.terminationStatus != 0 {
            let errorMessage = importOwnTiming ? errors.trimmingCharacters(in: .whitespacesAndNewlines)
                : (String(data: errorData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "Unknown error")
            // #73: name the process that actually failed. Every subprocess
            // failure used to render as "AppleScript error:", so a
            // `screencapture` that ran out of disk sent the reader looking at
            // Safari and Apple Events — the one place the fault could not be.
            // osascript keeps the original case: its message text is matched
            // by the callers and by the e2e harnesses, and those greps are the
            // reason this is a split rather than a rename.
            if (executable as NSString).lastPathComponent == "osascript" {
                throw SafariBrowserError.appleScriptFailed(errorMessage)
            }
            throw SafariBrowserError.subprocessFailed(
                executable: executable,
                message: errorMessage
            )
        }

        return String(data: outputData, encoding: .utf8)?
            .replacingOccurrences(of: "\\n$", with: "", options: .regularExpression) ?? ""
    }

    // MARK: - Accessibility Permission

    /// Check if the current process has Accessibility (System Events) permission.
    static func isAccessibilityPermitted() -> Bool {
        AXIsProcessTrusted()
    }

    // MARK: - System Events Liveness (#20)

    /// Probe whether `System Events` is responsive. Runs a short AppleScript
    /// inside `runShell(timeout:)` so the probe itself cannot hang — the
    /// watchdog from #19 bounds the worst case.
    /// Any failure (timeout, non-zero exit, syntax error, missing executable,
    /// etc.) is wrapped as `SafariBrowserError.systemEventsNotResponding` so
    /// callers get one actionable error type regardless of the underlying
    /// failure mode.
    static func probeSystemEvents(timeout: TimeInterval = 2.0) async throws {
        if let systemEventsAnswer { return try await systemEventsAnswer() }
        // The canonical liveness check: ask System Events for its own name.
        // If System Events is up, this returns instantly with "System Events".
        try await probeSystemEvents(
            script: #"tell application "System Events" to return name"#,
            timeout: timeout
        )
    }

    /// Answers for System Events in a test of what comes after the look at it.
    @TaskLocal static var systemEventsAnswer: (@Sendable () async throws -> Void)?

    /// Internal seam for tests: run an arbitrary AppleScript under the probe's
    /// error-wrapping semantics so tests can exercise timeout, failure, and
    /// executable-missing paths without depending on the real System Events
    /// process state.
    static func probeSystemEvents(
        executable: String = "/usr/bin/osascript",
        script: String,
        timeout: TimeInterval
    ) async throws {
        do {
            _ = try await runShell(executable, ["-e", script], timeout: timeout)
        } catch {
            // #20 F1: generic catch. runShell can throw non-SafariBrowserError
            // (e.g. CocoaError when the executable doesn't exist). Wrap every
            // failure so the "one actionable error type" contract holds.
            throw SafariBrowserError.systemEventsNotResponding(
                underlying: error.localizedDescription
            )
        }
    }

    /// Best-effort restart: `killall "System Events"` (ignoring failure since
    /// the process may already be down) and then re-probe. Relies on launchd
    /// to relaunch System Events on the next Apple Event (it's an on-demand
    /// LaunchAgent, not a KeepAlive process) — so the relaunch actually
    /// happens inside the re-probe itself, not during the sleep. We keep a
    /// short sleep to let launchd reap the killed PID before we talk to
    /// the new one. `launchctl kickstart` is avoided because it requires
    /// permissions that aren't always available and is flaky across macOS
    /// versions.
    /// Throws `.systemEventsNotResponding` if the post-kill probe still
    /// fails, so callers can propagate the underlying detail without doing
    /// a redundant extra probe themselves.
    static func restartSystemEvents() async throws {
        // #20 F3: loudly warn before interfering with other users of System
        // Events. This violates the "don't interrupt unrelated automation"
        // spirit of the non-interference spec unless we explicitly name the
        // side effect, so the user at least sees what's happening.
        FileHandle.standardError.write(Data("""
            ⚠️  Restarting System Events. This will interrupt any other active
               System Events automation (Keyboard Maestro, Alfred, Shortcuts, etc.).

            """.utf8))

        // killall is best effort — if System Events is already dead, it will
        // exit non-zero and runShell will throw. We want to continue regardless.
        _ = try? await runShell("/usr/bin/killall", ["System Events"], timeout: 2.0)
        // Short pause so launchd can reap the killed process before we talk to
        // the (on-demand) new instance via the re-probe below.
        try? await Task.sleep(nanoseconds: 500_000_000)
        // #20 F6: propagate the probe error instead of swallowing to Bool so
        // callers don't need a redundant third probe to recover it.
        try await probeSystemEvents()
    }

    /// Probe → (on failure) restart → re-probe chain used by any command
    /// that sends keystrokes through System Events. Throws
    /// `.systemEventsNotResponding` if the process cannot be recovered, so
    /// callers can surface a single actionable error instead of hanging
    /// inside the real AppleScript (#20).
    static func ensureSystemEventsLive() async throws {
        // #20 F2: deferred "waiting" message. If the first probe finishes
        // quickly (normal path) the user sees nothing; if it takes more than
        // 500 ms (System Events struggling) we print a status line so the
        // user never faces a silent hang — issue requirement 3.
        let waitingMessage = Task.detached {
            try? await Task.sleep(nanoseconds: 500_000_000)
            if Task.isCancelled { return }
            FileHandle.standardError.write(
                Data("⏳ Waiting for System Events...\n".utf8)
            )
        }
        try await MCPInvocationContext.finishingAuxiliary(waitingMessage) {
            do {
                try await probeSystemEvents()
                return
            } catch {
                FileHandle.standardError.write(
                    Data("⚠️  System Events not responding, attempting restart...\n".utf8)
                )
            }

            // #20 F6: restartSystemEvents now throws, so the underlying error is
            // propagated directly. No redundant third probe.
            try await restartSystemEvents()
            FileHandle.standardError.write(Data("✓ System Events recovered\n".utf8))
        }
    }

    // MARK: - File Dialog Navigation

    /// The Go-to-Folder navigation sequence, as AppleScript **text** rather than
    /// as something this type executes.
    ///
    /// #105. This body used to exist twice — here and inlined inside
    /// `UploadCommand.uploadViaNativeDialog` (since #353: `runNativeUpload`). The duplication was deliberate:
    /// #15 found that splitting the flow across two `osascript` invocations left
    /// a window in which another application could steal focus between them, and
    /// closed it by merging activate + wait + paste + click into one script,
    /// which meant inlining this body. "Just call the shared function" would put
    /// the race back.
    ///
    /// Sharing the text instead of the execution dissolves that trade: each
    /// caller embeds this fragment in its own single invocation, so there is one
    /// source of truth *and* no cross-process gap.
    ///
    /// The fragment assumes it is placed inside `tell process "Safari"`, with a
    /// file dialog sheet already open on `front window`. It defines its own
    /// `maxWait`, so a caller that also needs one may set its own beforehand.
    ///
    /// With `pdfSave` the owner and the deadline of the PDF are checked before each keystroke, in each wait, and
    /// before the confirmation. A native upload no longer types: its dialog is `NativeUploadScript` (#101).
    static func fileDialogNavigationScript(path: String, pdfSave: Bool = false) -> String {
        let pdfGuard = pdfSave ? "my verifyPDFOwner(pdfWindowID, pdfPageURL)\nmy checkPDFDeadline(pdfEndTime)" : ""
        let saveNameGuard = pdfSave ? """
        set expectedSaveFields to {}
        repeat with panelGroup in splitter groups of sheet 1 of front window
            set expectedSaveFields to expectedSaveFields & (text fields of panelGroup whose value is "\((path as NSString).lastPathComponent.escapedForAppleScript)")
        end repeat
        if (count of expectedSaveFields) is not 1 then error "PDF staging filename changed; no Save was sent. Cancel the save dialog before retrying"
        """ : ""
        return """
                    -- Save user's clipboard
                    set oldClip to the clipboard
                    set clipboardHasPath to false
                    set maxWait to \(pdfSave ? "60" : "10")

                    try
                        -- Re-check frontmost immediately before the first keystroke.
                        -- A caller checks once up front, but may then wait for a
                        -- sheet — focus can be lost during that wait (#15). Even
                        -- where the caller checked moments ago this is not dead
                        -- weight: another process can take focus between any two
                        -- statements. It narrows the window; it does not close it.
                        if not frontmost then
                            error "Safari lost focus before keystrokes — aborting to avoid sending keys to wrong application"
                        end if

                        -- Open "Go to Folder" panel
                        \(pdfGuard)
                        keystroke "g" using {command down, shift down}

                        -- Wait for Go to Folder nested sheet to appear
                        set waited to 0
                        repeat until exists sheet 1 of sheet 1 of front window
                            \(pdfGuard)
                            delay 0.2
                            set waited to waited + 0.2
                            if waited >= maxWait then
                                error "Go to Folder panel did not appear within " & maxWait & " seconds"
                            end if
                        end repeat

                        -- Paste path via clipboard (fast, supports all characters).
                        -- It is logged first: a run that is stopped after this
                        -- line cannot say it any more (#549).
                        set clipboardHasPath to true
                        log "\(FileDialogDiagnostics.clipboardTaken)"
                        set the clipboard to "\(path.escapedForAppleScript)"
                        \(pdfGuard)
                        keystroke "v" using command down
                        delay 0.3
                        \(pdfGuard)
                        keystroke return

                        -- Wait for Go to Folder sheet to close (file selected)
                        set waited to 0
                        repeat until not (exists sheet 1 of sheet 1 of front window)
                            \(pdfGuard)
                            delay 0.2
                            set waited to waited + 0.2
                            if waited >= maxWait then
                                error "Go to Folder did not close within " & maxWait & " seconds"
                            end if
                        end repeat

                        -- Restore user's clipboard, before the wait for the
                        -- file: a run is most often stopped there (#549).
                        set the clipboard to oldClip
                        set clipboardHasPath to false
                        log "\(FileDialogDiagnostics.clipboardBack)"

                        delay 0.3
        \(pdfGuard)
        \(saveNameGuard)
        \(fileDialogConfirmationScript())
                    on error errMsg number errNum
                        -- Restore the clipboard here too, unless it was not
                        -- taken or is back: it can have something new by now
                        if clipboardHasPath then
                            set the clipboard to oldClip
                            log "\(FileDialogDiagnostics.clipboardBack)"
                        end if
                        error errMsg number errNum
                    end try
        """
    }

    /// Initial Open/Save confirmation only. Native panels put their buttons
    /// either directly on the sheet or inside its split group. Missing or
    /// ambiguous names fail without sending an implicit Return.
    static func fileDialogInitialButtonLookupScript() -> String {
        """
        set fileButtons to buttons of sheet 1 of front window
        repeat with panelGroup in splitter groups of sheet 1 of front window
            set fileButtons to fileButtons & (buttons of panelGroup)
        end repeat
        set confirmationButtons to {}
        repeat with candidateButton in fileButtons
            if (title of candidateButton) is in {"Open", "Upload", "Save", "打開", "開啟", "上傳", "儲存"} then
                set end of confirmationButtons to contents of candidateButton
            end if
        end repeat
        if (count of confirmationButtons) is not 1 then error "A unique named Open/Upload/Save button is unavailable; no file confirmation was sent"
        set defaultBtn to item 1 of confirmationButtons
        if not (enabled of defaultBtn) then error "The named file confirmation button is disabled; no confirmation was sent"
        """
    }

    static func fileDialogConfirmationScript() -> String {
        """
        if not frontmost then error "Safari lost focus before file confirmation"
        if not (exists sheet 1 of front window) then error "File dialog is unavailable before confirmation"
        if exists sheet 1 of sheet 1 of front window then error "Nested sheet appeared; no file confirmation was sent"
        \(fileDialogInitialButtonLookupScript())
        set defaultTitle to title of defaultBtn
        log "confirming file dialog: pressing named button \\"" & defaultTitle & "\\""
        click defaultBtn
        """
    }

    /// The complete script `navigateFileDialog` runs. Pure, so the sharing
    /// invariant with `PdfCommand` is testable without a Safari.
    static func fileDialogNavigationOuterScript(path: String) -> String {
        """
        tell application "Safari" to activate
        tell application "System Events"
            tell process "Safari"
                -- Verify Safari is frontmost before sending any keystrokes
                if not frontmost then
                    error "Safari is not frontmost — aborting to avoid sending keystrokes to wrong application"
                end if

        \(fileDialogNavigationScript(path: path))
            end tell
        end tell
        """
    }

    /// Navigate a macOS file dialog using System Events.
    /// Uses clipboard paste (Cmd+V) for path input instead of keystroke.
    /// Saves and restores the user's clipboard content.
    /// Requires: a file dialog sheet to be already open on Safari's front window.
    ///
    /// Compatibility entry point. PDF embeds the same navigation fragment in its own
    /// combined script to retain a single invocation; upload has none of it since #101.
    ///
    /// `runner` exists so a test can observe the invocation this actually makes
    /// — how many, and with what. Asserting on `fileDialogNavigationOuterScript`
    /// alone would not notice this function drifting back to a private copy of
    /// the script while the generator stayed behind for the tests to pass.
    static func navigateFileDialog(
        path: String,
        runner: ((String, [String]) async throws -> Void)? = nil
    ) async throws {
        // #20: probe/restart System Events before touching the keyboard. Same
        // rationale as `UploadCommand.runNativeUpload`.
        if runner == nil {
            try await ensureSystemEventsLive()
        }

        let args = ["-e", fileDialogNavigationOuterScript(path: path)]
        if let runner {
            try await runner("/usr/bin/osascript", args)
        } else {
            try await runFileDialogScript(fileDialogNavigationOuterScript(path: path))
        }
    }

    // MARK: - AppleScript Runner

    /// The limit that the caller of `runAppleScript` or `runAppleScriptSourceForm` set, for a runner that is asked in place
    /// of the process. The one of the daemon's `exec` applies none.
    @TaskLocal static var scriptTimeLimit: TimeInterval?

    @discardableResult
    static func runAppleScript(
        _ script: String,
        timeout: TimeInterval = SafariBridge.defaultProcessTimeout
    ) async throws -> String {
        if let runner = DaemonRequestContext.appleScriptRunner {
            return try await PerformanceTrace.spanAsync(.appleScriptInProcess) {
                try await $scriptTimeLimit.withValue(timeout) { try await runner(script) }
            }
        }
        // Task 7.1 routing: if daemon mode is opted in AND the daemon is
        // reachable, send the AppleScript source through the
        // `applescript.execute` method so a warm pre-compiled handle
        // serves the request. Any daemon-transport failure falls back
        // silently to the stateless `osascript` subprocess path with a
        // single `[daemon fallback: <reason>]` stderr line.
        return try await runViaRouter(
            source: script,
            daemonOptIn: SafariBridge.shouldUseDaemonAuto(),
            daemonFn: { src in
                try await SafariBridge.executeAppleScriptViaDaemon(
                    source: src, timeout: timeout
                )
            },
            statelessFn: { src in
                try await runProcessWithTimeout(
                    "/usr/bin/osascript", ["-e", src], timeout: timeout
                )
            },
            warnWriter: { msg in
                FileHandle.standardError.write(Data(msg.utf8))
            }
        )
    }

    /// Arguments that make `osascript` print a result in AppleScript source form (#355).
    static func sourceFormOsascriptArguments(_ script: String) -> [String] {
        ["-s", "s", "-e", script]
    }

    /// Run a script whose result is read as AppleScript source form (#355): the text
    /// `osascript -s s` prints, which `AppleScriptSourceForm.parse` reads back. Used for the
    /// window enumeration, whose result is a list; page text in it stays inside quoted strings.
    ///
    /// Order: the in-process source form runner (`exec.runScript` in the daemon); else the
    /// in-process text runner, which only test fakes install alone and which then answers with
    /// source form text; else the router, sending `resultForm: sourceForm` to the daemon or running
    /// `osascript -s s`. Errors keep `osascript`'s shape (`… (-1728)`), so the AppleScript error
    /// classification is unchanged.
    ///
    /// The daemon is asked only if its handshake announces `DaemonProtocol.Capability.sourceForm`.
    /// A daemon from before #355 can pass the version check (it does not name its binary, #320,
    /// and unstamped builds of that time all report one version) but does not announce it; the client finds that out before sending, and the
    /// router prints one `[daemon fallback: …]` line naming `safari-browser daemon stop` and runs
    /// the script on the stateless path. Nothing is ever rerun after it was sent: a daemon that
    /// announced the capability and still answers with an empty text gets that answer decoded,
    /// which fails.
    static func runAppleScriptSourceForm(
        _ script: String,
        timeout: TimeInterval = SafariBridge.defaultProcessTimeout,
        warnWriter: ((String) -> Void)? = nil
    ) async throws -> String {
        if let runner = DaemonRequestContext.appleScriptSourceFormRunner ?? DaemonRequestContext.appleScriptRunner {
            return try await PerformanceTrace.spanAsync(.appleScriptInProcess) {
                try await $scriptTimeLimit.withValue(timeout) { try await runner(script) }
            }
        }
        return try await runViaRouter(
            source: script,
            daemonOptIn: SafariBridge.shouldUseDaemonAuto(),
            daemonFn: { src in
                try await SafariBridge.executeAppleScriptViaDaemon(
                    source: src, timeout: timeout, sourceForm: true
                )
            },
            statelessFn: { src in
                try await runProcessWithTimeout(
                    "/usr/bin/osascript", sourceFormOsascriptArguments(src), timeout: timeout
                )
            },
            warnWriter: warnWriter ?? { msg in
                FileHandle.standardError.write(Data(msg.utf8))
            }
        )
    }
}

// MARK: - String Escaping

extension String {
    /// In the single quotes of the shell, where nothing has a meaning. `.literal`, as below: a `'` with a combining mark
    /// behind it is one character for Swift, and would be passed over and end the quotes (#552).
    var singleQuotedForShell: String { "'" + escapedForSingleQuotes + "'" }

    /// The same for a command that someone copies out of a message (#552). nil for a text with a line break or another
    /// control character, which a line that is printed cannot show.
    var copiedIntoAShell: String? {
        unicodeScalars.contains { $0.properties.generalCategory == .control } ? nil : singleQuotedForShell
    }
    var escapedForSingleQuotes: String { replacingOccurrences(of: "'", with: "'\\''", options: .literal) }

    var escapedForAppleScript: String {
        self.replacingOccurrences(of: "\\", with: "\\\\", options: .literal)
            .replacingOccurrences(of: "\"", with: "\\\"", options: .literal)
            .replacingOccurrences(of: "\n", with: "\\n", options: .literal)
            .replacingOccurrences(of: "\r", with: "\\r", options: .literal)
            .replacingOccurrences(of: "\t", with: "\\t", options: .literal)
    }

    var escapedForJS: String {
        self.replacingOccurrences(of: "\\", with: "\\\\", options: .literal)
            .replacingOccurrences(of: "'", with: "\\'", options: .literal)
            .replacingOccurrences(of: "\n", with: "\\n", options: .literal)
            .replacingOccurrences(of: "\r", with: "\\r", options: .literal)
            .replacingOccurrences(of: "\0", with: "\\0", options: .literal)
            .replacingOccurrences(of: "\u{2028}", with: "\\u2028", options: .literal)
            .replacingOccurrences(of: "\u{2029}", with: "\\u2029", options: .literal)
    }

    /// Returns a JS double-quoted string literal (with proper escaping for multi-line content)
    var jsStringLiteral: String {
        let escaped = self
            .replacingOccurrences(of: "\\", with: "\\\\", options: .literal)
            .replacingOccurrences(of: "\"", with: "\\\"", options: .literal)
            .replacingOccurrences(of: "\n", with: "\\n", options: .literal)
            .replacingOccurrences(of: "\r", with: "\\r", options: .literal)
            .replacingOccurrences(of: "\0", with: "\\0", options: .literal)
            .replacingOccurrences(of: "\u{2028}", with: "\\u2028", options: .literal)
            .replacingOccurrences(of: "\u{2029}", with: "\\u2029", options: .literal)
        return "\"\(escaped)\""
    }

    /// Returns JS expression that resolves to a DOM element.
    /// If self starts with @eN, resolves from window.__sbRefs.
    /// Otherwise, uses document.querySelector.
    var resolveRefJS: String {
        if let match = self.wholeMatch(of: /^@e([1-9]\d*)$/) {
            // A number too large for `Int` names no ref: it reads past the end of `__sbRefs` and finds
            // nothing, instead of trapping (#219: in-process, a trap would take the daemon down).
            let index = (Int(match.1) ?? Int.max) - 1
            return "(function(){ if (!window.__sbRefs) return null; return window.__sbRefs[\(index)] || null; })()"
        } else {
            return "document.querySelector('\(self.escapedForJS)')"
        }
    }

    /// Whether this string is a @ref pattern
    var isRef: Bool {
        self.wholeMatch(of: /^@e([1-9]\d*)$/) != nil
    }

    /// Error message for when a ref is invalid
    var refErrorMessage: String {
        if isRef {
            return "Invalid ref: \(self) (run safari-browser snapshot first)"
        }
        return "Element not found: \(self)"
    }
}
