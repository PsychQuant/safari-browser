import CoreGraphics
import Foundation

/// #30: payload for `elementAmbiguous` errors — one entry per match so
/// the error message can list rect + attrs + text snippet to help the
/// user pick the right disambiguation strategy (refine selector vs.
/// `--element-index N`).
struct ElementMatch: Equatable {
    /// Match's viewport-relative bounding rect in points (from
    /// `getBoundingClientRect`).
    let rect: CGRect
    /// Compact attribute description: `tag.class#id` form,
    /// constructed from the DOM element.
    let attributes: String
    /// First 60 characters of `textContent`, whitespace-trimmed.
    /// Nil when the element has no text content.
    let textSnippet: String?
}

/// Why a capture did not land on disk (#99). Two shapes worth distinguishing:
/// a path that was never created points at the directory, an empty file points
/// at the write itself.
enum CaptureWriteFailure: Sendable, Equatable {
    case noFile
    case emptyFile
}

enum SafariBrowserError: LocalizedError {
    case appleScriptFailed(String)
    /// What the command of a step of a script said of its own error (#244). It names the cause, so nothing is put in front.
    case stepCommandFailed(String)
    case subprocessFailed(executable: String, message: String)
    case fileNotFound(String)
    case invalidTabIndex(Int)
    /// Seconds, not necessarily whole: `wait --timeout` is given in milliseconds (#232).
    /// `pageHidden`: the page was hidden when it was last asked (#321).
    /// `conditionUnanswered`: no poll of `wait --js` got an answer, which a syntax error gives too (#481).
    case timeout(seconds: Double, pageHidden: Bool = false, conditionUnanswered: Bool = false)
    case processTimedOut(command: String, seconds: Int)
    case invalidTimeout(Double)
    case systemEventsNotResponding(underlying: String)
    case documentNotFound(pattern: String, availableDocuments: [String])
    /// `url` is already redacted by whoever builds the error (#227): the payload is what a daemon's
    /// log line prints, which does not go through `errorDescription`.
    /// #370: `windowIDs` is nil when the candidates were not narrowed by `--profile`. Under `--profile` it holds
    /// one element per match, in the order of `matches`: the id of that match's window, or nil for an enumeration
    /// record without one. `windowIndex` stays Safari's own number, which `--window N` does not take under
    /// `--profile`; the id is in the payload for the reason the redaction is.
    case ambiguousWindowMatch(pattern: String, matches: [(windowIndex: Int, tabIndex: Int, url: String)], windowIDs: [Int?]? = nil)
    case backgroundTabNotCapturable(windowIndex: Int, tabIndex: Int)
    case noSafariWindow
    /// #484: a command without a target, and no tab in front for it. `windowIsOpen`: the front window is there, without a tab.
    case noTabInFront(windowIsOpen: Bool)
    case guiSessionLocked
    case guiSessionUnavailable
    case elementNotFound(String)
    /// `find` looks for a text, a role, a label or a placeholder, not for a selector (#570).
    case foundNothing(String)
    case accessibilityNotGranted
    case accessibilityRequired(flag: String)
    /// #109: `~/Library/Safari/` is TCC-protected. Carries the binary's
    /// signing state because ad-hoc and Developer ID builds need different
    /// remediation — see `CodeSigningState.fullDiskAccessGuidance`.
    case fullDiskAccessRequired(path: String, signing: CodeSigningState)
    /// #109: a Safari data file that simply is not there — e.g. `CloudTabs.db`
    /// on a machine that never enabled iCloud tab syncing. Deliberately NOT a
    /// permission error: this is a normal configuration state and the caller
    /// exits 0 on it.
    case safariDataFileNotFound(path: String)
    /// #109: the file is present and readable but its contents did not
    /// parse. Names the file and the layer that failed, because these are
    /// Apple-internal formats with no cross-version stability guarantee —
    /// a future macOS reshaping them should be diagnosable in one read.
    case safariDataParseFailed(path: String, detail: String)
    case safariDataReadFailed(path: String, detail: String)
    /// #210: a `pdf-cache` command stopped. The cases live in `PDFCacheFailure`.
    case pdfCache(PDFCacheFailure)
    /// #338: `save-pdf` stopped. The cases live in `SavePDFFailure`.
    case savePDF(SavePDFFailure)
    case screenRecordingRequired(postPreflight: Bool, underlying: String?)
    case webAreaNotFound(reason: String)
    case imageCroppingFailed(reason: String)
    case elementAmbiguous(selector: String, matches: [ElementMatch])
    case elementIndexOutOfRange(selector: String, index: Int, matchCount: Int)
    case elementZeroSize(selector: String)
    case elementNotScrollable(selector: String)
    case captureNotWritten(path: String, reason: CaptureWriteFailure)
    case javaScriptDialogBlocking(message: String, buttons: [String])
    case elementOutsideViewport(selector: String, rect: CGRect, viewport: CGSize)
    case elementSelectorInvalid(selector: String, reason: String)
    case elementHasNoSrc(selector: String, tagName: String)
    case unsupportedElement(selector: String, tagName: String)

    // MARK: - Dialog (#103)

    /// No blocking dialog is present. The normal state, not a usage error —
    /// which is why it is here and not a `ValidationError`: those exit 64 and
    /// print a usage block, telling a script its arguments were wrong when the
    /// world simply had no dialog in it.
    case noBlockingDialog(scope: String? = nil)
    /// #387: `--window-id`, `--window` or `--profile` of `dialog` selects no window. It lists none: the ones that are open
    /// can be of another profile, and the hints of `documentNotFound` name options that `dialog` does not have.
    case dialogScopeNotFound(String)
    /// The windows of which something could not be read, as far as they are known (#386).
    case dialogInspectionIncomplete(unread: [Int] = [])
    /// #339: `--cancel`, and the dialog names no button that cancels it.
    case dialogCancelNotFound(available: [String], isEmptySheet: Bool)
    /// More than one window is showing a dialog. Fail-closed per the repo's
    /// multi-match rule: silently taking the first is the silent-wrong-target
    /// failure that rule exists to forbid, and here it would press a button on
    /// a dialog the user cannot see.
    case ambiguousBlockingDialog(messages: [String], scope: String? = nil)
    /// The named button is not on the dialog.
    case dialogButtonNotFound(titled: String, available: [String])
    /// Two or more buttons carry the named title.
    case dialogButtonAmbiguous(titled: String, count: Int)
    /// The dialog changed between being read and being pressed.
    case dialogChangedBeforePress(nowMessage: String, nowButtons: [String], inAnotherWindow: Bool = false)
    /// #547: the read just before the press found no dialog any more. `scope`: the windows that were looked at, when some were named.
    case dialogGoneBeforePress(scope: String?)
    /// `AXUIElementPerformAction` did not return success. `delivered` is
    /// deliberately three-valued: `kAXErrorCannotComplete` means messaging
    /// failed *or the application has not yet responded*, and a non-responding
    /// Safari is this command's whole premise — so it cannot be reported as a
    /// no-op.
    case dialogPressUnconfirmed(axError: Int32, certainlyNotDelivered: Bool)
    case downloadFailed(url: RedactedURL, statusCode: Int?, reason: String)
    case downloadSizeCapExceeded(url: RedactedURL, capBytes: Int, actualBytes: Int)
    case unsupportedURLScheme(url: RedactedURL, scheme: String)
    case axOperationFailed(String)
    case windowIdentityAmbiguous(reason: String)
    /// #391: Safari has the window, and Accessibility lists none with its id. No other window is taken in its place.
    case windowNotListedByAccessibility(windowID: Int)
    /// #227: `actualURL` is a `RedactedURL`, so the payload cannot hold a URL with its query.
    case targetTabChanged(expected: String, actualURL: RedactedURL?)
    /// #353: a window-level command (`close`, `pdf`, a native `upload`, `open` revealing a tab) checked its
    /// target in the script that was about to act on it, and the check failed: a tab found by its URL no
    /// longer passed the URL check, or (native `upload`) the tab was no longer its window's current tab. The
    /// target is not resolved again: these commands close a tab or send keystrokes, so a target that moved is
    /// a failure, not something to chase. `stage` is what the command had already done, which the message
    /// states instead of always claiming that nothing was done.
    case targetChangedBeforeActing(expected: String, stage: TargetChangeStage = .beforeAnyAction)
    /// #180: a positional target (`--window N --tab-in-window M`, `--window N`
    /// or the default) was anchored to a stable window id + tab at command
    /// start, and mid-command that tab closed, moved, or (for the default and
    /// `--window N`) stopped being its window's current tab. Deliberately not
    /// `documentNotFound`: that error lists every open tab of every profile,
    /// which the default target never did before it was anchored.
    case anchoredTargetChanged(target: String)
    /// #545: the tab that `click` marked was not found again, or shows another page. A click that closes its tab looks
    /// the same: Safari answers with "no such tab" then (#570).
    case markedTabGone(target: String)
    /// #480: Safari gives no id for the window of a target that `wait` has to know again in the next poll.
    case windowCannotBeFollowed(target: String)
    /// #355: Safari's window enumeration (`listAllWindowsScript`) came back in a shape the decoder
    /// rejects (`SafariBridge.decodeWindowEnumeration` lists the checks). The command stops instead
    /// of acting on a list it cannot trust. `reason` names positions, counts and kinds of value only,
    /// never a title, window name or URL (page-controlled text, #227). `kind` picks the advice.
    case windowEnumerationCorrupt(reason: String, kind: WindowEnumerationProblem = .shape)

    private static let hiddenPageNote = "The page was hidden when it was last read, so it may not have been drawn: its tab is not the current one, its window is covered completely, or the display sleeps."

    var errorDescription: String? {
        switch self {
        case .appleScriptFailed(let message):
            return "AppleScript error: \(message)"
        case .stepCommandFailed(let message):
            return message
        case .subprocessFailed(let executable, let message):
            // #73: the executable is named because the category used to be a
            // lie — a screencapture failure reading "AppleScript error" points
            // at the one subsystem that cannot be at fault.
            return "\((executable as NSString).lastPathComponent) failed (\(executable)): \(message)"
        case .targetTabChanged(let expected, let actualURL):
            // #79: the identity-anchored target stopped matching mid-command
            // (window closed, or the tab moved/navigated within its window)
            // and one automatic re-resolve did not find it again.
            // #227: another tab's URL, shown without its query.
            let actualLine = actualURL.map { "Target position now shows: \($0.text)\n" } ?? ""
            return """
                Target tab changed mid-command: expected \(expected), but the tab no longer matches after one automatic re-resolve.
                \(actualLine)The window may have closed, or the tab moved/navigated during execution.
                Run `safari-browser documents` to re-discover targets, then retry.
                """
        case .targetChangedBeforeActing(let expected, let stage):
            let tail = """
                A tab may have closed, moved, navigated or stopped being current since the target was resolved.
                Run `safari-browser documents` to re-discover targets, then retry.
                """
            switch stage {
            case .beforeAnyAction:
                return """
                    Target tab changed before the command acted: expected \(expected), but the tab in that position no longer passes the URL check.
                    Nothing was done to it: no tab was closed or switched, no window was raised and no keystroke was sent.
                    \(tail)
                    """
            case .afterTabSwitch:
                return """
                    Target tab changed before the upload opened its file dialog: expected \(expected), but that tab is no longer its window's current tab, or no longer passes the URL check.
                    The command's tab script had already run, so that tab was made current if it was not. The file input was not clicked and no window was raised.
                    \(tail)
                    """
            }
        case .windowEnumerationCorrupt(let reason, let kind):
            switch kind {
            case .windowsChanged:
                return """
                    Safari's windows changed while they were being read: \(reason).
                    A window opened or was raised during the read, so one window was read twice. The command stopped \
                    before acting on the list; run the command again.
                    """
            case .windowIDNotInteger:
                return """
                    Could not use Safari's list of windows and tabs: \(reason).
                    AppleScript integers stop at 536,870,911, so a window id of 536,870,912 or more arrives as a real \
                    number, which is the likely cause; a real cannot identify the window. The command stopped before \
                    acting on the list; running it again does not help while that window is open. Report it at \
                    https://github.com/PsychQuant/safari-browser/issues.
                    """
            case .shape:
                return """
                    Could not read Safari's list of windows and tabs: \(reason).
                    The command stopped before acting on the list; run the command again, and if it keeps failing, \
                    report it at https://github.com/PsychQuant/safari-browser/issues.
                    """
            }
        case .anchoredTargetChanged(let target):
            // #180: the command's JavaScript is not re-dispatched elsewhere — a
            // positional target carries no URL to find the tab again by, and
            // following the position would run the rest of the protocol in
            // whatever tab slid into it. Steps already sent may have run.
            return """
                The target tab changed mid-command: \(target). It closed, moved, stopped being its window's current tab, or, when a URL pattern named it, went to a URL outside the pattern, while the command ran.
                The command was not re-run in another tab; steps sent before the change may already have run in the original tab. Run `safari-browser documents` to re-discover targets, then retry.
                """
        case .markedTabGone(let target):
            return """
                The marked tab was not found again: \(target). It closed, moved to another window, loaded a page anew, or went to an address that the command does not take.
                No other tab was clicked. It can have been clicked itself, when the click closed it or took it away. Look at the page before you run the command again.
                """
        case .windowCannotBeFollowed(let target):
            return """
                Cannot wait on \(target): Safari gave no id for its window, so the wait could not tell it from another window later. It did not start.
                Run the wait again, or wait on the current tab of a window with --window N alone. N counts all windows of Safari then, afresh at each poll: when their order changes, another window is read.
                """
        case .fileNotFound(let path):
            return "File not found: \(path)"
        case .invalidTabIndex(let index):
            return "Invalid tab index: \(index)"
        case .timeout(let seconds, let pageHidden, let conditionUnanswered):
            if conditionUnanswered {
                return (Self.timeout(seconds: seconds).errorDescription ?? "")
                    + "\nThe condition was never answered, so it may not have run: it has to be one expression, so a `;` at its end or a `var` does not parse, and Safari does not say so."
                    + (pageHidden ? "\n" + Self.hiddenPageNote : "")
            }
            if pageHidden {
                return (Self.timeout(seconds: seconds).errorDescription ?? "") + "\n" + Self.hiddenPageNote
            }
            // #232: a whole number of seconds reads as it always did. Anything else is shown in
            // milliseconds, the unit `wait --timeout` takes, so that 200 ms is not "0 seconds".
            let milliseconds = (seconds * 1000).rounded()
            if milliseconds.truncatingRemainder(dividingBy: 1000) == 0 {
                return String(format: "Timeout after %.0f seconds", milliseconds / 1000)
            }
            return String(format: "Timeout after %.0f ms", milliseconds)
        case .processTimedOut(let command, let seconds):
            return """
                Process timed out after \(seconds) seconds: \(command)
                Hint: if this recurs, check Console.app for System Events or Apple Event dispatcher issues.
                """
        case .invalidTimeout(let value):
            return "Invalid timeout value: \(value) (must be a finite number between 0.001 and 86400 seconds)"
        case .systemEventsNotResponding(let underlying):
            return """
                System Events is not responding. Commands that use a dialog of Safari (`upload --native`, `pdf`) cannot proceed.
                Try restarting it manually: killall "System Events" (launchd will relaunch it on the next Apple Event)
                Note: this will interrupt other active System Events automation (Keyboard Maestro, Alfred, Shortcuts, etc.).
                Underlying: \(underlying)
                """
        case .documentNotFound(let pattern, let availableDocuments):
            let listing: String
            if availableDocuments.isEmpty {
                listing = "  (no Safari documents are currently open)"
            } else {
                // #227: the URLs in these strings were redacted where the strings were built.
                listing = availableDocuments.enumerated()
                    .map { "  [\($0.offset + 1)] \($0.element)" }
                    .joined(separator: "\n")
            }
            return """
                No Safari document matches "\(pattern)".
                (The flag is supported and did run — this is a targeting miss, not an unknown option.)
                Available documents:
                \(listing)
                \(availableDocuments.allSatisfy { $0.hasPrefix("(") } ? "" : "(\(URLText.shortenedNote))\n")\(SafariBrowserError.targetingHint(for: pattern, listing: availableDocuments))
                """
        case .elementNotScrollable(let selector):
            // #77: the element matched but carries no overflow, so scrollBy
            // did nothing. Reported rather than silently succeeding, because
            // the usual cause is a selector that matched a wrapper instead of
            // the child that actually scrolls — and a silent no-op sends the
            // caller looking anywhere but at the selector.
            return """
                Element matches but is not scrollable: \(selector)
                Its scrollHeight/scrollWidth do not exceed its client size, so there is
                nothing to scroll. Usually the selector matched an outer wrapper rather
                than the element carrying the overflow. To find the real one:
                  safari-browser js "Array.from(document.querySelectorAll('*')).filter(function(e){return e.scrollHeight>e.clientHeight}).slice(0,10).map(function(e){return e.tagName+'.'+e.className}).join('\\n')"
                Omit --selector to scroll the page itself.
                """

        case .javaScriptDialogBlocking(let message, let buttons):
            // #89: the actual cause behind three symptoms that contradict each
            // other — js times out, get text returns empty and exits 0, click
            // blames System Events. None of them mention a dialog, and the
            // window holding it is often on another Space where it cannot be
            // seen at all.
            let quoted = BlockingDialogWarning.messageText(message)
            let buttonLine = buttons.isEmpty
                ? "Its buttons could not be read."
                : "Its buttons: \(BlockingDialogWarning.buttonsText(buttons))"
            return """
                A dialog is open and blocking this tab: \(quoted)
                \(buttonLine)
                It can be a JavaScript dialog of the page, a question of Safari itself, such as whether the site may download,
                or a panel that prints, saves or chooses a file, such as one that an `upload --native` left open when it ran out of time.
                - A dialog of the page: its JavaScript does not run until someone dismisses it, which is why
                  the failure looked like a timeout, an empty page, or a System Events fault.
                - A question of Safari: what you asked for waits for the answer, so do not repeat what you did on the page.
                  To allow a download changes a setting of Safari for the site, so that is for the person to decide.
                - A panel: cancel it, with Esc or with `safari-browser dialog dismiss --cancel`:
                  which file is selected in it was not checked. `dialog list` says more about it.
                The dialog may be on a Safari window in another Space — check every Space,
                or `safari-browser documents` to see which windows exist.
                safari-browser will not dismiss it for you: clicking an unread dialog can
                confirm an action you never saw.
                """

        case .captureNotWritten(let path, let reason):
            // #99: screencapture reports success (exit 0, no stderr) even when
            // it cannot write the file, so the absence of the file is the only
            // signal there is. Reported rather than passed on, because the next
            // step in a caller's pipeline would otherwise open a path that was
            // never created.
            let cause = reason == .noFile ? "no file was created" : "the file is empty"
            return """
                Screenshot was not written: \(path)
                screencapture reported success but \(cause). It exits 0 even when the output
                path cannot be written, so this is detected by checking for the file itself.
                Check that the directory exists and is writable (a read-only volume, a missing
                parent directory, a full disk, or a sandbox restriction all land here).
                """

        case .backgroundTabNotCapturable(let windowIndex, let tabIndex):
            return """
                Screenshot target resolves to a background tab (window \(windowIndex), tab \(tabIndex))
                but screenshot captures window-level visible pixels — it cannot render a tab that
                isn't currently visible in its window. Use a command that reads the page itself
                instead of visible pixels:
                  `safari-browser snapshot --url <pattern>` / `get source --url <pattern>`
                Or show the tab in its window (`safari-browser tab \(tabIndex) --window \(windowIndex)`) and run the
                screenshot again. That changes what someone who is looking at that window sees: an
                agent should ask the person first.
                """
        case .ambiguousWindowMatch(let pattern, let matches, let windowIDs):
            let listing: String
            if matches.isEmpty {
                listing = "  (internal error: empty matches array)"
            } else {
                // #370: under --profile each candidate also names its window's id, as the listings of
                // `documentNotFound` do (#362); without it the label is what it was.
                listing = matches.enumerated()
                    .map { offset, match -> String in
                        let label = SafariBridge.entryLabel(
                            window: match.windowIndex, tab: match.tabIndex,
                            windowID: windowIDs.flatMap { $0.indices.contains(offset) ? $0[offset] : nil },
                            scoped: windowIDs != nil)
                        return "  [\(label)] \(URLText.redactURL(match.url))"
                    }
                    .joined(separator: "\n")
            }
            return """
                Multiple Safari windows match "\(pattern)":
                \(listing)
                (\(URLText.shortenedNote))
                Disambiguate by:
                  1. Use a more specific --url substring (e.g., "plaud.ai/file/abc" instead of "plaud"); the part that differs may be in the query or the fragment, which `safari-browser documents` shows.
                  2. \(SafariBrowserError.ambiguousTabAdvice(candidates: matches.count, windowIDs: windowIDs))
                  3. Pass --first-match to accept the first match (with a stderr warning listing all candidates).
                """
        case .guiSessionLocked:
            return "The macOS GUI session is locked. Unlock the screen and retry; Safari windows and dialogs cannot be inspected while locked."
        case .guiSessionUnavailable:
            return "The macOS GUI session is unavailable. Run this command from an active, logged-in desktop session; Safari windows and dialogs cannot be inspected here."
        case .noSafariWindow:
            return "No Safari window found"
        case .noTabInFront(windowIsOpen: true):
            return "Safari's front window has no tab, and this command names none. "
                + "Open a page with `safari-browser open <url>`, or name a tab: `safari-browser documents --json` lists them, and --url, or --window-id with --tab-in-window, takes one."
        case .noTabInFront(windowIsOpen: false):
            return "Safari has no window, so there is no page for this command. Open one with `safari-browser open <url>`."

        // MARK: Dialog (#103)

        case .dialogInspectionIncomplete(let unread):
            return "Dialog inspection could not inspect its scope completely or establish a unique stable window identity within its budget. "
                + (unread.isEmpty ? "" : "Not read whole: Safari window id " + unread.prefix(8).map(String.init).joined(separator: ", ")
                    + (unread.count > 8 ? " and \(unread.count - 8) more" : "") + ". ")
                + AccessibilityTrust.unreadPanelNote()
                + "No button was authorized by this inspection. When all windows or those of a profile were looked at, use `safari-browser dialog list --window-id <stable-id>` "
                + "with the intended blocking_dialog.window_id from `safari-browser documents --json` (not a window index; null is not a usable ID), and with the same `--profile` in both commands if one was given. "
                + "A window in a Space that is not shown now, as one in full screen can be, cannot be read until that Space is shown. "
                + "If targeted inspection also fails, stop retrying and inspect Safari manually. "
                + "Safari does not expose every dialog that is visible to other programs. "
                + "Do not repeat the page action or guess a button."
        case .dialogScopeNotFound(let scope):
            return "No open Safari window is \(scope), so nothing was looked at for a dialog. "
                + "`safari-browser documents` lists the open windows and the profile of each, with `--profile` only those of that profile, and with `--json` the `window_id` that `--window-id` takes. "
                + "With `--profile`, `--window N` counts only the windows of that profile."
        case .noBlockingDialog(let scope):
            return DialogListCommand.noDialogMessage + (scope.map { " in \($0)" } ?? "") + ". " + DialogListCommand.undetectedDialogGuidance

        case .ambiguousBlockingDialog(let messages, let scope):
            return """
                \(messages.count) native dialog candidates were found\(scope.map { " in \($0)" } ?? ""); refusing to guess which one you meant.
                \(scope == nil
                    ? "Their text is not shown: without a scope they can belong to windows of any profile. Look at some windows only with `--window-id`, `--window` or `--profile`."
                    : messages.enumerated().map { "  [\($0.offset + 1)] \(BlockingDialogWarning.messageText($0.element))" }.joined(separator: "\n"))
                Pressing a button on a dialog you are not looking at is the hazard this command
                exists to avoid. Dismiss them from Safari\(scope == nil ? ", or close the extra window first" : "").
                """

        case .dialogButtonNotFound(let titled, let available):
            return """
                no button titled \(TerminalText.quotedDialogField(titled)) on this dialog.
                Present: \(BlockingDialogWarning.buttonsText(available))
                Titles are localized — copy one from `safari-browser dialog list`, with the same `--window-id`, `--window` or `--profile` if one was given.
                """

        case .dialogCancelNotFound(let available, let isEmptySheet):
            return "no button that cancels this dialog could be read, so nothing was pressed. "
                + (isEmptySheet ? DialogListCommand.emptySheetNote
                    : "Its buttons: \(BlockingDialogWarning.buttonsText(available)). Name one with `--button`, or answer the dialog in Safari.")

        case .dialogButtonAmbiguous(let titled, let count):
            return """
                this dialog has \(count) buttons titled \(TerminalText.quotedDialogField(titled)); refusing to guess which one you meant.
                Pressing an arbitrary one is the un-asked-for action this command exists to avoid.
                """

        case .dialogChangedBeforePress(let nowMessage, let nowButtons, let inAnotherWindow):
            return """
                \(inAnotherWindow ? "the dialog that is open now is in another Safari window than the one that was read"
                                  : "the dialog changed between reading it and pressing") — nothing was clicked.
                It now reads: \(BlockingDialogWarning.messageText(nowMessage))
                Buttons: \(BlockingDialogWarning.buttonsText(nowButtons))
                Re-run `dialog list`, with the same `--window-id`, `--window` or `--profile` if one was given, and decide again — pressing a button on a dialog you have
                not read is the thing this command exists to avoid.
                """

        case .dialogGoneBeforePress(let scope):
            return """
                just before the press no blocking dialog was found any more\(scope.map { " in \($0)" } ?? "") — nothing was clicked.
                \(DialogListCommand.undetectedDialogGuidance)
                """

        case .dialogPressUnconfirmed(let axError, let certainlyNotDelivered):
            if certainlyNotDelivered {
                return """
                    Accessibility rejected the press (AXError \(axError)) — nothing was clicked
                    and the dialog is unchanged.
                    """
            }
            return """
                the press was not confirmed (AXError \(axError)). It may or may not have been
                delivered: this error also means "Safari has not answered yet", and a
                non-responding Safari is exactly what a blocking dialog produces.
                Run `safari-browser dialog list`, with the same `--window-id`, `--window` or `--profile` if one was given, to see whether the dialog is still there
                before deciding to try again — a second press could land on a different dialog.
                """
        case .elementNotFound(let selector):
            // #30 enriched: this case is shared by many commands
            // (click, fill, screenshot, etc.); the richer message helps
            // every caller, not just --element. Keeps command-agnostic
            // recovery hints — no mention of `--element` specifically.
            return """
                No element matches selector: \(selector)
                `document.querySelectorAll("\(selector)")` returned zero
                elements. Common causes:
                  - Page not fully loaded — try
                    `safari-browser wait --js "document.querySelector('...') !== null"`
                    before the command
                  - Selector targets Shadow DOM content (not reachable from
                    the top document's querySelectorAll)
                  - Element is inside an iframe — switch target to the
                    iframe's document first
                  - Selector typo (case-sensitivity, missing dot/hash, etc.)
                """
        case .foundNothing(let message):
            return message
        case .axOperationFailed(let message):
            return """
                Accessibility operation failed: \(message)
                This can happen when the target Safari window is in a state that
                rejects AX mutations (fullscreen, minimized, split-view, or in
                the middle of a Space transition). Workarounds:
                  - Exit fullscreen and unminimize the target window
                  - Use `safari-browser screenshot --window N` (without --full)
                    which does not require AX bounds mutation
                """
        case .windowNotListedByAccessibility(let id):
            return """
                Safari has the window with id \(id), and macOS Accessibility does not list it, so it cannot be captured. No other window was captured in its place.
                Bring that window to the desktop you are looking at, and try again. `snapshot` and `get text` read its page without a picture.
                """
        case .windowIdentityAmbiguous(let reason):
            return """
                Could not uniquely identify the target Safari window: \(reason)
                This happens when multiple Safari windows cannot be distinguished
                by bounds (e.g., several maximized windows on the same display)
                and no unique frontmost candidate exists. The CLI fails loudly
                rather than silently guessing which window to act on.
                Workarounds:
                  - Resize one of the collision windows so bounds differ
                  - Unminimize or bring forward one of the candidates
                  - Use document-scoped commands instead: `snapshot --url`,
                    `get text --url`, `get source --url` — these bypass the
                    CG window-ID boundary entirely
                """
        case .accessibilityRequired(let flag):
            // #30: alternative guidance varies by flag because the
            // fallback path differs. --content-only can fall back by
            // dropping the flag (still useful output). --element
            // cannot — without AX there's no way to know the web
            // area origin, so we steer users to a different
            // command shape (capture whole window + external crop).
            let alternative: String
            switch flag {
            case "--element":
                alternative = """
                    Alternative (no permission needed):
                      Without a flag that names a window or a tab, the front
                      window is captured; bring the one you want to the front.
                      Re-run without `--element` as well to capture the whole
                      window, then crop externally to
                      the element's bounding box using ImageMagick's
                      `convert ... -crop` or `sips --cropOffset` + sizing.
                      You can read the element's bounds via
                      `safari-browser js "document.querySelector('...').getBoundingClientRect()"`
                      to find the crop coordinates.
                    """
            case "--content-only":
                alternative = """
                    Alternative (no permission needed):
                      Without a flag that names a window or a tab, the front
                      window is captured; bring the one you want to the front.
                      Re-run without `--content-only` to receive a
                      chrome-included screenshot that you can crop with an
                      external tool.
                    """
            default:
                alternative = """
                    Alternative (no permission needed):
                      Without a flag that names a window or a tab, the front
                      window is captured; bring the one you want to the front.
                      Re-run without `\(flag)` — the resulting screenshot
                      will skip the \(flag)-specific processing but the
                      capture itself still works.
                    """
            }
            return """
                Accessibility permission required for `screenshot \(flag)`.
                The CLI reads the Safari web content area geometry via the
                Accessibility API (kAXWebAreaRole + kAXPositionAttribute +
                kAXSizeAttribute) to compute an exact crop rectangle. A
                JavaScript-based viewport measurement fallback was rejected
                during design because it silently errs on Reader Mode,
                sidebar, and zoom states — the `\(flag)` flag is precision-
                sensitive and only supports the AX path.

                Grant permission:
                  System Settings → Privacy & Security → Accessibility → add the app that
                  starts your runs, or safari-browser itself. `safari-browser setup`, run by
                  a person in a terminal, names the steps; `setup --check` shows who has it.

                \(alternative)
                """
        case .fullDiskAccessRequired(let path, let signing):
            return """
                Full Disk Access required to read \(path)

                \(signing.fullDiskAccessGuidance)
                """

        case .safariDataFileNotFound(let path):
            return "Safari data file not found: \(TerminalText.escaped(path))"

        case .safariDataReadFailed(let path, let detail):
            return "Could not read Safari data file '\(TerminalText.escaped(path))': \(TerminalText.escaped(detail))"
        case .safariDataParseFailed(let path, let detail):
            return "Could not parse Safari data file \(TerminalText.escaped(path)): \(TerminalText.escaped(detail))"
        case .pdfCache(let failure):
            return failure.message
        case .savePDF(let failure):
            return failure.message

        case .elementAmbiguous(let selector, let matches):
            let lines = matches.enumerated().map { (i, m) -> String in
                let text = m.textSnippet.map { "    text=\"\(TerminalText.visible($0))\"" } ?? ""
                return "  [\(i + 1)] rect={x:\(Int(m.rect.origin.x)), y:\(Int(m.rect.origin.y)), w:\(Int(m.rect.size.width)), h:\(Int(m.rect.size.height))}    \(TerminalText.visible(m.attributes))\(text)"
            }.joined(separator: "\n")
            return """
                Multiple elements match "\(selector)":
                \(lines)
                Disambiguate by either:
                  1. Refine selector: add a class/id (e.g. ".card.featured")
                     or structural pseudo-class (":nth-of-type(2)")
                  2. Add `--element-index N` to pick the Nth match above
                     (1-indexed, document order)
                """
        case .elementIndexOutOfRange(let selector, let index, let matchCount):
            return """
                --element-index \(index) is out of range for selector "\(selector)"
                (matches: \(matchCount)).
                Valid range is 1 to \(matchCount). Re-run without
                `--element-index` to see the rich ambiguous error listing
                all matches, or adjust the index to a valid value.
                """
        case .elementZeroSize(let selector):
            return """
                Element "\(selector)" has zero size (width or height is 0).
                Likely causes:
                  - The element has `display: none` or `visibility: hidden`
                  - Parent container has zero dimensions (collapsed flex
                    item, un-rendered tab panel, etc.)
                  - The element hasn't been inserted in the render tree yet

                A zero-size crop produces an empty PNG, so the command
                fails closed rather than silently emitting broken output.
                Verify the element is visible. Add the flags that named the
                tab; the command looks at the first match:
                  \(Self.jsCommand("getComputedStyle(\(selector.resolveRefJS)).display"))
                """
        case .elementOutsideViewport(let selector, let rect, let viewport):
            return """
                Element "\(selector)" is outside the current viewport.
                Element rect: {x:\(Int(rect.origin.x)), y:\(Int(rect.origin.y)), w:\(Int(rect.size.width)), h:\(Int(rect.size.height))}
                Viewport:     {w:\(Int(viewport.width)), h:\(Int(viewport.height))}

                `--element` captures pixels from the window's visible
                region; an off-screen element cannot be rendered into
                the captured PNG. Options:
                  - Scroll the element into view first, then re-run. Add the
                    flags that named the tab; this scrolls to the first match:
                    \(Self.jsCommand("\(selector.resolveRefJS).scrollIntoView()"))
                  - Use `--full` to resize the window to the scrollable
                    page dimensions — if the element fits inside the
                    post-resize viewport it can be cropped in one shot
                  - Automatic scroll-into-view is out of scope for this
                    release; see the follow-up issue for `--scroll-into-view`
                """
        case .elementHasNoSrc(let selector, let tagName):
            return """
                Element "\(selector)" (<\(TerminalText.visible(tagName))>) has no resource URL.
                For `<img>` / `<source>` / `<picture>` the command reads
                `element.currentSrc || element.src`; for `<video>` /
                `<audio>` it reads `element.currentSrc` (or
                `element.poster` with `--track poster`). The chosen
                attribute returned an empty string.
                Common causes:
                  - The element's src attribute is empty (placeholder slot)
                  - Media hasn't started loading yet (video currentSrc
                    populates only after the resource is requested)
                  - A `<source>` element has `srcset` only (no `src`);
                    consider selecting the parent `<picture>` or `<img>`
                """
        case .unsupportedElement(let selector, let tagName):
            return """
                Element "\(selector)" has tagName "<\(TerminalText.visible(tagName))>" which is
                not supported by `save-image`.
                Supported tags:
                  - `<img>` / `<source>` / `<picture>` — reads currentSrc or src
                  - `<video>` / `<audio>` — reads currentSrc or poster (with --track)
                  - `<svg>` — serializes outerHTML as UTF-8 text

                For `<canvas>` use `screenshot --element` instead (canvas
                pixels aren't a resource URL). For `<iframe>` / `<object>`
                / `<embed>` the embedded resource is not directly
                reachable from the top document; consider navigating to
                the embedded URL and re-running save-image against its
                element.
                """
        case .downloadFailed(let url, let statusCode, let reason):
            // Without a status the reason is all that is known: the connection failed, or Safari did not answer.
            guard let statusCode else { return "Download failed for \(url)\nReason: \(reason)\(url.shownInFullBy)" }
            return """
                Download failed for \(url): HTTP \(statusCode)
                Reason: \(reason)\(url.shownInFullBy)
                Common fixes:
                  - If HTTP 403 / 401, the server may gate on authentication
                    — retry with `--with-cookies` to inherit Safari's
                    session and cookies for the page
                  - If HTTP 404, the element's currentSrc may be stale;
                    reload the page and retry
                """
        case .downloadSizeCapExceeded(let url, let capBytes, let actualBytes):
            let capMB = Double(capBytes) / 1_048_576.0
            let actualMB = Double(actualBytes) / 1_048_576.0
            return """
                Download size \(String(format: "%.2f", actualMB)) MB exceeds \
                the \(String(format: "%.0f", capMB)) MB hard cap for \
                `--with-cookies` on \(url).\(url.shownInFullBy)
                The `--with-cookies` path transfers bytes as base64 through
                Safari's JS bridge; the cap prevents V8 memory pressure
                (see `upload --js` safety history).
                Alternatives:
                  - If the resource does not require authentication, drop
                    `--with-cookies` to use the default URLSession path
                    which has no size cap
                  - For auth-gated large media, download via a separate
                    tool that supports cookie injection (curl --cookie,
                    wget --load-cookies, etc.)
                """
        case .unsupportedURLScheme(let url, let raw):
            let scheme = TerminalText.visible(raw) // the page writes its address (#581)
            guard !scheme.isEmpty else {
                return "The address has no scheme, so nothing was downloaded: \(url)\(url.shownInFullBy)"
            }
            return """
                URL scheme "\(scheme):" is not supported: \(url)\(url.shownInFullBy)
                `save-image` supports:
                  - `https://` / `http://` — downloaded via URLSession
                    (http:// emits a stderr warning about cleartext)
                  - `data:` — decoded via Foundation, no network request

                The scheme "\(scheme):" is rejected fail-closed rather
                than attempted:
                  - `blob:` URLs are JS-internal references that cannot
                    be fetched from outside the browser
                  - `ftp:`, `file:` are out of scope for a web-resource
                    download command
                  - Unknown schemes may reveal intent mismatches (e.g.
                    `javascript:` in an element src usually signals a
                    tracker; refusing to fetch is safer)
                """
        case .elementSelectorInvalid(let selector, let reason):
            return """
                Invalid CSS selector "\(selector)": \(TerminalText.visible(reason))
                `querySelectorAll` rejected the selector with a SyntaxError.
                Common causes:
                  - Unescaped special characters (use backslash or CSS.escape)
                  - Unclosed attribute brackets or quotes
                  - CSS4-only syntax not yet supported by WebKit (e.g. `:is()`
                    nesting beyond one level, `:has()` in older Safari)
                """
        case .imageCroppingFailed(let reason):
            return """
                Image cropping failed: \(reason)
                The capture's cropping step could not complete; the partial
                file is removed on failure, so there is NO file at the path to
                check — no un-cropped fallback is left behind (#44).
                Crop flags (--content-only / --element) measure the FRONT
                document's Accessibility frame, so the target must be the front
                tab of the front window. With explicit --window /
                --tab-in-window / --url targeting, bring the target to front
                first (e.g. `safari-browser tab <N> --window <M>`) or drop the
                crop flag. That changes what someone who is looking at that window
                sees: an agent should ask the person first.
                """
        case .webAreaNotFound(let reason):
            return """
                Could not locate the Safari web content area: \(reason)
                This happens when the AXWebArea element is unreachable within
                the first 3 levels of the window's AX tree — possible causes:
                  - Private window with restricted AX tree
                  - PDF preview, Reader Mode in an unusual state, or a page
                    that hasn't finished loading
                  - Extension toolbars or developer tools altering the tree

                Workaround: re-run `safari-browser screenshot` without
                `--content-only`. The capture will include Safari chrome but
                will succeed; crop externally if needed.
                """
        case .accessibilityNotGranted:
            return """
                Accessibility permission required for `screenshot` with a target
                (`--window`, `--window-id`, `--url` and the other URL flags, `--tab`,
                `--document`, `--profile`).
                The CLI uses the AXUIElement private SPI (_AXUIElementGetWindow) to
                map AppleScript window indices to Core Graphics window IDs without
                raising the window — this avoids the silent wrong-window failure
                modes that bedevil bounds- and title-based matching (#23 verify R1-R5).

                Grant permission:
                  System Settings → Privacy & Security → Accessibility → add the app that
                  starts your runs, or safari-browser itself. `safari-browser setup`, run by
                  a person in a terminal, names the steps; `setup --check` shows who has it.

                Without permission, a `screenshot` that has none of these flags, and
                neither `--element` nor `--content-only`, still works
                — it captures the current front Safari window via the legacy CG
                name match path.
                """
        case .screenRecordingRequired(let postPreflight, let underlying):
            // Two structurally distinct messages (verify #70 rounds 1+2):
            //
            // postPreflight == false — the preflight itself failed: a plain
            // permission-missing situation. Permission-required headline +
            // grant instructions (incl. the manual '+' path: the fail-closed
            // preflight prevents the failed attempt that would normally
            // register the app in the Screen Recording list).
            //
            // postPreflight == true — the preflight PASSED yet screencapture
            // still emitted the denial signature. NOT necessarily a
            // permission problem: the same stderr fires for vanished/invalid
            // window IDs in a fully-granted environment (round 1, empirically
            // confirmed), so this variant headlines the actual failure,
            // presents BOTH hypotheses (cheap check first), carries the
            // original stderr flush-left (round 2: no source-indentation
            // leak into the interpolation), and deliberately omits the
            // fresh-denial registration paragraph (round 2 DA: "fails closed
            // before any capture attempt" inside a message premised on a
            // capture attempt is a self-contradiction).
            if postPreflight {
                let underlyingLine = underlying.map { "\n(underlying error: \($0))" } ?? ""
                return """
                    Screenshot capture failed after the Screen Recording preflight passed.\(underlyingLine)

                    Two possible causes:
                      1. The target window vanished or became uncapturable between
                         window resolution and capture (this exact error also fires
                         for invalid window IDs). Re-run `safari-browser documents`
                         to confirm the window still exists, then retry.
                      2. The Screen Recording grant is stale — the controlling app
                         changed since it was granted (e.g. an app update), or the
                         grant was revoked. Quit and reopen the controlling app; if
                         that does not help, remove and re-add it in
                         System Settings → Privacy & Security → Screen Recording.
                    """
            }
            return """
                Screen Recording permission required for `screenshot`.
                Window pixel capture (/usr/sbin/screencapture) needs macOS
                Screen Recording permission, and the grant attaches to the
                controlling app that launched safari-browser (Terminal, iTerm,
                your IDE, or the automation host) — not to the safari-browser
                binary itself.

                Grant permission:
                  System Settings → Privacy & Security → Screen Recording →
                  enable your terminal app, then quit and reopen that app
                  (macOS applies the grant only after the app restarts).
                  If the app is not yet listed, click '+' and add it manually —
                  the preflight fails closed before any capture attempt, so the
                  failed attempt that would normally register the app in the
                  list never happens.

                Alternatives that read page CONTENT without capturing pixels
                (no Screen Recording needed): `snapshot --url <substring>`,
                `get source --url <substring>`, `get text <selector>`.
                """
        }
    }
}

extension SafariBrowserError {
    /// A command that someone copies out of a message; without the code when that has what a line cannot show (#552).
    private static func jsCommand(_ code: String) -> String {
        "safari-browser js \(code.copiedIntoAShell ?? "CODE")"
    }

    /// #362: how every `documentNotFound` note about a failed enumeration begins.
    static let enumerationFailurePrefix = "(the open tabs could not be listed"

    /// #362 verify F2: the pattern of the miss `SafariBridge.pickNativeTarget` throws when no window of the
    /// profile given is open, `(profile: "X")`. No other producer builds a pattern that begins this way, but a
    /// URL miss repeats the text the person typed, so `--url '(profile: "x'` begins the same way and gets this
    /// miss's hint (verify r2, finding 7). The `window ` and `document ` prefixes that pick the positional hints
    /// have the same limitation (`--url 'window 3'`).
    static let profileMissPrefix = "(profile: \""

    /// #362 verify r2 D: how the listing of a profile with no window shows a window that has no profile, which
    /// no `--profile` selects.
    static let noProfileLabel = "(no profile)"

    /// #362: the one listing entry of a miss whose follow-up enumeration failed. It names the kind of
    /// failure and its AppleScript error code, never the error's own text, which can quote a tab's URL
    /// (#227), and it makes no claim about what is open.
    static func enumerationFailureNote(_ error: Error) -> String {
        let kind: String
        switch error {
        case SafariBrowserError.appleScriptFailed(let message):
            kind = SafariBridge.appleScriptErrorCode(in: message).map { "AppleScript error \($0)" } ?? "an AppleScript error"
        case SafariBrowserError.processTimedOut(_, let seconds):
            kind = "timed out after \(seconds) s"
        case SafariBrowserError.windowEnumerationCorrupt(_, .windowsChanged):
            // #355 verify round 1: two windows with one id come from a window raised mid-read.
            kind = "the list came back malformed: the windows changed while it was read, so running the command again may help"
        case SafariBrowserError.windowEnumerationCorrupt:
            kind = "the list came back malformed"
        default:
            kind = "an unexpected \(type(of: error))"
        }
        return "\(enumerationFailurePrefix): \(kind); nothing is known about what is open)"
    }

    /// #370: the second way out of `ambiguousWindowMatch`, naming one candidate's tab. Without `--profile`
    /// (`windowIDs` nil) the numbers listed are the ones `--window N --tab-in-window M` takes. Under `--profile`,
    /// `--window N` counts only that profile's windows while the candidates show Safari's numbers, so the advice
    /// follows the rule of the `documentNotFound` listings (#362): a candidate that names a window id is
    /// targeted with `--window-id W --tab-in-window M`, with or without `--profile`; one marked `(no window id)`
    /// with `--window N --tab-in-window M` without `--profile`.
    static func ambiguousTabAdvice(candidates: Int, windowIDs: [Int?]?) -> String {
        guard let windowIDs else {
            return "Use --window N --tab-in-window M, with the window and tab numbers listed above, to target a specific tab by position (with --profile, N counts only that profile's windows, whatever number is listed)."
        }
        // An id counts when `SafariBridge.windowIDNote` would print it.
        let named = (0..<candidates).filter { $0 < windowIDs.count && (windowIDs[$0] ?? 0) > 0 }.count
        if named == candidates {
            return "Use --window-id W --tab-in-window M, with the window id and tab number listed above, to target a specific tab, with or without --profile (the window numbers listed are Safari's own; with --profile, --window N counts only that profile's windows, so do not copy them into --window). A window's id lasts only while it is open."
        }
        if named == 0 {
            return "Use --window N --tab-in-window M without --profile, with the window and tab numbers listed above, to target a specific tab by position (the numbers listed are Safari's own; with --profile, N counts only that profile's windows). These candidates carry no window id to use with --window-id."
        }
        return "Target a candidate that names a window id with --window-id W --tab-in-window M, with or without --profile, and one marked (no window id) with --window N --tab-in-window M without --profile (the window numbers listed are Safari's own; with --profile, --window N counts only that profile's windows). A window's id lasts only while it is open."
    }

    /// #72: `No Safari document matches …` used to stop at the listing, which
    /// left the reader to guess whether the flag had been rejected or had
    /// simply not matched. The two look nothing alike to the tool and
    /// identical to the user, so say which one happened and what to type next.
    ///
    /// The advice differs by what was being matched: a URL substring miss is
    /// fixed by refining the substring, while a positional miss (`window 4`)
    /// is fixed by reading coordinates off the listing above.
    static func targetingHint(for pattern: String, listing: [String] = []) -> String {
        // #362: nothing above says what is open, so no advice may lean on the listing.
        if listing.contains(where: { $0.hasPrefix(enumerationFailurePrefix) }) {
            return """
                Hint: the target was not found, and the open tabs could not be listed afterwards, so the
                      listing above says nothing about what is open. Run `safari-browser documents` to see
                      the open tabs and their coordinates, then retarget.
                """
        }
        // #362 verify F2: no window of the profile given is open, so the listing names the windows of other
        // profiles (`window 2 (window id 303) [Work]: …`). The `--url` substring advice does not apply, and a
        // number copied into `--window N` with `--profile` counts only that profile's windows.
        if pattern.hasPrefix(profileMissPrefix) {
            return profileMissHint(listing)
        }
        // #354: `--window N` read as window id W at command start, and W is gone. Nothing listed has coordinates to
        // copy, and N may now name another window, which the command deliberately did not use.
        let pinned = pattern.range(of: #"^window \d+( tab \d+)? \(window id \d+ at command start\)"#,
                                   options: .regularExpression) != nil
        if pinned, listing.contains(where: { $0.contains("Safari did not answer") }) {
            // The anchor of `js` / `wait` / `save-pdf` could not be read: the window may well be open (verify round 2).
            return """
                Hint: the window that --window N named when the command started could not be read just now (the line
                      above gives the possible reasons), and the command did not move on to the window now in that
                      position. Run `safari-browser documents` to see the open windows (`--json` gives the ids
                      --window-id W takes), then retry or retarget.
                """
        }
        if pinned, listing.allSatisfy({ $0.hasPrefix("(") }) {
            // A missing tab can be the reason only when the pattern names one (verify round 2). A window-level
            // miss can come from a step that named the window's current tab, so the hint names both; the note
            // above says which of the two is known (gate round 1).
            let namesTab = pattern.range(of: #"^window \d+ tab \d+ "#, options: .regularExpression) != nil
            let what = namesTab ? "is no longer open, or no longer has that tab,"
                : "is no longer open, or its current tab could not be found,"
            return """
                Hint: the window that --window N named when the command started \(what) and the command did
                      not move on to the window now in that position. Run `safari-browser documents` to see the
                      open windows (`--json` gives the ids --window-id W takes), then retarget.
                """
        }
        // #352: not positional — sending the reader to `--window N` would swap a
        // stable name for the one that moves. A lost `.resolvedTab` reads
        // `window id W tab T` too, but its listing has coordinates to copy.
        // #354 verify F9: a pinned `--window N` miss whose listing names windows by id only gets this hint too.
        if pattern.hasPrefix("window id ") || pinned,
           listing.allSatisfy({ $0.hasPrefix("(") || $0.hasPrefix("window id ") }) {
            return """
                Hint: read the open windows' ids from `safari-browser documents --json` (`window_id`)
                      and target one with --window-id W. A window's id lasts only while it is open.
                """
        }
        let positional = pattern.hasPrefix("window ") || pattern.hasPrefix("document ")
        if positional, listing.allSatisfy({ $0.hasPrefix("(") }) {
            // #362: every entry is a note, or there is none (verify F5/F7), so none has coordinates to copy.
            // #371: a miss that names a window and no tab (`window 4`) is pointed at --window N alone. `tabs`
            // reaches this hint (`tabs --window 1` with no window open), and it rejects --tab-in-window.
            if pattern.hasPrefix("window "), pattern.range(of: tabLabel, options: .regularExpression) == nil {
                return """
                    Hint: no tab is listed above. Run `safari-browser documents` to see the open tabs and their
                          coordinates, then target a window with --window N. (With --profile, N counts only
                          that profile's windows.)
                    """
            }
            return """
                Hint: no tab is listed above. Run `safari-browser documents` to see the open tabs and their
                      coordinates, then target one with --window N --tab-in-window M. (With --profile, N counts
                      only that profile's windows.)
                """
        }
        // #362 verify r2 B: a URL miss with no tab listed (an empty listing, or notes only) has no entry to refine
        // the substring against or to copy coordinates from; under --profile it is the listing of the third miss
        // in the spec's closed list, whose hint does not point at --window N.
        if !positional, listing.allSatisfy({ $0.hasPrefix("(") }) {
            return """
                Hint: --url matches a *substring* of the URL, not the whole URL, and not the title —
                      no tab's URL contained this text, and no tab is listed above. Run
                      `safari-browser documents` to see the open tabs and their URLs in full, then refine
                      the substring. For stricter matching see --url-exact / --url-endswith / --url-regex.
                """
        }
        let windowIDs = listingWindowIDs(listing)
        if positional {
            switch windowIDs {
            // Verify F10: an entry of a window-level miss names a window and its current tab's URL, no tab
            // number, so the advice covers both kinds of entry. F13: the miss line repeats the target as given
            // (what was typed, which can be a profile's ordinal; for `close`, the Safari number the resolver
            // produced); only the numbers in the entries are promised to be Safari's.
            case .named:
                return """
                    Hint: each entry above names its window's id — target that window with --window-id W,
                          adding --tab-in-window M where the entry names a tab; this selects the tab the entry
                          shows, with or without --profile. The window numbers in the entries are Safari's
                          own, as `safari-browser documents` prints them; with --profile, --window N counts
                          only that profile's windows, so do not copy them into --window. A window's id lasts
                          only while it is open.
                    """
            case .missing:
                return """
                    Hint: each entry above shows Safari's own window number, as `safari-browser documents`
                          prints it — target that window with --window N without --profile, adding
                          --tab-in-window M where the entry names a tab (with --profile, N counts only that
                          profile's windows). These entries carry no window id to use with --window-id.
                    """
            case .mixed:
                // #362 verify r2 C: some entries name a window id and some say they have none.
                return """
                    Hint: an entry that names a window id is targeted with --window-id W, adding
                          --tab-in-window M where the entry names a tab, with or without --profile. An entry
                          marked (no window id) is targeted with --window N, adding --tab-in-window M where the
                          entry names a tab, without --profile: its numbers are Safari's own, as
                          `safari-browser documents` prints them, and with --profile, --window N counts only
                          that profile's windows. A window's id lasts only while it is open.
                    """
            case .none:
                // #371: --tab-in-window M is named only where an entry names a tab. The entries of a window
                // number out of range, and of `--document N` beyond the last tab, name windows; `tabs --window N`
                // for a window that is not open gets the first of these, and `tabs` rejects --tab-in-window.
                let labels = entryLabels(listing)
                let namingATab = labels.filter { $0.range(of: tabLabel, options: .regularExpression) != nil }.count
                if namingATab == 0, pattern.hasPrefix("document ") {
                    return """
                        Hint: each entry above names a window, not a tab — target one with --window N, the
                              number after `window` in its entry. (With --profile, N counts only that
                              profile's windows. --document N numbers the tabs as `safari-browser documents`
                              does, which can differ from the [N] shown above.)
                        """
                }
                if namingATab == 0 {
                    return """
                        Hint: each entry above names a window, not a tab — target one with --window N, the
                              number after `window` in its entry. (With --profile, N counts only that
                              profile's windows.)
                        """
                }
                if namingATab < labels.count {
                    return """
                        Hint: each entry above shows its own coordinates — target one with --window N,
                              adding --tab-in-window M where the entry names a tab. (With --profile, N counts
                              only that profile's windows. --document N numbers the tabs as
                              `safari-browser documents` does, which can differ from the [N] shown above.)
                        """
                }
                return """
                    Hint: each entry above shows its own coordinates — target one with
                          --window N --tab-in-window M. (With --profile, N counts only that
                          profile's windows. --document N numbers the tabs as `safari-browser documents`
                          does, which can differ from the [N] shown above.)
                    """
            }
        }
        // Continuation lines carry the hint's own six-space indent: the interpolation below does not add it.
        let retarget: String
        switch windowIDs {
        case .named:
            retarget = """
                Or target
                      one listed tab with --window-id W --tab-in-window M, with or without --profile (each entry
                      names its window's id; the window numbers in the entries are Safari's own, and with
                      --profile, --window N counts only that profile's windows, so do not copy them into --window).
                """
        case .missing:
            retarget = """
                Or target
                      positionally with --window N --tab-in-window M without --profile (the numbers shown
                      are Safari's own; with --profile, N counts only that profile's windows).
                """
        case .mixed:
            retarget = """
                Or target
                      one listed tab by its window: an entry that names a window id with --window-id W
                      --tab-in-window M, with or without --profile; an entry marked (no window id) with
                      --window N --tab-in-window M without --profile (its numbers are Safari's own; with
                      --profile, N counts only that profile's windows).
                """
        case .none:
            retarget = """
                Or target
                      positionally with --window N --tab-in-window M (coordinates are shown per entry;
                      with --profile, N counts only that profile's windows; --document N numbers the
                      tabs as `safari-browser documents` does, which can differ from the [N] shown above).
                """
        }
        return """
            Hint: --url matches a *substring* of the URL, not the whole URL, and not the title —
                  no tab's URL contained this text. Refine it against the URLs above, if any are listed
                  (shown without their query or fragment — `safari-browser documents` prints them in
                  full). An entry with a `…` marker (`?…`, `#…`, `…@`, `;…`) shows less than the URL
                  and is not itself part of any URL: copy only what precedes its first marker (it can
                  be short, as in `https://…@host`) into --url, and take the whole URL from
                  `safari-browser documents` for --url-exact or --url-endswith. \(retarget)
                  For stricter matching see --url-exact / --url-endswith / --url-regex.
            """
    }

    /// #362: whether a listing's entries name their windows' ids, read from each entry's label (the text
    /// before its first `: `), never from the URL after it. `SafariBridge.entryLabel` and
    /// `SafariBridge.checkWindowID` build the labels. `.named`: every entry names an id beside Safari's number;
    /// `.missing`: some entry says `(no window id)` and none names an id; `.mixed` (verify r2 C): some entries
    /// name an id (either label form) and the others say `(no window id)`; `.none`: anything else.
    enum ListingWindowIDs { case none, named, missing, mixed }

    static func listingWindowIDs(_ listing: [String]) -> ListingWindowIDs {
        let labels = entryLabels(listing)
        let named = #"^window \d+( tab \d+)? \(window id \d+\)$"#
        let withID = labels.filter {
            $0.range(of: named, options: .regularExpression) != nil || $0.hasPrefix("window id ")
        }.count
        let withoutID = labels.filter { $0.hasSuffix(" (no window id)") }.count
        if withoutID > 0 {
            return withID > 0 && withID + withoutID == labels.count ? .mixed : .missing
        }
        if !labels.isEmpty, labels.allSatisfy({ $0.range(of: named, options: .regularExpression) != nil }) {
            return .named
        }
        return .none
    }

    /// #371: how a positional pattern (`window 2 tab 9 (window has 2 tab(s))`) and an entry's label
    /// (`window 2 tab 1`) begin when they name a tab; `window 4` and `window 2 (Safari window 3)` name a window only.
    private static let tabLabel = #"^window \d+ tab \d+"#

    /// The label of each entry that is not a note: the text before its first `: `.
    private static func entryLabels(_ listing: [String]) -> [String] {
        listing.filter { !$0.hasPrefix("(") }
            .map { entry in entry.range(of: ": ").map { String(entry[..<$0.lowerBound]) } ?? entry }
    }

    /// #362 verify F2, r2 D: the hint of the miss whose pattern is `(profile: "X")`. Its listing names every open
    /// window as `window N (window id W) [P]`, where `P` is the window's profile, or `(no profile)` for a window
    /// that has none, which no `--profile` selects.
    ///
    /// #374: `P` is what stands in front of the title of the current tab in the window name (`WindowInfo.profile`), and
    /// when the two do not fit, part of a page title can be taken for it: so it can hold any text,
    /// `] (window id 999): ` and line separators included. Whether an entry carries a
    /// window id is therefore read only from the text before the bracket, `window N (window id W) [` or
    /// `window N (no window id) [`, which `SafariBridge.pickNativeTarget` writes from numbers alone.
    private static func profileMissHint(_ listing: [String]) -> String {
        if listing.isEmpty {
            return """
                Hint: no window of the profile named in --profile is open, and no window of another profile
                      is listed either. Run `safari-browser documents` to see what is open.
                """
        }
        // Read on the whole entry, anchored where the label is, not on the text before the first `: `: a profile
        // name, or a window title that became one, can contain `: ` (verify r3 F27). #374: no pattern reads
        // past the opening bracket for the id, and none uses `.`, which stops at a line separator.
        let entries = listing.filter { !$0.hasPrefix("(") }
        func count(_ pattern: String) -> Int {
            entries.filter { $0.range(of: pattern, options: .regularExpression) != nil }.count
        }
        let withoutProfile = count(#"^window \d+ \((?:window id \d+|no window id)\) \["#
            + NSRegularExpression.escapedPattern(for: noProfileLabel) + #"\]: "#)
        let withProfile = entries.count - withoutProfile
        let withID = count(#"^window \d+ \(window id \d+\) \["#)
        let withoutID = count(#"^window \d+ \(no window id\) \["#)
        var sentences = ["no window of the profile named in --profile is open."]
        if withProfile > 0 {
            sentences.append("The windows listed above belong to other profiles, each one's profile shown in brackets: check the --profile name against them.")
            if withoutProfile > 0 {
                sentences.append("A window shown as [\(noProfileLabel)] has none, and no --profile selects it.")
            }
        } else {
            sentences.append("None of the windows listed above has a profile (each is shown as [\(noProfileLabel)]), and no --profile selects them: check the --profile name, or leave --profile out.")
        }
        // Verify r3 F1/F12: `--window-id W` only when some entry names an id, and `--window N` without `--profile`
        // for the entries that do not, as the spec's three-way rule says.
        if withID > 0 {
            let which = withoutID > 0 ? "a listed window whose entry names its id, use --window-id W with that id"
                                      : "a listed window, use --window-id W with the id its entry names"
            let bracketed = withProfile > 0 ? " or, where its brackets name a profile, with that profile" : ""
            sentences.append("To target \(which), without --profile\(bracketed).")
        }
        sentences.append("The window numbers in the entries are Safari's own; with --profile, --window N counts only that profile's windows, so do not copy them into --window with --profile."
            + (withID > 0 ? " A window's id lasts only while it is open." : ""))
        if withoutID > 0 {
            sentences.append(withID > 0
                ? "An entry that says (no window id) is targeted with --window N without --profile, using the number shown."
                : "The entries carry no window id: target a listed window with --window N without --profile, using the number shown.")
        }
        return wrapHint(sentences.joined(separator: " "))
    }

    /// Wraps a hint assembled from parts at word boundaries, `Hint: ` before the first line and the hint's six-space
    /// indent before the others, as the fixed hints are written by hand. The bracketed markers a listing shows,
    /// `(no window id)` and `[(no profile)]`, stay on one line.
    private static func wrapHint(_ text: String, width: Int = 98) -> String {
        let kept = ["(no window id)", "[\(noProfileLabel)]"]
        let joiner = "\u{1}"
        var protected = text
        for phrase in kept { protected = protected.replacingOccurrences(of: phrase, with: phrase.replacingOccurrences(of: " ", with: joiner)) }
        var lines: [String] = []
        var line = "Hint:"
        for word in protected.split(separator: " ") {
            if line.count + 1 + word.count > width, line.count > 6 {
                lines.append(line)
                line = "     "
            }
            line += " " + word
        }
        lines.append(line)
        return lines.joined(separator: "\n").replacingOccurrences(of: joiner, with: " ")
    }
}

/// Why `decodeWindowEnumeration` rejected Safari's window list (#355); it picks the advice in
/// `windowEnumerationCorrupt`'s message.
enum WindowEnumerationProblem: Sendable, Equatable {
    /// A list the script cannot produce. Running the command again may help; if not, a bug.
    case shape
    /// Two windows reported one id: a window opened or was raised mid-read and was read twice.
    case windowsChanged
    /// A window id that arrived as a real number (an id of 2^29 or more arrives as one). Other
    /// non-integer window ids (booleans, raw data, classes, text, lists) are `.shape`.
    case windowIDNotInteger
}

extension SafariBrowserError {
    /// #353: what a window-level command had already done when its target check failed. Carried by
    /// `targetChangedBeforeActing` so the message says it.
    enum TargetChangeStage: String, Sendable, Equatable {
        /// The first script that acts on the target: nothing was closed, switched, raised or typed.
        case beforeAnyAction
        /// Native `upload`, at the read or at the first checks of its worker: the tab may already have been made
        /// current; no window was raised and no file dialog was opened.
        case afterTabSwitch
    }
}
