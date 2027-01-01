import ArgumentParser
import Foundation

struct JSCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "js",
        abstract: "Execute JavaScript in the current tab"
    )

    @Option(name: .long, help: "Execute JavaScript from a file")
    var file: String?

    @Option(name: .long, help: "Write result to file (for large outputs)")
    var output: String?

    @Flag(name: .long, help: "Use chunked read for large results")
    var large = false

    @Argument(help: "JavaScript code to execute")
    var code: String?

    @OptionGroup var target: TargetOptions

    func validate() throws {
        if file == nil && code == nil {
            throw ValidationError("Provide JavaScript code as an argument or use --file")
        }
    }

    func run() async throws {
        try await PageVisibilityWatch.reading {
            try await BlockingDialogGate.withSingleProbe { try await runCommand() }
        }
    }

    /// Where the notes of a run go; stderr without it.
    @TaskLocal static var note: (@Sendable (String) -> Void)?
    private static func write(_ text: String) {
        if let note { note(text) } else { FileHandle.standardError.write(Data(text.utf8)) }
    }

    private func runCommand() async throws {
        let jsCode: String
        if let file {
            let path = (file as NSString).expandingTildeInPath
            guard FileManager.default.fileExists(atPath: path) else {
                throw SafariBrowserError.fileNotFound(file)
            }
            jsCode = try String(contentsOfFile: path, encoding: .utf8)
        } else {
            jsCode = code!
        }

        // #82: the code navigated — reported, and there is no result. Printing nothing is right; writing
        // nothing over a file the user named is too: `--output` used to truncate it to zero bytes and exit 0.
        guard let result = try await outcome(of: jsCode) else {
            if let output {
                throw SafariBrowserError.appleScriptFailed(
                    "The page navigated away while the code ran, so there is no result to write. \(output) was left as it was.")
            }
            return
        }

        if let output {
            let path = (output as NSString).expandingTildeInPath
            try result.write(toFile: path, atomically: true, encoding: .utf8)
            FileHandle.standardError.write(Data("Written \(result.utf8.count) bytes to \(output)\n".utf8))
        } else if !result.isEmpty {
            print(result)
        }
    }

    private func outcome(of jsCode: String) async throws -> String? {
        try await BackgroundTabs.check(target, for: .changes)
        let (named, firstMatch, _) = target.resolveWithFirstMatch()
        return try await Self.value(of: jsCode, in: named, firstMatch: firstMatch, warnWriter: Self.write,
                                    profile: target.resolveProfile(), inChunks: large || output != nil,
                                    settled: target.noteUnreadWindow)   // #377; `exec` says it for its steps
    }

    /// What the code gives, as `run` prints it; nil when the code took the page to another address. A `js` step that `exec`
    /// runs in its own process comes here as well (#283): there is one way to run code, so the same code has one answer.
    /// Its target was settled before, and against the profile. `given` is what the user gave.
    static func value(
        of jsCode: String, in initialTarget: SafariBridge.TargetDocument, given: (target: SafariBridge.TargetDocument, profile: String?)? = nil,
        firstMatch: Bool, warnWriter: ((String) -> Void)?, profile within: String? = nil, inChunks: Bool = false,
        settled: ((SafariBridge.TargetDocument) -> Void)? = nil
    ) async throws -> String? {
        // Resolve once at the command boundary so (a) `--first-match`
        // multi-match fires its stderr warning at most once and (b)
        // downstream internal `doJavaScript` calls (store/read-length/
        // read-result/delete) reuse the resolved window and tab position.
        // URL-selected targets carry an in-script URL guard and bounded
        // retry (#79); positional targets do not have stable tab identity.
        // an enumeration record without a window id (`missing value`) degrades to positional
        // `.windowTab` / `.windowIndex`.
        //
        // #180: positional targets (`--window N --tab-in-window M`,
        // `--window N`, no flag) are anchored here too. `.resolvedTab` and
        // `.anchoredCurrentTab` skip repeated enumeration. Before this,
        // `.windowTab` cost one full enumeration per step (six round-trips).
        // #255: the default path now needs one `do JavaScript` after the
        // anchor; `--large` / `--output` still issue several.
        let documentTarget: SafariBridge.TargetDocument
        do {
            documentTarget = try await SafariBridge.resolveToAnchoredTarget(
                initialTarget, firstMatch: firstMatch, warnWriter: warnWriter, profile: within)
        } catch let error as SafariBrowserError {
            // The current tab of a window could not be read. The command goes on without it when the user gave a position
            // or a profile, and stops when they gave the id (#283).
            guard let given, case .documentNotFound = error, case .windowID(let id, nil, let pinnedFrom) = initialTarget else { throw error }
            switch given.target {
            case .frontWindow, .windowIndex: documentTarget = initialTarget
            default: throw SafariBridge.currentTabNotRead(ofWindowID: id, pinnedFrom: pinnedFrom, profile: given.profile)
            }
        }
        settled?(documentTarget)
        // #482: a window that Safari gives no id for is a number of Safari's own by now. The reads of the address would
        // count it within the profile once more.
        let profile: String?
        switch documentTarget {
        case .windowIndex, .windowTab: profile = nil
        default: profile = within
        }
        do {
            if inChunks {
                return try await runLargePath(jsCode, target: documentTarget, firstMatch: firstMatch, warnWriter: warnWriter, profile: profile)
            } else {
                return try await runNonLargePath(
                    jsCode, target: documentTarget, firstMatch: firstMatch,
                    warnWriter: warnWriter, profile: profile)
            }
        } catch let error as SafariBrowserError {
            // A window id that was read for `--window N` knows that N, and what the user gave may not any more.
            var original = given?.target ?? initialTarget
            if case .windowID(_, _, .some) = initialTarget { original = initialTarget }
            var anchored = documentTarget   // a step has its profile in `given` only, and the error names it (#534)
            if case .anchoredCurrentTab(let id, let tab, nil) = documentTarget { anchored = .anchoredCurrentTab(windowID: id, tabInWindow: tab, profile: given?.profile) }
            throw Self.anchoredFailure(error, original: original, anchored: anchored)
        }
    }

    /// #180 verify R1: once a positional target is anchored to
    /// `tab T of window id W`, a mid-command -1719 / -1728 is translated by the
    /// bridge into `documentNotFound`, whose message lists every open tab of
    /// every window and profile. The default target never produced that
    /// listing before it was anchored (the bridge passes `.frontWindow`
    /// failures through untouched), so anchoring would have widened what a
    /// failed `js` prints. Report the vanished tab by the target the user
    /// actually gave instead. Targets that were not positional, or failures
    /// before anchoring, pass through unchanged.
    static func anchoredFailure(
        _ error: SafariBrowserError,
        original: SafariBridge.TargetDocument,
        anchored: SafariBridge.TargetDocument
    ) -> SafariBrowserError {
        switch anchored {
        case .anchoredCurrentTab(let windowID, let tab, let profile):
            // The current-tab guard trips as SB_TARGET_CHANGED; a closed tab or
            // window surfaces as -1719 / -1728. Both mean the anchored tab is
            // no longer where the command started.
            guard SafariBridge.isTargetDangleError(error) else { return error }
            let anchor = "window id \(windowID) tab \(tab) at command start"
            switch original {
            case .windowIndex(let n):
                return .anchoredTargetChanged(target: "the current tab of window \(n) (\(anchor))")
            case .windowID(let id, _, let pinnedFrom):
                // #354 verify F4: an id an `exec --window N` step received names that N. The anchor already
                // names the id, so the window is `window N` or `window id W`, not both forms.
                let window = pinnedFrom.map { "window \($0.window)" } ?? "window id \(id)"
                return .anchoredTargetChanged(target: "the current tab of \(window) (\(anchor))")
            case .frontWindow where profile?.isEmpty == false:
                // Another window can be in front of it.
                return .anchoredTargetChanged(target: "the current tab of the front window of profile \"\(profile ?? "")\" (\(anchor))")
            default:
                return .anchoredTargetChanged(target: "the front window's current tab (\(anchor))")
            }
        case .resolvedTab(let windowID, let tab, .none, _):
            // A position-named tab that vanished: the translated not-found
            // error lists every profile's tabs; name the target instead
            // (`--document N` too, #168 verify R2).
            guard case .documentNotFound = error else { return error }
            switch original {
            case .windowTab(let w, let t):
                return .anchoredTargetChanged(target: "window \(w) tab \(t) (window id \(windowID) at command start)")
            case .documentIndex(let n):
                return .anchoredTargetChanged(target: "document \(n) (window id \(windowID) tab \(tab) at command start)")
            case .windowID(let w, let t?, let pinnedFrom):
                // #352: `--window-id W --tab-in-window T`, checked at command
                // start by `resolveToAnchoredTarget`. #354: the N it was pinned from, if any.
                return .anchoredTargetChanged(target: SafariBridge.windowIDDescription(w, tab: t, pinnedFrom: pinnedFrom))
            default:
                return error
            }
        default:
            return error
        }
    }

    /// #76 non-large protocol, one-call form (#255).
    ///
    /// #82: returns `nil` when the user's own code navigated the page. The reply travels in the
    /// document that navigation replaces, so a successful navigation is indistinguishable from a
    /// lost reply unless the URL is checked explicitly. Reporting it as an error would tell the
    /// caller a navigation that plainly succeeded had failed.
    ///
    /// The success path is ONE `do JavaScript`: the wrapper returns its own outcome
    /// (`JSWrapper.parseInline`), and the tab's URL is read in the same AppleScript, just before
    /// the code runs (`preNavURL`). It used to be seven round trips.
    ///
    /// Which form runs is `JSSyntaxHint.formsToTry`: when a form is known to compile, only that
    /// form runs, so a missing reply is not answered by running the code again. When neither
    /// form compiles locally, the input is over the hint's size limit, or the hint cannot be
    /// computed, both are tried in turn (the old behaviour): a form Safari did parse but whose
    /// reply was lost, with the URL unchanged, can still run twice.
    private static func runNonLargePath(
        _ jsCode: String,
        target initialTarget: SafariBridge.TargetDocument,
        firstMatch: Bool,
        warnWriter: ((String) -> Void)?,
        profile: String?
    ) async throws -> String? {
        // #233: the tab the code was sent to, when that is another one than the target was resolved to.
        var documentTarget = initialTarget
        var preNavURL: String?
        // Whether the code ran, or will when it is sent. Only then can it have been the code that took the page elsewhere.
        // With two forms to try it is known to parse in neither, or is too long to be checked: a page that leaves by
        // itself, before or between the two, looks the same as a navigation then.
        var codeRuns = false
        do {
            // #76: user code is inlined into the injected string instead of routed through
            // page-context eval() — strict-CSP pages refuse eval, while `do JavaScript` itself
            // is UA-privileged and exempt.
            let forms = JSSyntaxHint.formsToTry(for: jsCode)
            codeRuns = forms.count == 1
            for (attempt, form) in forms.enumerated() {
                let wrapper = form == .expression
                    ? JSWrapper.inlineExpression(jsCode) : JSWrapper.inlineStatement(jsCode)
                let reply: String
                if attempt == 0 {
                    let split = JSWrapper.splitCapturedURL(try await SafariBridge.doJavaScript(
                        wrapper, following: &documentTarget, firstMatch: firstMatch,
                        warnWriter: warnWriter, captureURL: true))
                    preNavURL = split.url
                    reply = split.output
                } else {
                    let before = documentTarget
                    reply = try await SafariBridge.doJavaScript(
                        wrapper, following: &documentTarget, firstMatch: firstMatch, warnWriter: warnWriter)
                    if documentTarget != before { preNavURL = nil }  // the address of the other tab
                }
                switch JSWrapper.parseInline(reply) {
                case .value(let value):
                    return value
                case .error(let message):
                    // #76: user code calling eval()/new Function() on a strict-CSP page surfaces
                    // here as a caught EvalError — append the hint.
                    throw SafariBrowserError.appleScriptFailed(
                        "JavaScript error: \(TerminalText.visible(message))\(JSWrapper.cspEvalHint(for: message) ?? "")")
                case .stored(let slot, let length):
                    codeRuns = true
                    do {
                        return try await readStoredResult(
                            slot: slot, length: length, target: documentTarget, firstMatch: firstMatch)
                    } catch where ResultSlot.isIncompleteTransfer(error) {
                        // #82: the page was left between the wrapper's reply and the read, so the slot went
                        // with it. That is a navigation, not a damaged transfer.
                        if let navURL = try await Self.navigatedAwayURL(
                            from: preNavURL, target: documentTarget,
                            firstMatch: firstMatch, profile: profile) {
                            Self.reportNavigation(to: navURL)
                            return nil
                        }
                        throw error
                    }
                case .invalidSlot:
                    throw SafariBrowserError.appleScriptFailed(
                        "JavaScript result slot: the reply named a place for the result that is not a valid slot name, so it was not read. The code ran; it was not run again. Use --large to read the result.")
                case .damaged(let expected, let actual):
                    throw SafariBrowserError.appleScriptFailed(
                        "JavaScript reply damaged: the wrapper reported \(expected) UTF-16 units and \(actual) arrived, or the end of the reply is missing. The code ran; it was not run again. Use --large to read the result in chunks.")
                case .notRun:
                    // #82: nothing came back. Check for a navigation first: the reply went
                    // with the old document.
                    if let navURL = try await Self.navigatedAwayURL(
                        from: preNavURL, target: documentTarget,
                        firstMatch: firstMatch, profile: profile) {
                        guard codeRuns else { throw SafariBrowserError.appleScriptFailed(Self.unknownRunMessage) }
                        Self.reportNavigation(to: navURL)
                        return nil
                    }
                    // A form that parsed and produced no reply has run (see above): do not try
                    // another. Only the unhinted both-forms case moves on to the second form.
                    if forms.count == 1 {
                        throw SafariBrowserError.appleScriptFailed(Self.noReplyMessage)
                    }
                }
            }
            throw SafariBrowserError.appleScriptFailed(
                "JavaScript syntax error: the provided code parses neither as an expression nor as a function body. (Safari's `do JavaScript` swallows the SyntaxError detail; check the code with a linter.)"
            )
        } catch let error as SafariBrowserError {
            // The wrapper ran but a later round-trip found the tab somewhere else — settle it as
            // navigation if the URL agrees, otherwise the original error stands.
            guard codeRuns else { throw error }
            try await Self.settleNavigationOrRethrow(
                error, preNavURL: preNavURL, target: documentTarget,
                firstMatch: firstMatch, profile: profile)
            return nil
        }
    }

    /// The page went elsewhere, and the code is not known to parse (see `codeRuns`).
    static let unknownRunMessage =
        "JavaScript: the page went to another address while the command ran. The code parses neither as an expression nor as a function body here, or is too long to be checked, so it is not known whether it ran or took the page there."

    /// The code parsed and Safari returned nothing, and the tab's URL did not change.
    static let noReplyMessage =
        "JavaScript returned no reply. The code parsed, so it most likely ran, but its reply did not come back: the page may have reloaded or navigated to the same address, or the result could not be passed back. It was not run again. Use --large to read a large or unusual result in chunks."

    /// A result above `JSWrapper.inlineResultLimit` was parked by the wrapper in a slot of this call's own
    /// (the page named it; `ResultSlot`): read it back chunk by chunk, checking every chunk, then remove it.
    ///
    /// The first read used to be one plain `do JavaScript` that fell back to chunks when it came back
    /// empty. An empty answer cannot tell "too long to hand back" from "the slot is gone", and a plain
    /// answer cannot be checked; chunks can, so every read is a chunk now (a result of 131073 to 262144
    /// units is one chunk, so one read, as before).
    private static func readStoredResult(
        slot: ResultSlot,
        length: Int,
        target documentTarget: SafariBridge.TargetDocument,
        firstMatch: Bool
    ) async throws -> String {
        do {
            let value = try await SafariBridge.readResultSlot(
                slot, length: length, target: documentTarget, firstMatch: firstMatch)
            await SafariBridge.removeResultSlot(slot, target: documentTarget, firstMatch: firstMatch)
            return value
        } catch {
            await SafariBridge.removeResultSlot(slot, target: documentTarget, firstMatch: firstMatch, after: error)
            throw error
        }
    }

    /// #82: the URL the target now sits on, if the user's code navigated away
    /// from `preURL` — `nil` when it did not move (or when either read failed,
    /// which stays conservative: an unknown URL is treated as "no navigation"
    /// so the existing parse-failure path still runs).
    ///
    /// Same-URL navigation (`location.reload()`, a form post back to the same
    /// address) is invisible to this check by construction. On the plain path those cases still
    /// fall through to the retry when both forms are being tried (neither compiled
    /// locally, input over the hint limit), so a reload can still fire twice there; with a
    /// single hinted form the missing reply is reported as `noReplyMessage`. The
    /// `--large` / `--output` path does not depend on this check for that: it reads from
    /// its slot whether the code started (#257 B2, #260) and never sends it twice.
    static func navigatedAwayURL(
        from preURL: String?,
        target: SafariBridge.TargetDocument,
        firstMatch: Bool,
        profile: String?
    ) async throws -> String? {
        guard let preURL else { return nil }
        guard let nowURL = await currentURLIgnoringGuard(
            of: target, firstMatch: firstMatch, profile: profile)
        else { return nil }
        let before = preURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let after = nowURL.trimmingCharacters(in: .whitespacesAndNewlines)
        return after != before && !after.isEmpty ? after : nil
    }

    /// #233: what the tab showed before the code of `--large` was sent, to tell afterwards whether that tab navigated.
    ///
    /// Its result is read in several steps, so the tab can be closed or moved in between, and then another tab is in
    /// its place. Safari has no tab id: only when every other tab of the window is still there, in its order, is the
    /// change this tab's own (tabs that were opened meanwhile, by the code for one, do not matter). Otherwise the
    /// caller's error stands. A tab that was closed, with a new one opened in its place, looks the same.
    struct TabBefore {
        private enum Place { case tab(Int, window: Int, urls: [String]), positional(url: String, read: () async -> String?) }
        private let place: Place

        static func read(_ target: SafariBridge.TargetDocument, firstMatch: Bool, profile: String?) async -> TabBefore? {
            switch target {
            case .resolvedTab(let window, let tab, _, _), .anchoredCurrentTab(let window, let tab, _):
                BlockingDialogGate.shared.check(.id(window))
                guard let urls = try? await SafariBridge.tabURLs(windowID: window), urls.indices.contains(tab - 1) else { return nil }
                return TabBefore(place: .tab(tab, window: window, urls: urls))
            default:
                // No window id: only the position is left to look at.
                let read = { try? await SafariBridge.getCurrentURL(target: target, firstMatch: firstMatch, warnWriter: nil, profile: profile) }
                guard let url = await read() else { return nil }
                return TabBefore(place: .positional(url: url, read: read))
            }
        }

        /// The address the tab went to, or nil when it did not navigate or that cannot be told.
        func navigatedTo() async -> String? {
            let before: String, after: String
            switch place {
            case .tab(let tab, let window, let urls):
                guard let now = try? await SafariBridge.tabURLs(windowID: window), now.count >= urls.count,
                      now[..<(tab - 1)] == urls[..<(tab - 1)] else { return nil }
                // Its own address once more on the right: a new tab pushed it aside. The next tab's address in its
                // place: it was closed.
                func onTheRight(_ all: [String]) -> Int { all[tab...].filter { $0 == urls[tab - 1] }.count }
                guard onTheRight(now) <= onTheRight(urls), urls.count == tab || now[tab - 1] != urls[tab] else { return nil }
                var right = now[tab...]
                for url in urls[tab...] {
                    guard let at = right.firstIndex(of: url) else { return nil }
                    right = right[(at + 1)...]
                }
                (before, after) = (urls[tab - 1], now[tab - 1])
            case .positional(let url, let read):
                guard let now = await read() else { return nil }
                (before, after) = (url, now)
            }
            func trimmed(_ url: String) -> String { url.trimmingCharacters(in: .whitespacesAndNewlines) }
            return trimmed(after) != trimmed(before) && !trimmed(after).isEmpty ? trimmed(after) : nil
        }
    }

    /// #82: read the target's URL **without** the #79 identity guard. Once the
    /// user's code navigates, the guard's matcher by definition no longer
    /// matches, so a guarded read fails with `targetTabChanged` — which is
    /// precisely the situation we are trying to describe. The window id and
    /// tab position still address the same physical tab, so drop only the
    /// matcher and keep the coordinates.
    ///
    /// Falls back to the guarded read for legacy positional targets, which
    /// carry no matcher to drop.
    static func currentURLIgnoringGuard(
        of target: SafariBridge.TargetDocument,
        firstMatch: Bool,
        profile: String?
    ) async -> String? {
        if case .resolvedTab(let windowID, let tabInWindow, _, let carried) = target {
            let unguarded = SafariBridge.TargetDocument.resolvedTab(
                windowID: windowID, tabInWindow: tabInWindow,
                rematch: nil, profile: carried ?? profile)
            return try? await SafariBridge.getCurrentURL(
                target: unguarded, firstMatch: false, warnWriter: nil, profile: carried ?? profile)
        }
        return try? await SafariBridge.getCurrentURL(
            target: target, firstMatch: firstMatch, warnWriter: nil, profile: profile)
    }

    /// #82: a mid-command `targetTabChanged` means the tab stopped matching —
    /// which is what a successful navigation looks like from the guard's point
    /// of view. Confirm against the URL before deciding: only report success if
    /// the tab genuinely moved somewhere new. If it did not (or the tab is gone
    /// entirely), the original error is the honest answer and is rethrown.
    static func settleNavigationOrRethrow(
        _ error: SafariBrowserError,
        preNavURL: String?,
        target: SafariBridge.TargetDocument,
        firstMatch: Bool,
        profile: String?
    ) async throws {
        switch error {
        case .targetTabChanged, .ambiguousWindowMatch: break   // left the pattern, whatever else matches by now
        default: throw error
        }
        guard let navURL = try await navigatedAwayURL(
            from: preNavURL, target: target, firstMatch: firstMatch, profile: profile)
        else { throw error }
        reportNavigation(to: navURL)
    }

    /// #82: navigation is a successful outcome, not a result — the globals the
    /// wrapper would have reported through are gone with the old document. Say
    /// so on stderr so stdout stays empty for scripts.
    static func reportNavigation(to url: String) {
        write(navigationNote(for: url))
    }

    /// Pure message builder so the wording is testable without capturing stderr.
    static func navigationNote(for url: String) -> String {
        "note: the code navigated the page (now at \(URLText.redactURL(url))); it ran successfully, but its value was not read — the tab is not at the address the code ran at any more.\n"
    }

    /// #76: `--large` / `--output` path without page-context eval().
    /// doJavaScriptLarge wraps its argument as `'' + (code)`, so the
    /// expression form is just newline-guarded parens. Whether the code ran is
    /// read from this call's slot (#190, #257 B2): it is preset, the wrapper marks it
    /// `started` before the code runs, and `ResultSlot.progressScript` says which of
    /// "unmarked", "marked" or "gone" the slot is in.
    ///
    /// INVARIANT (verify-round finding, #76): the progress read below requires that
    /// doJavaScriptLarge does NOT delete a slot it was GIVEN on its zero-length early
    /// return: the slot is what says the code ran, and a slot that is removed reads as
    /// `gone`, which is "the page was replaced" and an error. A slot is removed by its
    /// owner: here, by the caller of this method.
    /// Pinned by the `--large ""` cases in Tests/e2e-csp.sh and by
    /// `ResultSlotCommandTests.testLargeEmptyResultIsEmptyNotAnError`.
    private static func runLargePath(
        _ jsCode: String,
        target initialTarget: SafariBridge.TargetDocument,
        firstMatch: Bool,
        warnWriter: ((String) -> Void)?,
        profile: String?
    ) async throws -> String? {
        // #190: the result, the runtime error and the evidence that the code started all live in a slot of this
        // call's own, made here because the error and the progress are read by name before any result
        // exists. It is removed on every way out.
        let slot = ResultSlot.make()
        // #233: everything after this goes to the tab the slot was made in, the read of the URL included: a tab
        // that had left the pattern by now was looked up again, and its old URL is not the one to compare with.
        var target = initialTarget
        let slotTab: SafariBridge.TargetDocument
        do {
            // #321: this does not read the page yet; the call that runs the code asks for the visibility.
            _ = try await PageVisibilityWatch.$current.withValue(nil) {
                try await SafariBridge.doJavaScript(slot.presetScript, following: &target, firstMatch: firstMatch, warnWriter: warnWriter)
            }
            slotTab = target
        } catch {
            await SafariBridge.removeResultSlot(slot, target: target, firstMatch: firstMatch, after: error)
            throw error
        }
        // #82: the URL before the code ran, to tell a navigation (the slot went with the old document)
        // from a page that was replaced at the same address.
        let before = await TabBefore.read(target, firstMatch: firstMatch, profile: profile)
        // Where the code ran. Only what became of that tab says whether the code navigated: when it did, `target`
        // may be another tab that matches. `before` is of `slotTab`.
        var ranIn: SafariBridge.TargetDocument?
        // With two forms to try the code is not known to run (`runNonLargePath`), until the length of its result was read.
        var codeRuns = JSSyntaxHint.formsToTry(for: jsCode, shape: .large).count == 1
        do {
            let result = try await runLargePath(
                jsCode, slot: slot, before: before, following: &target, ranIn: &ranIn, firstMatch: firstMatch,
                warnWriter: warnWriter, profile: profile, codeRuns: &codeRuns)
            await SafariBridge.removeResultSlot(slot, target: target, firstMatch: firstMatch)
            return result
        } catch {
            await SafariBridge.removeResultSlot(slot, target: target, firstMatch: firstMatch, after: error)
            // The page was left between the store and a read: a navigation, not a damaged transfer or a lost tab.
            var changed = false
            switch error {
            case SafariBrowserError.targetTabChanged, SafariBrowserError.ambiguousWindowMatch: changed = true
            default: break
            }
            if codeRuns, ResultSlot.isIncompleteTransfer(error) || changed, let ranIn, ranIn == slotTab,
               let navURL = await before?.navigatedTo() {
                Self.reportNavigation(to: navURL)
                return nil
            }
            throw error
        }
    }

    private static func runLargePath(
        _ jsCode: String,
        slot: ResultSlot,
        before: TabBefore?,
        following target: inout SafariBridge.TargetDocument,
        ranIn: inout SafariBridge.TargetDocument?,
        firstMatch: Bool,
        warnWriter: ((String) -> Void)?,
        profile: String?,
        codeRuns: inout Bool
    ) async throws -> String? {
        let slotTab = target
        // #82 / #257 B2: whether the user's code ran is read from the slot, not inferred from there being no
        // result. The wrapper marks the slot before it evaluates the code, so a slot that is there and unmarked
        // means nothing ran and the other form may be tried; a slot that is gone means the page was replaced
        // (navigation, a reload of the same address) and the code may have run, so it is never run again.
        // Only the form that compiles here is sent when one does (`JSSyntaxHint`, as on the plain path): the form that
        // cannot parse is then never what meets a page that was replaced between two of the calls. When neither
        // compiles here, or the code is too long to check, both are tried, expression first; the slot's mark is what
        // stops the second from running when the first did.
        let forms = JSSyntaxHint.formsToTry(for: jsCode, shape: .large)
        let attempts = forms.map { form in
            form == .expression ? JSWrapper.largeExpression(jsCode, slot: slot) : JSWrapper.largeStatement(jsCode, slot: slot)
        }
        for wrapper in attempts {
            let result = try await SafariBridge.doJavaScriptLarge(
                wrapper, following: &target, ranIn: &ranIn, firstMatch: firstMatch, warnWriter: warnWriter, slot: slot,
                resultIsThere: { codeRuns = true })
            if !result.isEmpty { return result }
            // Empty: an error recorded in-band, a legitimately empty result, or a wrapper that never ran.
            // Read the error FIRST: a throw leaves the wrapper's `''` as the stored result, so the length is 0 and
            // progress alone cannot tell it from an empty result; only the recorded message (or the `threw` flag) can.
            try await throwLargeRuntimeErrorIfAny(slot: slot, following: &target, firstMatch: firstMatch)
            let progress = ResultSlot.parseProgress(try await SafariBridge.doJavaScript(
                slot.progressScript, following: &target, firstMatch: firstMatch))
            switch progress {
            case .threw:
                // The message read above found nothing to report, so it could not be read back; the flag says it threw.
                throw SafariBrowserError.appleScriptFailed(
                    "JavaScript error: the code threw, and what it threw could not be read back. It ran; it was not run again.")
            case .started(let length) where length == 0 || length == 1:
                // The code ran and its result is empty, or it is one newline, which the output has always lost.
                return ""
            case .started(let length?):
                // A result of two or more units is in the slot and nothing came back: the read was lost, and printing
                // nothing would pass a result that exists off as an empty one.
                throw SafariBrowserError.appleScriptFailed(
                    "\(ResultSlot.incompleteTransferPrefix): the slot holds a result of \(length) units that was not read back. The code ran; it was not run again.")
            case .started:
                throw SafariBrowserError.appleScriptFailed(
                    "JavaScript result: the code started but no result was recorded. It ran; it was not run again.")
            case .gone:
                guard codeRuns else {
                    throw SafariBrowserError.appleScriptFailed(
                        "JavaScript result: the page was replaced while the command ran (the result slot is gone). The code parses neither as an expression nor as a function body here, or is too long to be checked, so it cannot be known whether the code ran or replaced the page. It was not run again.")
                }
                if let ranIn, ranIn == slotTab, let navURL = await before?.navigatedTo() {
                    Self.reportNavigation(to: navURL)
                    return nil
                }
                throw SafariBrowserError.appleScriptFailed(
                    "JavaScript result: the page was replaced while the command ran (the result slot is gone, and it cannot be told that the tab navigated: its address did not change, or other tabs of the window changed as well, or it shows the address of the next tab), so it cannot be known whether the code ran to its end. It was not run again.")
            case .notStarted:
                ranIn = nil                                      // nothing ran for this form: try the next
                continue
            }
        }
        throw SafariBrowserError.appleScriptFailed(
            "JavaScript syntax error: the provided code parses neither as an expression nor as a function body. (Safari's `do JavaScript` swallows the SyntaxError detail; check the code with a linter.)"
        )
    }

    /// #76: `do JavaScript` swallows uncaught runtime throws as silently as
    /// SyntaxErrors, so the large-path wrappers record them in the call's
    /// slot in-band. Throws the normalized `JavaScript
    /// error:` form (matching the non-large path) with the CSP hint when
    /// the user code itself called eval()/new Function() on a strict-CSP
    /// page.
    private static func throwLargeRuntimeErrorIfAny(
        slot: ResultSlot,
        following target: inout SafariBridge.TargetDocument,
        firstMatch: Bool
    ) async throws {
        let raw = try await SafariBridge.doJavaScript(slot.errorScript, following: &target, firstMatch: firstMatch)
        guard let errMsg = ResultSlot.parseError(raw) else { return }
        throw SafariBrowserError.appleScriptFailed("JavaScript error: \(TerminalText.visible(errMsg))\(JSWrapper.cspEvalHint(for: errMsg) ?? "")")
    }
}
