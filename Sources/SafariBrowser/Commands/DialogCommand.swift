import ApplicationServices
import ArgumentParser
import Foundation

/// #103 — inspect and dismiss a blocking Safari dialog.
///
/// #89 made these dialogs detectable and refused to close them, on the grounds
/// that clicking an unread dialog can confirm an action the user never saw.
/// That holds for anything automatic. It left no path at all for the case where
/// the user *has* read it and just wants it gone.
///
/// This is that path, shaped so the original objection still bites: the button
/// has to be named, or be the one that the dialog itself names as cancelling it
/// (#339); there is no press-the-default shortcut, and the dialog's own
/// text is printed before anything happens. Automatic dismissal remains absent
/// and should stay absent.
struct DialogCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "dialog",
        abstract: "Inspect or dismiss a blocking Safari dialog (alert / confirm / file picker), or save the page of the panel that prints as a PDF",
        subcommands: [DialogListCommand.self, DialogDismissCommand.self, DialogSavePDFCommand.self],
        defaultSubcommand: DialogListCommand.self
    )
}

struct DialogListCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "list",
        abstract: "Show the blocking dialog's text and buttons, if one is present"
    )

    @OptionGroup var scope: DialogScopeOptions

    @Flag(name: .long, help: "Also show the printer that the panel that prints has; its name can have an address of the network in it")
    var printer = false

    /// What is said of the printer, when it was asked for.
    enum Printer: Equatable { case name(String), unread }

    /// Rendered separately from the printing so the wording is testable.
    ///
    /// Message and buttons go through the same helpers as the #126 entry-point
    /// warning, so the two never describe one dialog in two vocabularies: an
    /// agent that saw the one-line warning recognises the same dialog here. A
    /// dialog with no readable text still blocks; the helper's stand-in says
    /// so rather than reading as "no dialog".
    static func describe(_ dialog: SafariBridge.BlockingDialog, windowID: Int? = nil, printer: Printer? = nil) -> String {
        let target = windowID.map { " --window-id \($0)" } ?? ""
        let identity = windowID.map { "\n  window: Safari window id \($0)" } ?? ""
        let start = PreferredProfile.isSwitchedOff ? PreferredProfile.withoutIt : ""
        let name = "To dismiss it, name the button:\n  \(start)safari-browser dialog dismiss\(target) --button \"<title>\""
        var next = [name]
        if dialog.isPanel, !dialog.isEmptySheet {
            let isRead = if case .name? = printer { true } else { false }
            next = dialog.panel == .print ? ["To save the page as a PDF, and print nothing:\n  \(start)safari-browser dialog save-pdf\(target) <path>"] : []
            next += ["Not shown, because it was not read: \(isRead ? NativePanel.notShownWithPrinter : NativePanel.notShown), and what is behind this panel. "
                + (dialog.cancel == nil ? PanelCancelUnknown.note : "So only the button that cancels this panel can be pressed, "
                + "when the person at the Mac wants that (\(cancelRisk)); the person has to press any other.\n  \(start)safari-browser dialog dismiss\(target) --cancel")]
        } else if let cancel = dialog.cancel, !cancel.isListed {
            next = (dialog.buttons.isEmpty ? [] : [name])
                + ["To cancel it, when the person at the Mac wants that (\(cancelRisk)):\n  \(start)safari-browser dialog dismiss\(target) --cancel"]
        } else if dialog.isEmptySheet {
            next = [emptySheetNote]
        }
        let printing = switch printer {
        case .name(let name): "\n  printer: \(TerminalText.quotedDialogField(name))"
        case .unread: "\n  printer: it could not be read"
        case nil: ""
        }
        return "blocking dialog present\n\(fields(dialog))\(printing)\(identity)\n\n" + next.joined(separator: "\n")
    }

    private static func fields(_ dialog: SafariBridge.BlockingDialog) -> String {
        "  message: \(BlockingDialogWarning.messageText(dialog))\n  buttons: \(BlockingDialogWarning.buttonsText(dialog))"
            + (dialog.cancel.map { $0.isListed ? "" : "\n  cancel: \(cancelText($0))" } ?? "")
    }

    /// The button that cancels, which can have no title.
    static func cancelText(_ cancel: SafariBridge.BlockingDialog.Cancel) -> String {
        "the button that the dialog names as cancelling it"
            + (cancel.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "" : ", " + TerminalText.quotedDialogField(cancel.title))
    }

    static let cancelRisk = "it can use up a download that the site offers only once"

    /// #358: which panel it is cannot be read, so it says "may".
    static let emptySheetNote = "Nothing in this panel can be read. It may be the panel that saves a file, which macOS draws and not Safari: "
        + "safari-browser cannot press or type there. The person at the Mac has to answer it in Safari; cancelling is not harmless, \(cancelRisk)."

    /// #359: what was seen by a look that was not complete. Such a dialog can be read in part only, or be a page window
    /// whose own parts could not be read, so it says "may". Several without a scope can belong to windows of any profile:
    /// their text is not shown, as for `ambiguousBlockingDialog`. Nor is that of a window itself: what was read can be the
    /// side bar of a page window of another profile.
    static func describe(seen: [WindowDialogObservation.SeenDialog], scope: DialogScope?) -> String {
        let blocks = seen.map { one -> String in
            let hidden = scope == nil && (seen.count > 1 || one.isWindow)
            let look = scope == .window(one.windowID) ? "" : "\n  look at this window only: \(PreferredProfile.isSwitchedOff ? PreferredProfile.withoutIt : "")safari-browser dialog list --window-id \(one.windowID)"
            return (hidden ? "" : fields(one.dialog) + "\n") + "  window: Safari window id \(one.windowID)"
                + (one.dialog.isEmptySheet ? "\n  \(emptySheetNote)" : "") + look
        }
        return (scope.map { $0.label + "\n" } ?? "")
            + "\(seen.count == 1 ? "a blocking dialog" : "\(seen.count) blocking dialogs") may be present; the inspection is incomplete, and this is what was seen\n"
            + blocks.joined(separator: "\n\n")
            + "\n\nNo button can be pressed before an inspection is complete."
    }

    static let noDialogMessage = "no blocking dialog found"
    static let undetectedDialogGuidance = "Only dialogs that Safari exposes to other programs can be found. "
        + "A window in a Space that is not shown now is not among them, nor is one of a tab that is not the current tab of its window. "
        + "If one is visible, stop automation and handle it manually. "
        + "Do not repeat the page action."

    /// The windows of the scope could not be read (#600). Without a scope all windows were looked at already.
    static func reportDialogWindow(besides scope: DialogScope?, afterPress: Bool = false, _ lookEverywhere: () -> WindowDialogObservation) {
        guard let scope, let line = BlockingDialogWarning.ownWindowLine(lookEverywhere(), besides: scope.windowIDs, afterPress: afterPress) else { return }
        FileHandle.standardError.write(Data((line + "\n").utf8))
    }

    static func reportVisibilityLimit() {
        FileHandle.standardError.write(Data((undetectedDialogGuidance + "\n").utf8))
    }

    func run() async throws {
        try Self.report(in: try await scope.resolve(), printer: printer)
    }

    static func report(in scope: DialogScope?, printer: Bool = false) throws {
        let observation = SafariBridge.observeBlockingDialogs(windowIDs: scope?.windowIDs), scan = observation.scanResult
        // Also when several dialogs were seen: there can be more, and which windows they are in is what is asked next.
        if observation.isIncomplete {
            // One window that does not answer can have taken all the time, and what was seen before it is lost when the
            // caller stops waiting. So it looks once more, with a share of the time for each window.
            let look = SafariBridge.observeBlockingDialogs(windowIDs: scope?.windowIDs, sharingTime: true)
            let seen = look.seenDialogs.count >= observation.seenDialogs.count ? look.seenDialogs : observation.seenDialogs
            if !seen.isEmpty { print(Self.describe(seen: seen, scope: scope)) }
            Self.reportDialogWindow(besides: scope) { SafariBridge.observeBlockingDialogs(sharingTime: true) }
            throw SafariBrowserError.dialogInspectionIncomplete(unread: look.unreadWindowIDs.isEmpty ? observation.unreadWindowIDs : look.unreadWindowIDs)
        }
        var found: Printer?
        if printer, case .one(let dialog) = scan, dialog.panel == .print, let windowID = observation.singleDialogWindowID {
            found = PrintPanelPDF(windowID: windowID, name: "", controls: PrintPanelAXControls.init).printer().map(Printer.name) ?? .unread
        }
        print(try Self.output(for: scan, scope: scope, windowID: observation.singleDialogWindowID, printer: found))
        if printer, found == nil { FileHandle.standardError.write(Data("--printer: this is not the panel that prints, so there is no printer.\n".utf8)) }
        if scan == .none { Self.reportVisibilityLimit() }
    }

    /// `scope` is what was asked for, and `windowID` the window that has the dialog. Without a scope, neither the id nor
    /// a scoped `dismiss` is suggested: that would drop the check that no other window has a dialog.
    static func output(for scan: SafariBridge.DialogScan, scope: DialogScope? = nil, windowID: Int? = nil, printer: Printer? = nil) throws -> String {
        switch scan {
        case .inspectionIncomplete:
            throw SafariBrowserError.dialogInspectionIncomplete()
        case .sessionLocked:
            throw SafariBrowserError.guiSessionLocked
        case .sessionUnavailable:
            throw SafariBrowserError.guiSessionUnavailable
        case .accessibilityDenied:
            throw SafariBrowserError.accessibilityRequired(flag: "dialog list")
        case .none:
            return (scope.map { $0.label + "\n" } ?? "") + DialogListCommand.noDialogMessage
        case .one(let dialog):
            // The label of one window says no more than the line with its id.
            let label = scope.flatMap { $0 == windowID.map(DialogScope.window) ? nil : $0.label + "\n" } ?? ""
            return label + DialogListCommand.describe(dialog, windowID: scope == nil ? nil : windowID, printer: printer)
        case .many(let messages):
            // Fail-closed rather than showing one of several: the next step is
            // `dismiss`, and a listing that silently picked one would send the
            // user to press a button on a dialog they were not shown.
            throw SafariBrowserError.ambiguousBlockingDialog(messages: messages, scope: scope?.label)
        }
    }
}

struct DialogDismissCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "dismiss",
        abstract: "Press a named button on the blocking dialog, or the one that cancels it",
        discussion: """
            The button must be named exactly, as shown by `dialog list`. A panel like
            the one that prints can show no buttons and still say which of them
            cancels it: --cancel presses that one. Of a panel that chooses a file,
            saves or prints, it is the only button that can be pressed, by either
            option: what is selected there, or the printer, is not read. Cancelling
            can use up a download that the site offers only once, so ask the person
            first. There is
            deliberately no way to press "the default button" — that is the
            unread-confirmation hazard #89 refused to build, and a flag would not
            make it safer.

            Uses the Accessibility press action, which sends no synthetic key or
            mouse events, so it neither moves the cursor nor needs --allow-hid.
            It does change state, which is why you have to ask for it.
            """
    )

    @Option(name: .long, help: "Exact title of the button to press, as shown by `dialog list`")
    var button: String?

    @Flag(name: .long, help: "Press the button that cancels the dialog, as the dialog names it or a file panel marks it, also when no button can be read")
    var cancel = false

    @OptionGroup var scope: DialogScopeOptions

    @Option(name: .customLong("expect-window-id"), help: "Expected stable Safari window ID; requires --expect-message")
    var expectWindowID: Int?

    @Option(name: .long, help: "Expected raw dialog message; requires --expect-window-id")
    var expectMessage: String?

    static let expectationMismatch = "Dialog does not match the supplied expectation; no button was pressed."

    static func validateExpectedMessage(_ expected: String?, actual: SafariBridge.BlockingDialog) throws {
        guard let expected else { return }
        guard actual.message == expected else { throw ValidationError(expectationMismatch) }
    }

    /// Which button a title names, or why it names none.
    ///
    /// Exact match after trimming — deliberately not a substring or fuzzy match.
    /// "OK" must not press "OK all": that is a different action, and picking the
    /// nearest one is the class of guess this command exists to avoid.
    enum ButtonSelection: Equatable {
        case found(index: Int)
        case notFound(available: [String])
        case ambiguous(title: String, count: Int)
    }

    static func selectButton(titled title: String, from buttons: [String]) -> ButtonSelection {
        let wanted = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let matches = buttons.enumerated().filter {
            $0.element.trimmingCharacters(in: .whitespacesAndNewlines) == wanted
        }
        switch matches.count {
        case 1: return .found(index: matches[0].offset)
        case 0: return .notFound(available: buttons)
        default: return .ambiguous(title: wanted, count: matches.count)
        }
    }

    /// Whether to press, decided against the dialog *as it is at press time*.
    ///
    /// The command reads the dialog once to show its buttons and to resolve the
    /// title the user named, then presses. Those are two separate Accessibility
    /// lookups, and between them the page can dismiss the dialog and put up
    /// another one. Deciding by *position* would then press a button on a dialog
    /// the user never saw — #89's hazard, arriving through the back door, and
    /// caught only when the replacement happened to have fewer buttons.
    ///
    /// So the decision is made against the current dialog and refuses unless it
    /// is still the one that was read. The fingerprint is message plus button
    /// titles in order: not a true identity, but a dialog matching both is the
    /// one the user read for any purpose that matters here. Every mismatch
    /// presses nothing, which is the only acceptable direction for this to fail.
    enum PressDecision: Equatable {
        case press(index: Int)
        case pressCancel
        case refuseDialogChanged
        case refuseCancelGone
        case refuseButtonGone(available: [String])
        case refuseAmbiguous(title: String, count: Int)
    }

    static func decidePress(
        title: String,
        expected: SafariBridge.BlockingDialog,
        current: SafariBridge.BlockingDialog
    ) -> PressDecision {
        guard current == expected else { return .refuseDialogChanged }
        switch selectButton(titled: title, from: current.buttons) {
        case .found(let index): return .press(index: index)
        case .notFound(let available): return .refuseButtonGone(available: available)
        case .ambiguous(let t, let count): return .refuseAmbiguous(title: t, count: count)
        }
    }

    /// The same for `--cancel`. A panel without readable text and buttons equals every other one, and one that saves a file
    /// must not be cancelled for one that prints: it has to be the same dialog, not only one with the same words.
    static func decideCancel(expected: SafariBridge.BlockingDialog, current: SafariBridge.BlockingDialog) -> PressDecision {
        guard current == expected, let identity = current.identity, identity == expected.identity else { return .refuseDialogChanged }
        guard let cancel = current.cancel else { return .refuseCancelGone }
        return cancel == expected.cancel ? .pressCancel : .refuseDialogChanged
    }

    /// Whether the one button with this title is the one that cancels the dialog.
    static func cancels(_ title: String, _ dialog: SafariBridge.BlockingDialog) -> Bool {
        guard let cancel = dialog.cancel, cancel.isListed, case .found(let index) = selectButton(titled: title, from: dialog.buttons) else { return false }
        return dialog.buttons[index] == cancel.title
    }

    /// Printed before the press, so the log records *what* was dismissed rather
    /// than only that something was. Reconstructing that afterwards is
    /// impossible — the dialog is gone.
    static func preamble(for dialog: SafariBridge.BlockingDialog, pressing button: String) -> String {
        preamble(for: dialog, pressed: TerminalText.quotedDialogField(button))
    }

    private static func preamble(for dialog: SafariBridge.BlockingDialog, pressed: String) -> String {
        """
            dismissing dialog
              message: \(BlockingDialogWarning.messageText(dialog))
              pressing: \(pressed)
            """
    }

    /// A title that trims to nothing names no button — but `selectButton`
    /// trims both sides, so `--button ""` would match a button whose title is
    /// whitespace, and Foundation's whitespace set includes characters like
    /// U+00A0 and U+200B that render as an ordinary-looking blank. `dialog list`
    /// shows such a button as `""`, so the user cannot even see what they would
    /// be pressing. Rejected at parse time rather than handled later.
    func validate() throws {
        if let windowID = scope.windowID, let expectWindowID, windowID != expectWindowID {
            throw ValidationError("--window-id and --expect-window-id must identify the same window")
        }
        guard (expectWindowID == nil) == (expectMessage == nil) else {
            throw ValidationError("--expect-window-id and --expect-message must be supplied together")
        }
        if let expectWindowID, expectWindowID <= 0 {
            throw ValidationError("--expect-window-id must be a positive stable window ID, not a window index")
        }
        guard (button != nil) != cancel else {
            throw ValidationError("Give either --button with the title of the button, or --cancel")
        }
        if let button, button.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            throw ValidationError(
                "--button needs the button's title. An empty or whitespace-only value names "
                + "nothing, and this command never presses a button you did not name.")
        }
    }

    func run() async throws {
        try execute(
            in: try await scope.resolve(expecting: expectWindowID),
            inspect: { SafariBridge.observeBlockingDialogs(windowIDs: $0?.windowIDs) },
            press: { expectedID, scope, decide in
                SafariBridge.pressDialogButton(expectedWindowID: expectedID, windowIDs: scope?.windowIDs, deciding: decide)
            },
            lookEverywhere: { SafariBridge.observeBlockingDialogs(sharingTime: true) })
    }

    /// The looks after a press (#240). Safari keeps a dialog in its tree while it fades out, 0.4 s on macOS 27.4, and the
    /// window cannot always be read whole in that time. So the dialog that was pressed, or an incomplete answer, is looked at
    /// again for a short time, also when the next dialog stands beside it already. Another dialog alone is reported at once,
    /// also one of the same words: it is another element.
    struct Fading {
        var looks = 10
        var seconds = 1.0
        var pause: () -> Void = { usleep(100_000) }

        func look(for pressed: SafariBridge.BlockingDialog, _ inspect: () -> WindowDialogObservation) -> WindowDialogObservation {
            let end = ProcessInfo.processInfo.systemUptime + seconds
            var seen = inspect()
            for _ in 0..<looks {
                let isStillSeen = pressed.identity != nil && seen.seenDialogs.contains { $0.dialog.identity == pressed.identity }
                if !isStillSeen, seen.scanResult != .inspectionIncomplete { return seen }
                guard ProcessInfo.processInfo.systemUptime < end else { break }
                pause()
                seen = inspect()
            }
            return seen
        }
    }

    /// The same scope is used for observation, synchronous re-read/press and
    /// post-action reporting. Dependencies keep AX operations at the boundary.
    func execute(
        in scope: DialogScope?,
        inspect: (DialogScope?) -> WindowDialogObservation,
        press: (Int, DialogScope?, (SafariBridge.BlockingDialog) -> SafariBridge.DialogButton?) -> SafariBridge.DialogPressOutcome,
        lookEverywhere: () -> WindowDialogObservation = { .unavailable(reason: "incomplete") },
        fading: Fading = .init()
    ) throws {
        let (dialog, observedWindowID) = try inspect(scope).oneDialog(scope: scope, flag: "dialog dismiss", lookEverywhere: lookEverywhere)

        try Self.validateExpectedMessage(expectMessage, actual: dialog)
        // Nil for `--cancel`: `validate` lets through one of the two only.
        let title = cancel ? nil : button
        if title == nil, dialog.cancel == nil {
            if dialog.isPanel, !dialog.isEmptySheet { throw PanelCancelUnknown() }
            throw SafariBrowserError.dialogCancelNotFound(available: dialog.buttons, isEmptySheet: dialog.isEmptySheet)
        }
        switch title.map({ DialogDismissCommand.selectButton(titled: $0, from: dialog.buttons) }) {
        case .notFound(let available):
            throw SafariBrowserError.dialogButtonNotFound(titled: title ?? "", available: available)
        case .ambiguous(let title, let count):
            throw SafariBrowserError.dialogButtonAmbiguous(titled: title, count: count)
        case .found, nil:
            if dialog.isPanel, let title, !Self.cancels(title, dialog) { throw PanelButtonRefused(title: title, cancel: dialog.cancel?.title) }
            if scope != nil { print("Safari window id \(observedWindowID)") }
            print(title.map { DialogDismissCommand.preamble(for: dialog, pressing: $0) }
                ?? DialogDismissCommand.preamble(for: dialog, pressed: dialog.cancel.map(DialogListCommand.cancelText) ?? ""))

            // The press re-reads the dialog and asks `decidePress` to rule on
            // what it now says. A dialog that changed in between gets nothing
            // pressed — deciding by position here is what would let a
            // replacement dialog absorb the click (#89's hazard).
            var refusal: DialogDismissCommand.PressDecision?
            let outcome = press(observedWindowID, scope) { current in
                let decision = (dialog.isPanel ? nil : title).map { DialogDismissCommand.decidePress(title: $0, expected: dialog, current: current) }
                    ?? DialogDismissCommand.decideCancel(expected: dialog, current: current)
                switch decision {
                case .press(let index): return .at(index)
                case .pressCancel: return .cancel
                default:
                    refusal = decision
                    return nil
                }
            }

            switch outcome {
            case .inspectionIncomplete:
                DialogListCommand.reportDialogWindow(besides: scope, lookEverywhere)
                throw SafariBrowserError.dialogInspectionIncomplete()
            case .pressed:
                // AXPress success means the action was dispatched, not that the
                // dialog closed — a page that queues several alerts puts the
                // next one up immediately. Say which happened rather than
                // letting "pressed" imply "gone".
                let after = fading.look(for: dialog) { inspect(scope) }
                // Several windows can be in it, so the window named above does not say what was looked at.
                func sayScope() { if let scope { print("inspection scope: \(scope.label)") } }
                switch after.scanResult {
                case .inspectionIncomplete:
                    sayScope()
                    // The dialog can have been a window of its own, and the next one can stand in another window (#600).
                    let all = scope == nil ? nil : lookEverywhere()
                    if let all, all.misses(observedWindowID) {
                        let others = all.windowIDsWithDialog.map { "window id \($0)" }.joined(separator: " and ")
                        print("pressed; the window of the dialog is gone" + (others.isEmpty ? "" : ", and a dialog is open in \(others)"))
                    } else {
                        print("pressed; could not re-check the inspection scope. Inspect Safari manually; do not repeat the press.")
                        if let all { DialogListCommand.reportDialogWindow(besides: scope, afterPress: true) { all } }
                    }
                    DialogListCommand.reportVisibilityLimit()
                case .none:
                    sayScope()
                    print("pressed; no dialog remains")
                    DialogListCommand.reportVisibilityLimit()
                case .one(let still):
                    // The windows of a profile can have it in another one than the window named above.
                    let place = scope.map { " in " + (after.singleDialogWindowID.map { "Safari window id \($0)" } ?? $0.label) } ?? ""
                    print("pressed; a dialog is still present\(place): "
                          + BlockingDialogWarning.messageText(still))
                case .many:
                    print(scope.map {
                        "pressed; more than one dialog is now present in \($0.label); inspect Safari before another action"
                    } ?? "pressed; more than one dialog is now present — run `dialog list`")
                case .sessionLocked:
                    sayScope()
                    print("pressed; could not re-check: " + SafariBrowserError.guiSessionLocked.localizedDescription)
                case .sessionUnavailable:
                    sayScope()
                    print("pressed; could not re-check: " + SafariBrowserError.guiSessionUnavailable.localizedDescription)
                case .accessibilityDenied:
                    sayScope()
                    print("pressed; could not re-check (Accessibility no longer available)")
                }
            case .sessionLocked:
                throw SafariBrowserError.guiSessionLocked
            case .sessionUnavailable:
                throw SafariBrowserError.guiSessionUnavailable
            case .accessibilityDenied:
                throw SafariBrowserError.accessibilityRequired(flag: "dialog dismiss")
            case .noDialogFound:
                throw SafariBrowserError.dialogGoneBeforePress(scope: scope?.label)
            case .ambiguous(let messages):
                throw SafariBrowserError.ambiguousBlockingDialog(messages: messages, scope: scope?.label)
            case .refused(let current):
                if expectWindowID != nil { throw ValidationError(Self.expectationMismatch) }
                switch refusal {
                case .refuseButtonGone(let available):
                    throw SafariBrowserError.dialogButtonNotFound(titled: title ?? "", available: available)
                case .refuseCancelGone:
                    if current.isPanel { throw PanelCancelUnknown() }
                    throw SafariBrowserError.dialogCancelNotFound(available: current.buttons, isEmptySheet: false)
                case .refuseAmbiguous(let title, let count):
                    throw SafariBrowserError.dialogButtonAmbiguous(titled: title, count: count)
                default:
                    throw SafariBrowserError.dialogChangedBeforePress(
                        nowMessage: current.message, nowButtons: current.buttons,
                        // Refused before the buttons were compared: it is not in the window that was read.
                        inAnotherWindow: refusal == nil)
                }
            case .indexOutOfRange(let count):
                throw SafariBrowserError.dialogChangedBeforePress(
                    nowMessage: "resolved index outside the dialog's \(count) buttons",
                    nowButtons: [])
            case .pressUnconfirmed(let axError, let certainlyNotDelivered):
                throw SafariBrowserError.dialogPressUnconfirmed(
                    axError: axError, certainlyNotDelivered: certainlyNotDelivered)
            }
        }
    }
}

extension WindowDialogObservation {
    /// The one dialog that was seen, and its window. Anything else is an error that says what was seen.
    func oneDialog(scope: DialogScope?, flag: String, lookEverywhere: () -> WindowDialogObservation) throws -> (dialog: SafariBridge.BlockingDialog, windowID: Int) {
        let dialog: SafariBridge.BlockingDialog
        switch scanResult {
        case .inspectionIncomplete:
            DialogListCommand.reportDialogWindow(besides: scope, lookEverywhere)
            throw SafariBrowserError.dialogInspectionIncomplete(unread: unreadWindowIDs)
        case .sessionLocked: throw SafariBrowserError.guiSessionLocked
        case .sessionUnavailable: throw SafariBrowserError.guiSessionUnavailable
        case .accessibilityDenied: throw SafariBrowserError.accessibilityRequired(flag: flag)
        case .none: throw SafariBrowserError.noBlockingDialog(scope: scope?.label)
        case .many(let messages): throw SafariBrowserError.ambiguousBlockingDialog(messages: messages, scope: scope?.label)
        case .one(let one): dialog = one
        }
        guard let windowID = singleDialogWindowID, windowID > 0 else { throw SafariBrowserError.dialogInspectionIncomplete() }
        if let scope, !scope.windowIDs.contains(windowID) { throw ValidationError(DialogDismissCommand.expectationMismatch) }
        return (dialog, windowID)
    }
}
