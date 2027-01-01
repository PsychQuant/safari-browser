import Foundation

/// #353: how the window-level commands (`close`, `pdf`, `screenshot`, the native `upload` paths, and `open`
/// when it reveals an existing tab) name the window they resolved in every AppleScript they send afterwards.
///
/// Before this, each of them resolved a target and then acted through `ResolvedWindowTarget.windowIndex`, a
/// position in the window order, so a window raised between two Apple events redirected the later ones. The
/// resolution already carried the window's stable id; these helpers are where it is finally used.
extension SafariBridge {

    /// The window a window-level command acts on, as its scripts name it.
    enum ActingWindow: Sendable, Equatable {
        /// `window id W`: the id the resolution read.
        case id(Int)
        /// `window N`: no targeting flag was given (safari-browser#287), `--window N` stayed a position at
        /// command start (#354's note was written), or the enumeration record carries no id.
        case position(Int)

        var reference: String {
            switch self {
            case .id(let id): return "window id \(id)"
            case .position(let n): return "window \(n)"
            }
        }

        var windowID: Int? {
            if case .id(let id) = self { return id }
            return nil
        }
    }

    /// The one place that decides between the id and the position.
    ///
    /// - `named` is what `TargetOptions.resolve()` returned after `pinWindowAtStart()`.
    /// - A target that is still `.windowIndex` / `.windowTab` means the pin could not read an id: the command
    ///   stays positional for all of its steps, as the note it printed says, even when the resolver's own id
    ///   read answered afterwards.
    /// - No flag and no `--profile` keeps the position, so those scripts are the ones sent before #353.
    /// - A window id the user typed, or that the pin wrote, is the id: `--window-id` never falls back to a
    ///   position, whatever the resolution carried.
    static func actingWindow(for resolved: ResolvedWindowTarget, named: TargetDocument, profile: String?) -> ActingWindow {
        let scoped = !(profile ?? "").isEmpty
        switch named {
        case .windowIndex, .windowTab:
            return .position(resolved.windowIndex)
        case .frontWindow where !scoped:
            return .position(resolved.windowIndex)
        case .windowID(let id, _, _) where id > 0:
            return .id(id)
        default:
            if let id = resolved.windowID, id > 0 { return .id(id) }
            return .position(resolved.windowIndex)
        }
    }

    /// The target later bridge calls and miss wording use for a resolved window-level target.
    ///
    /// A `.windowID` the user typed, or that `pinWindowAtStart` wrote, is kept as it is: its `pinnedFrom` is what
    /// lets a miss say `window 2 (window id 5822 at command start)`.
    static func actedTarget(for resolved: ResolvedWindowTarget, named: TargetDocument, profile: String?) -> TargetDocument {
        switch actingWindow(for: resolved, named: named, profile: profile) {
        case .position(let n):
            if let tab = resolved.anchorTabIndex { return .windowTab(window: n, tabInWindow: tab) }
            return .windowIndex(n)
        case .id(let id):
            if case .windowID = named { return named }
            if let tab = resolved.anchorTabIndex {
                var rematch: UrlMatcher?
                if case .urlMatch(let matcher) = named { rematch = matcher }
                return .resolvedTab(windowID: id, tabInWindow: tab, rematch: rematch, profile: profile)
            }
            return .windowID(id)
        }
    }

    /// The profile a resolution still has to check. `pinWindowAtStart` checked a pinned id against `--profile`
    /// in the one enumeration it made; resolving that id again must not enumerate to check it a second time
    /// (document-targeting, "Window number resolved to its id at command start").
    static func profileStillToCheck(for named: TargetDocument, profile: String?) -> String? {
        if case .windowID(let windowID, _, let pinnedFrom?) = named,
           pinnedFrom.wasChecked(windowID: windowID, against: profile) {
            return nil
        }
        return profile
    }

    /// Resolve the target of a window-level command (#353): `resolveNativeTarget`, without checking a pinned
    /// id against `--profile` a second time, and with a miss worded for the profile all the same.
    ///
    /// A pinned `--window N` under `--profile` resolves through one small query that knows nothing of the
    /// profile. When the window closed since the pin, that query's miss is a bare note; the commands that carry
    /// the profile to their later calls list that profile's tabs instead (document-targeting, "Document not
    /// found surfaces discoverable error", item 8), so the miss is worded again here with the profile.
    static func resolveWindowLevelTarget(
        named: TargetDocument,
        firstMatch: Bool,
        warnWriter: ((String) -> Void)?,
        profile: String?
    ) async throws -> ResolvedWindowTarget {
        let stillToCheck = profileStillToCheck(for: named, profile: profile)
        do {
            return try await resolveNativeTarget(
                from: named, firstMatch: firstMatch, warnWriter: warnWriter, profile: stillToCheck)
        } catch SafariBrowserError.documentNotFound where stillToCheck == nil && !(profile ?? "").isEmpty {
            throw try await notFoundError(for: named, profile: profile, windowLevel: true)
        }
    }

    // MARK: - The URL check before acting

    /// How many characters of a URL the comparison with the URL that was read looks at. A `data:` URL can be megabytes long, and
    /// the comparison is part of every script.
    static let tabGuardURLPrefixLength = 2_000

    /// AppleScript lines that stop a script, before it acts on the tab bound to `_t`, when that tab is no longer
    /// the one the resolution matched. `nil` when the tab was not found by its URL: a tab named by its position
    /// (`--tab`, `--document`, `--tab-in-window`) has nothing to compare.
    ///
    /// The tab has to satisfy the flag still (#79's clause), and to have the address that was read: a neighbour that was
    /// loading when the flag was matched can satisfy it by the time that it takes the position. What is behind `#` may
    /// differ, because a page writes there while it is used. Where several tabs satisfied the flag (`firstMatch`), and
    /// where the window is named by its position, so that the tab can be one of another window, the whole address is
    /// compared, and so it is for `--url-regex`, which AppleScript cannot evaluate.
    ///
    /// One rule for every step of a command: the first script that acts, and each later step in the tab.
    static func tabGuardClause(named: TargetDocument, matchedURL: String?, firstMatch: Bool, byPosition: Bool = false) -> String? {
        guard case .urlMatch(let matcher) = named else { return nil }
        guard let matchedURL else {
            // Nothing to compare with: refuse rather than act unchecked.
            return "error \"SB_TARGET_CHANGED\" number 9001"
        }
        guard !firstMatch, !byPosition, let flag = urlGuardClause(for: matcher) else { return exactURLGuardClause(matchedURL) }
        return flag + "\n" + sameButForTheFragmentClause(matchedURL)
    }

    /// The clause for what a resolution found.
    static func tabGuardClause(for resolved: ResolvedWindowTarget, named: TargetDocument, firstMatch: Bool) -> String? {
        tabGuardClause(named: named, matchedURL: resolved.address, firstMatch: firstMatch, byPosition: (resolved.windowID ?? 0) <= 0)
    }

    /// The tab bound to `_t` shows the page of `url`, whatever is behind `#`. A longer address is compared by its first
    /// `tabGuardURLPrefixLength` characters.
    static func sameButForTheFragmentClause(_ url: String) -> String {
        let page = String(url.prefix { $0 != "#" })
        guard page.count <= tabGuardURLPrefixLength else { return exactURLGuardClause(page) }
        return """
            considering case
            if (URL of _t) is not equal to "\(page.escapedForAppleScript)" then
            if (URL of _t) does not start with "\(page.escapedForAppleScript)#" then error "SB_TARGET_CHANGED" number 9001
            end if
            end considering
            """
    }

    /// The tab bound to `_t` still shows `url` (case-sensitively); a longer URL is compared by its first
    /// `tabGuardURLPrefixLength` characters.
    static func exactURLGuardClause(_ url: String) -> String {
        let comparison: String
        if url.count > tabGuardURLPrefixLength {
            comparison = "(URL of _t) does not start with \"\(String(url.prefix(tabGuardURLPrefixLength)).escapedForAppleScript)\""
        } else {
            comparison = "(URL of _t) is not equal to \"\(url.escapedForAppleScript)\""
        }
        return [
            "considering case",
            "if \(comparison) then error \"SB_TARGET_CHANGED\" number 9001",
            "end considering",
        ].joined(separator: "\n")
    }

    /// A URL check clause (`tabGuardClause`) rewritten to compare a value the script already read into
    /// `variable`, in place of reading `URL of _t` again. Only the operand of a comparison is replaced, the first of
    /// its line; the pattern literal after it is left alone, and has no line break of its own (`escapedForAppleScript`).
    static func guardClause(_ clause: String, onValue variable: String) -> String {
        clause.components(separatedBy: "\n").map { line in
            guard let operand = line.range(of: "if (URL of _t) "), line[..<operand.lowerBound].allSatisfy({ $0 == " " }) else { return line }
            return line.replacingCharacters(in: operand, with: "if \(variable) ")
        }.joined(separator: "\n")
    }

    /// The error numbers a window-level script ends with. `translatingWindowLevelMarkers` reads the number at
    /// the end of the error text, never the text itself (#218): the scripts it wraps include System Events
    /// blocks, whose error text can carry a window name, which is a page title.
    enum WindowLevelMarker {
        /// `SB_TARGET_CHANGED`: the URL check, or the check that a named tab is still its window's current tab.
        static let targetChanged = 9001
        /// `SB_WINDOW_GONE`: the window a script was to act on is no longer open.
        static let windowGone = 9002
        /// `SB_TAB_GONE`: the window is open but has no tab at the position the resolution named.
        static let tabGone = 9003
    }

    /// Runs `body`, turning the markers a window-level script ends with into the errors a caller reads:
    /// `SB_TARGET_CHANGED` (9001) becomes `targetChangedBeforeActing`, and `SB_WINDOW_GONE` (9002) and
    /// `SB_TAB_GONE` (9003) become the miss `notFoundError` words for `target`. The file-dialog scripts go
    /// straight to `osascript` and never pass through `runTargetedAppleScript`, which is why they announce a
    /// missing window or tab themselves.
    ///
    /// `stage` says what the command had already done when the wrapped step runs; the target-changed error
    /// repeats it, so its text never claims that nothing was done after a tab was switched.
    ///
    /// `translateNotFound` also turns a bare "object not found" (-1719 / -1728) into that miss. It is for the
    /// one Safari script that reaches here untranslated: a read on `.anchoredCurrentTab`, whose
    /// errors `runTargetedAppleScript` passes through as they are. It must stay off for the file-dialog
    /// scripts, where System Events answers -1728 for a button or a sheet that is not there. With it, a miss
    /// the wrapped call already translated without the profile (a read on `window id W`, which takes no
    /// profile so that the windows are not enumerated a second time) is worded again with the profile, so one
    /// command words a closed window one way.
    static func translatingWindowLevelMarkers<T>(
        target: TargetDocument,
        profile: String?,
        translateNotFound: Bool = false,
        stage: SafariBrowserError.TargetChangeStage = .beforeAnyAction,
        isolation: isolated (any Actor)? = #isolation,
        _ body: () async throws -> T
    ) async throws -> T {
        do {
            return try await body()
        } catch SafariBrowserError.appleScriptFailed(let message) {
            switch appleScriptErrorCode(in: message) {
            case WindowLevelMarker.targetChanged?:
                throw SafariBrowserError.targetChangedBeforeActing(expected: targetDescription(target), stage: stage)
            case WindowLevelMarker.windowGone?, WindowLevelMarker.tabGone?:
                throw try await notFoundError(for: target, profile: profile, windowLevel: true)
            case let code? where translateNotFound && (code == -1719 || code == -1728):
                throw try await notFoundError(for: target, profile: profile, windowLevel: true)
            default:
                throw SafariBrowserError.appleScriptFailed(message)
            }
        } catch SafariBrowserError.documentNotFound where translateNotFound && rewordsMissUnderProfile(target, profile: profile) {
            throw try await notFoundError(for: target, profile: profile, windowLevel: true)
        }
    }

    /// Whether a miss on `target` reads differently with the profile: an id-based target under `--profile`.
    static func rewordsMissUnderProfile(_ target: TargetDocument, profile: String?) -> Bool {
        guard !(profile ?? "").isEmpty else { return false }
        switch target {
        case .windowID, .resolvedTab: return true
        default: return false
        }
    }

    /// The first statement of a script that acts on `window id W` outside `runTargetedAppleScript`.
    static func windowGoneCheck(windowID: Int) -> String {
        "if not (exists window id \(windowID)) then error \"SB_WINDOW_GONE\" number \(WindowLevelMarker.windowGone)"
    }

    /// Stops a script before it binds `tab <tab>` of a window that has fewer tabs: the tab the resolution
    /// named is gone. Without it the bind raises -1719, which the file-dialog scripts cannot tell from a
    /// System Events answer.
    static func tabGoneCheck(windowReference: String, tab: Int) -> String {
        "if (count of tabs of \(windowReference)) < \(tab) then error \"SB_TAB_GONE\" number \(WindowLevelMarker.tabGone)"
    }

    // MARK: - A step in a named tab

    /// What a window-level command adds to a step that runs in a named tab of `window id W` after the
    /// resolution: `screenshot`'s page steps, and the read of a native `upload`.
    ///
    /// By position and current-tab alone, a tab cannot be told from the neighbour that took its position when
    /// it closed (Safari gives tabs no stable id). A tab found by its URL has one more piece of evidence, which
    /// `urlGuard` looks at (`tabGuardClause`). Two tabs with the same URL, or with the same first 2,000 characters of
    /// a longer one, cannot be told apart by it. `nil` for a tab named by its position.
    struct AnchoredStepChecks: Sendable, Equatable {
        let urlGuard: String?
    }

    /// The checks of a step in the tab `resolved` names.
    static func stepChecks(for resolved: ResolvedWindowTarget, named: TargetDocument, firstMatch: Bool) -> AnchoredStepChecks {
        AnchoredStepChecks(urlGuard: tabGuardClause(for: resolved, named: named, firstMatch: firstMatch))
    }

    /// The statements an anchored script runs between binding `_w` and acting in `tab <tab> of _w`.
    ///
    /// Without `checks` it is the one check `js`, `wait` and `save-pdf` make (#180): the tab is still the
    /// window's current tab. With them, three, in this order: the window has a tab at that position
    /// (`SB_TAB_GONE`: with fewer tabs the position is neither there nor current, and the answer has to be
    /// "gone"); that tab is current; and it passes the URL check when it was found by its URL.
    static func anchoredStepStatements(windowID: Int, tab: Int, checks: AnchoredStepChecks?) -> [String] {
        let current = "if (index of current tab of _w) is not \(tab) then error \"SB_TARGET_CHANGED: tab \(tab) is no longer the current tab of window id \(windowID)\" number \(WindowLevelMarker.targetChanged)"
        guard let checks else { return [current] }
        var lines = [tabGoneCheck(windowReference: "_w", tab: tab), current]
        if let urlGuard = checks.urlGuard {
            lines += ["set _t to tab \(tab) of _w", urlGuard]
        }
        return lines
    }

    // MARK: - close

    /// The one script `close` sends. With a tab it closes that tab, after the URL check when there is one;
    /// without, the window's current tab. It answers where the tab was (`TabPlace`), read before it closes, and what became of it.
    ///
    /// No statement makes a tab current: closing a background tab leaves the visible tab alone (#348).
    static func closeTabScript(windowReference ref: String, tab: Int?, guardClause: String?) -> String {
        var lines = [
            "tell application \"Safari\"",
            "if (count of windows) = 0 then",
            "error \"Safari has no windows — nothing to close\"",
            "end if",
            // #93: a window with no tab would answer -1728, which reads as a window that is not there.
            "if (count of tabs of \(ref)) = 0 then",
            "error \"\(ref) has no tabs — nothing to close\"",
            "end if",
            // An id that was given is not asked for: the tab is looked for by it later.
            "set _own to \(ref.hasPrefix("window id ") ? String(ref.dropFirst("window id ".count)) : "id of \(ref)")",
        ]
        if let tab { lines += [tabGoneCheck(windowReference: ref, tab: tab), "set _t to tab \(tab) of \(ref)"] }
        lines += [
            "set _slot to \(tab.map(String.init) ?? "(index of current tab of \(ref))")",
            // The addresses stay in the script: they are those of other pages of the person too.
            // A tab that loads can make this fail, or the list shorter. Then the number of tabs alone decides.
            "set _before to count of tabs of \(ref)",
            "set _listed to false",
            "try",
            "set _urls to URL of every tab of \(ref)",
            "set _mine to item _slot of _urls",
            "set _listed to (count of _urls) is _before",
            "end try",
        ]
        if !ref.hasPrefix("window id ") {
            lines.append("if (id of \(ref)) is not _own then error \"SB_TARGET_CHANGED\" number 9001")
        }
        if tab != nil {
            if let guardClause { lines.append(guardClause) }
            lines.append("close _t")
        } else {
            lines += [
                "if (index of current tab of \(ref)) is not _slot then error \"SB_TARGET_CHANGED\" number 9001",
                "close current tab of \(ref)",
            ]
        }
        lines += [
            // A window without an id cannot be asked about.
            "if _own is missing value then return \"\(Self.closeNotAsked)\"",
            "set _place to (_own as text) & \",\" & _slot",
            closeObservation,
            "end tell",
        ]
        return lines.joined(separator: "\n")
    }

    static let closeNotAsked = "unasked"

    /// Safari takes the close of a window that has a dialog and carries it out when the dialog is answered (#595). So it is
    /// asked for a second (longer when it stops answering) what became of the tab. It is closed when the window is gone, or when
    /// the window has fewer tabs and the address of the tab is there less often than before. Safari has no id for a tab, so
    /// that is as near as it gets: the other tabs are not compared, because one that loads meanwhile says nothing about this one.
    static let closeObservation = """
        set _outcome to ",open"
        repeat 20 times
        try
        with timeout of 1 second
        set _left to count of tabs of window id _own
        end timeout
        if _left is not _before then set _outcome to ",changed"
        if _left < _before then
        if _left is 0 or not _listed then return _place & ",closed"
        with timeout of 1 second
        try
        set _now to URL of every tab of window id _own
        on error number _n
        if _n is -1712 then error number -1712
        error number -2700
        end try
        end timeout
        set _gone to 0
        considering case
        repeat with _u in _urls
        if (contents of _u) is _mine then set _gone to _gone + 1
        end repeat
        repeat with _u in _now
        if (contents of _u) is _mine then set _gone to _gone - 1
        end repeat
        end considering
        if _gone > 0 then return _place & ",closed"
        end if
        on error number _n
        if _n is -1728 or _n is -1719 then return _place & ",closed"
        if _n is -1712 then exit repeat
        end try
        delay 0.05
        end repeat
        return _place & _outcome
        """

    /// Close the tab a window-level resolution named (#353, #348): one Apple event, by window id when one was
    /// read, and never a tab switch first.
    /// Answers where the closed tab was; nil for a window without an id.
    @discardableResult
    static func closeResolvedTab(
        _ resolved: ResolvedWindowTarget, named: TargetDocument, firstMatch: Bool, profile: String?
    ) async throws -> TabPlace? {
        let window = actingWindow(for: resolved, named: named, profile: profile)
        let target = actedTarget(for: resolved, named: named, profile: profile)
        let script = closeTabScript(
            windowReference: window.reference,
            tab: resolved.anchorTabIndex,
            guardClause: tabGuardClause(for: resolved, named: named, firstMatch: firstMatch))
        return try await translatingWindowLevelMarkers(target: target, profile: profile) {
            let answer: String
            do {
                answer = try await runTargetedAppleScript(script, target: target, profile: profile, windowLevel: true)
            } catch SafariBrowserError.processTimedOut, DaemonClient.Error.requestOutcomeUnknown {
                throw TabStaysOpen(unconfirmedWindow: window.windowID, tab: resolved.anchorTabIndex)
            } catch SafariBrowserError.appleScriptFailed(let message)
                where appleScriptErrorCode(in: message) == -1712 || appleScriptErrorCode(in: message) == -609 {
                throw TabStaysOpen(unconfirmedWindow: window.windowID, tab: resolved.anchorTabIndex)
            }
            return try confirmedClose(answer, windowID: window.windowID, tab: resolved.anchorTabIndex)
        }
    }

    // MARK: - Bringing a named tab forward

    /// Statements that stop when the window has no such tab (`SB_TAB_GONE`), bind the tab to `_t`, run the URL
    /// check when there is one, and make the tab the window's current tab when it is not. A tab that is already current is checked and left alone, so the
    /// check runs whether or not the tab was current when it was resolved.
    ///
    /// With `readingURLInto` the address of the tab is read once, into that variable, and the check is made on it: what
    /// the script compares with later is then the address that passed the check, not one that a redirect put there since.
    static func bringTabForwardStatements(
        windowReference: String, tab: Int, guardClause: String?, readingURLInto variable: String? = nil
    ) -> [String] {
        var lines = [
            tabGoneCheck(windowReference: windowReference, tab: tab),
            "set _t to tab \(tab) of \(windowReference)",
        ]
        if let variable { lines.append("set \(variable) to URL of _t") }
        if let guardClause { lines.append(variable.map { self.guardClause(guardClause, onValue: $0) } ?? guardClause) }
        lines.append("if (index of current tab of \(windowReference)) is not \(tab) then set current tab of \(windowReference) to _t")
        return lines
    }

    /// One script that brings tab `tab` of the window forward (`bringTabForwardStatements`).
    static func bringTabForwardScript(windowReference: String, tab: Int, guardClause: String?) -> String {
        (["tell application \"Safari\""]
            + bringTabForwardStatements(windowReference: windowReference, tab: tab, guardClause: guardClause)
            + ["end tell"]).joined(separator: "\n")
    }

    /// Check the tab the resolution named and make it current when it is not; nothing is sent when the target
    /// names no tab. Used by the native `upload` paths, whose file-input click has to come between this and the
    /// dialog script. The switch is a passively interfering side effect that `--native` / `--allow-hid`
    /// authorize (non-interference).
    static func bringResolvedTabForward(
        _ resolved: ResolvedWindowTarget, named: TargetDocument, firstMatch: Bool, profile: String?
    ) async throws {
        guard let tab = resolved.anchorTabIndex else { return }
        let window = actingWindow(for: resolved, named: named, profile: profile)
        let target = actedTarget(for: resolved, named: named, profile: profile)
        let script = bringTabForwardScript(
            windowReference: window.reference,
            tab: tab,
            guardClause: tabGuardClause(for: resolved, named: named, firstMatch: firstMatch))
        try await translatingWindowLevelMarkers(target: target, profile: profile) {
            _ = try await runTargetedAppleScript(script, target: target, profile: profile, windowLevel: true)
        }
    }

    /// The document a native upload reads once the target is resolved and brought forward.
    ///
    /// For a named tab of a window with an id it is `.anchoredCurrentTab`: the read checks, in
    /// its own script, that the tab is still that window's current tab, and stops when it is not. It does not
    /// resolve the target again, as a `.resolvedTab` with a matcher would (#79): a file dialog opened from
    /// whichever tab a second resolution found is not what the user asked for. Any other target is
    /// `actedTarget`.
    static func clickTarget(for resolved: ResolvedWindowTarget, named: TargetDocument, profile: String?) -> TargetDocument {
        if case .id(let id) = actingWindow(for: resolved, named: named, profile: profile),
           let tab = resolved.anchorTabIndex {
            return .anchoredCurrentTab(windowID: id, tabInWindow: tab, profile: profile)
        }
        // The front window of a command that names nothing: its error lists no other window's tabs (#515).
        if case .frontWindow = named, (profile ?? "").isEmpty { return .frontWindow }
        return actedTarget(for: resolved, named: named, profile: profile)
    }

    // MARK: - screenshot

    /// The AppleScript half of finding the window to capture: the window's bounds (`x1,y1,x2,y2`) and its name,
    /// read as a list in source form so no character of the name is a separator (#363). By id it is one script,
    /// and a window that is gone is `documentNotFound`; by position it is the two scripts sent before #353 (an
    /// existence probe that does not depend on the window having a tab, #86, then the read).
    static func readCaptureGeometry(
        window: ActingWindow, missTarget: TargetDocument, profile: String?
    ) async throws -> (bounds: String, name: String) {
        let script = windowBoundsAndNameScript(windowReference: window.reference)
        let text: String
        switch window {
        case .id:
            text = try await runTargetedAppleScript(
                script, target: missTarget, profile: profile, sourceForm: true, windowLevel: true)
        case .position(let index):
            _ = try await runTargetedAppleScript(
                windowExistenceValidationScript(windowIndex: index), target: .windowIndex(index))
            text = try await runAppleScriptSourceForm(script)
        }
        return try decodeWindowBoundsAndName(text, windowReference: window.reference)
    }

    // MARK: - open: reveal an existing tab

    /// Layers 2 and 3 of the spatial gradient in one script: check that the tab still shows `url`, make it
    /// current when it is not, and for another window raise it and activate Safari. `window` is the id the
    /// enumeration read, or the position when its record carries none: the same statements either way, the
    /// raise last, because once a window named by position is raised its position is 1.
    static func focusExistingScript(window: ActingWindow, tab: Int, url: String, raise: Bool) -> String {
        let reference = window.reference
        var lines = ["tell application \"Safari\""]
        lines += bringTabForwardStatements(
            windowReference: reference, tab: tab,
            guardClause: urlGuardClause(for: .exact(url)) ?? exactURLGuardClause(url))
        if raise { lines += ["set index of \(reference) to 1", "activate"] }
        lines.append("end tell")
        return lines.joined(separator: "\n")
    }

    // MARK: - screenshot: the page steps

    /// The document the page steps of `screenshot --full` / `--element` run in (the size read, the scroll and
    /// its restore, the element-bounds read), once the window is known by its id.
    ///
    /// A target that names a tab was refused unless that tab is its window's current tab, so the steps use
    /// `.anchoredCurrentTab`: each checks, in its own script, that the tab is still current, and fails when it
    /// is not, because the pixels would then be another tab's. A target that names only the window reads the
    /// window's current tab, which is the tab the capture shows. When the window is named by its position, they go to
    /// what this resolution found: the flags are not resolved a second time (#233).
    static func pageTarget(for resolved: ResolvedWindowTarget, named: TargetDocument, profile: String?) -> TargetDocument {
        guard case .id(let id) = actingWindow(for: resolved, named: named, profile: profile) else {
            // The window that is captured is looked up this way too; `CaptureTarget.settled(on:)` then names it for the
            // steps. An id that was read after the pin gave up is not used: the window at the position can be another one.
            return .windowIndex(resolved.windowIndex)
        }
        if let tab = resolved.anchorTabIndex {
            return .anchoredCurrentTab(windowID: id, tabInWindow: tab, profile: profile)
        }
        if case .windowID(_, nil, _) = named { return named }
        return .windowID(id)
    }
}
