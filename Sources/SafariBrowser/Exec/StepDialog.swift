import Foundation

/// The native dialog that a step may answer (#493): `alert` and `confirm` of the page. A button is pressed only when three
/// things are the ones the script has: where the dialog comes from, its whole text, and the button. Whatever else is seen
/// ends the run, and nothing is pressed.
struct StepDialog: Equatable {
    static let defaultWithin = 10_000, longestWithin = 600_000
    /// The commands whose code can open a dialog while it runs. A closed list.
    static let commands: Set = ["click", "fill", "js", "press", "type"]

    /// Scheme, host and port, as the heading of the dialog has them.
    let from: String
    /// What the page says, without the heading.
    let message: String
    let button: String
    /// How long, in milliseconds, after the start of the step the dialog may take to come.
    let within: Int

    var texts: [String] { [from, message, button] }

    init(from: String, message: String, button: String, within: Int = Self.defaultWithin) {
        (self.from, self.message, self.button, self.within) = (from, message, button, within)
    }

    init(_ raw: AnyCodable, of command: String) throws {
        func refuse(_ text: String) -> ScriptParseError { .invalidStepSchema("'dialog' \(text)") }
        guard Self.commands.contains(command.split(separator: " ").first.map(String.init) ?? "") else {
            throw refuse("is for these commands: \(Self.commands.sorted().joined(separator: ", "))")
        }
        guard let object = raw.raw as? [String: AnyCodable] else { throw refuse("must be an object with 'from', 'message' and 'button'") }
        if let unknown = object.keys.filter({ !["from", "message", "button", "within"].contains($0) }).min() { throw refuse("has no key '\(unknown)'") }
        guard let from = object["from"]?.stringValue, let message = object["message"]?.stringValue, let button = object["button"]?.stringValue else {
            throw refuse("needs 'from', 'message' and 'button', all text")
        }
        var within = Self.defaultWithin
        if let given = object["within"] {
            guard let number = given.raw as? Int, (1...Self.longestWithin).contains(number) else {
                throw refuse("takes a whole number of milliseconds from 1 to \(Self.longestWithin) as 'within'")
            }
            within = number
        }
        self.init(from: from, message: message, button: button, within: within)
        // One with a reference is looked at when the reference has its value.
        let literal = texts.map { VariableStore.containsReference($0) ? nil : $0 }
        if let problem = Self.problem(from: literal[0], message: literal[1], button: literal[2]) { throw refuse(problem) }
    }

    var dictionary: [String: Any] { ["from": from, "message": message, "button": button, "within": within] }

    var problem: String? { Self.problem(from: from, message: message, button: button) }

    /// Why no dialog can be the one that is meant; nil when one can. A text that is not known yet is nil.
    static func problem(from: String?, message: String?, button: String?) -> String? {
        if let from, from.range(of: #"\A[a-z][a-z0-9+.-]*://(\[[0-9a-f:.]+\]|[^\s\p{C}/\\:?#@\[\]%<>^|]+)(:[0-9]{1,5})?\z"#, options: .regularExpression) == nil || !hasAddress(from) {
            return "takes scheme, host and, if it has one, port as 'from', such as https://forms.example, and nothing behind it"
        }
        if let from, let port = from.range(of: #":[0-9]+\z"#, options: .regularExpression), Int(from[port].dropFirst()).map({ $0 > 65535 }) != false {
            return "has a port in 'from' that there cannot be"
        }
        if let message, !canBeSeen(message) { return "needs the text of the dialog as 'message'" }
        if let button, !canBeSeen(button) { return "needs the title of the button as 'button'" }
        return nil
    }

    private static func canBeSeen(_ text: String) -> Bool {
        text.unicodeScalars.contains {
            switch $0.properties.generalCategory {
            case .control, .format, .surrogate, .unassigned, .spaceSeparator, .lineSeparator, .paragraphSeparator: false
            // An empty pattern of Braille is a symbol for Unicode.
            default: !$0.properties.isDefaultIgnorableCodePoint && $0 != "\u{2800}"
            }
        }
    }

    /// Whether what stands between square brackets, if anything does, is an address of version 6.
    private static func hasAddress(_ from: String) -> Bool {
        guard let open = from.firstIndex(of: "["), let close = from.firstIndex(of: "]") else { return true }
        var address = in6_addr()
        return inet_pton(AF_INET6, String(from[from.index(after: open)..<close]), &address) == 1
    }

    /// The button to press on `dialog`, by its place, or nil when it is not the dialog that is meant.
    func button(on dialog: SafariBridge.BlockingDialog) -> Int? {
        // The heading is Safari's and the text behind it is the page's. Joined they could not be told apart: a page can
        // write another address into its text, or put more in front of the sentence that the script has.
        // With a field it is a `prompt`, and its button would hand over what stands in the field.
        guard dialog.parts.count == 2, !dialog.hasField, names(dialog.parts[0]),
              Self.same(dialog.parts[1], message),
              case .found(let index) = DialogDismissCommand.selectButton(titled: button, from: dialog.buttons) else { return nil }
        return index
    }

    /// Whether the one address of the heading is `from`. It is taken out of the heading without looking at `from`, so that
    /// neither a bracket of the heading counts as part of `from` nor a part of the address as a bracket.
    private func names(_ heading: String) -> Bool { Self.address(in: heading).map { $0.utf8.elementsEqual(from.utf8) } ?? false }

    private static let pairs: [Unicode.Scalar: String] = ["“": "”", "„": "“”", "”": "”", "‘": "’", "‚": "‘’", "’": "’", "「": "」", "『": "』", "«": "»", "»": "«", "‹": "›", "\"": "\"", "'": "'", "[": "]", "【": "】", "〔": "〕", "〈": "〉", "《": "》", "(": ")", "（": "）", "<": ">"]

    /// The address in a heading; nil when there is none, or two, or when it is not known where it ends.
    static func address(in heading: String) -> String? {
        let sides = heading.components(separatedBy: "://")
        guard sides.count == 2 else { return nil }
        // A space without a width is none here: an address does not end there.
        func isSpace(_ character: Unicode.Scalar) -> Bool { character.properties.isWhitespace }
        func text(_ characters: some Sequence<Unicode.Scalar>) -> String { String(String.UnicodeScalarView(characters)) }
        let front = Array(sides[0].unicodeScalars), behind = Array(sides[1].unicodeScalars)
        let scheme = front.reversed().prefix { $0.isASCII && ($0.properties.isAlphabetic || $0.properties.numericType != nil || "+.-".unicodeScalars.contains($0)) }.reversed()
        let before = front.dropLast(scheme.count).last
        var rest: ArraySlice<Unicode.Scalar>, host: ArraySlice<Unicode.Scalar>
        if let before, let closing = pairs[before]?.unicodeScalars {
            // Between two marks, of which languages have the second in two shapes. One more of it could be a part of the address.
            // An address of version 6 has such marks of its own.
            let start = before == "[" && behind.first == "[" ? behind.firstIndex(of: "]").map { $0 + 1 } ?? 0 : 0
            guard let end = behind[start...].firstIndex(where: closing.contains), !behind[(end + 1)...].contains(where: closing.contains) else { return nil }
            (host, rest) = (behind[..<end], behind[(end + 1)...].prefix { !isSpace($0) })
        } else {
            // In front, a language without spaces can have a letter of its own.
            if let before, !isSpace(before), before != ":", before != "：", before.isASCII || !before.properties.isAlphabetic { return nil }
            host = behind.prefix { !isSpace($0) && $0 != "：" }
            rest = behind[host.endIndex...].prefix { !isSpace($0) }
            if host.last == ":" { host = host.dropLast() }
        }
        // Up to the next space nothing may follow that an address could go on with.
        guard rest.allSatisfy({ !$0.isASCII || ":\"')>".unicodeScalars.contains($0) }) else { return nil }
        return text(scheme) + "://" + text(host)
    }

    /// By bytes, apart from line breaks at the ends, as a check compares.
    private static func same(_ left: String, _ right: String) -> Bool {
        left.trimmingCharacters(in: .newlines).utf8.elementsEqual(right.trimmingCharacters(in: .newlines).utf8)
    }
}

/// Why a step with a `dialog` ended the run.
struct StepDialogFault: Error, Equatable {
    /// `dialogNotPressed`: no button was pressed. `dialogNotOver`: one was, or may have been, and it is not known to be over.
    let code: String
    let message: String

    static func notPressed(_ message: String) -> Self { .init(code: "dialogNotPressed", message: message) }
    static func notOver(_ message: String) -> Self { .init(code: "dialogNotOver", message: message) }
}

/// Runs a step and answers the dialog that it opens. The two are done at the same time: the page stands still until the
/// dialog is answered, so the command of the step ends only after that.
struct StepDialogAnswer {
    let dialog: StepDialog
    let window: Int
    /// The place of the tab of the step in its window, which shows it.
    let tab: Int
    let redact: @Sendable (String) -> String
    var interval: Duration = .milliseconds(150)
    /// How long a dialog may still be seen after its button was pressed, and how long a look that says nothing is repeated
    /// before the step.
    var patience: Duration = .seconds(3)

    private enum Seen: Equatable { case nothing, notWhole, one(SafariBridge.BlockingDialog) }

    /// Throws when no look can help. The scan is confined to the window, so a dialog of another one does not count.
    private func look() throws -> Seen {
        let observation = SafariBridge.observeBlockingDialogs(windowIDs: [window])
        switch observation.scanResult {
        case .none: return .nothing
        case .one(let dialog) where observation.singleDialogWindowID == window: return .one(dialog)
        case .one, .inspectionIncomplete: return .notWhole
        case .many(let messages): throw several(messages)
        case .accessibilityDenied: throw Self.unavailable(.accessibilityRequired(flag: "a step with 'dialog'"))
        case .sessionLocked: throw Self.unavailable(.guiSessionLocked)
        case .sessionUnavailable: throw Self.unavailable(.guiSessionUnavailable)
        }
    }

    private static func unavailable(_ error: SafariBrowserError) -> StepDialogFault { .notPressed(error.localizedDescription) }
    private func several(_ messages: [String]) -> StepDialogFault {
        .notPressed("more than one dialog is open in the window of the step: \(messages.map(quoted).joined(separator: ", "))")
    }

    /// A step does not run when its dialog could not be answered, or when another one is there already.
    func prepare() async throws {
        let end = ContinuousClock.now + patience
        while true {
            try DaemonRequestContext.checkStillWanted()
            do {
                switch try look() {
                case .nothing:
                    let shown = await SafariBridge.readWindowAnchor(windowID: window)?.currentTabIndex
                    if shown == tab { return }
                    if shown != nil { throw StepDialogFault.notPressed("its window shows another tab by now") }
                    if ContinuousClock.now >= end { throw StepDialogFault.notPressed("Safari did not say which tab its window shows") }
                case .one(let other): throw StepDialogFault.notPressed("a dialog is open already: \(describe(other))")
                case .notWhole: if ContinuousClock.now >= end { throw StepDialogFault.notPressed("the window could not be looked at whole") }
                }
            } catch let fault as StepDialogFault { throw StepDialogFault.notPressed("the step was not run: \(fault.message)") }
            try await Task.sleep(for: interval)
        }
    }

    func run(_ step: @escaping @Sendable () async throws -> String) async throws -> String {
        try await prepare()
        try DaemonRequestContext.checkStillWanted()
        let end = Ended()
        // Not a child of this task: a step that waits for a dialog which nobody answers must not hold the run. When the run
        // ends without it, its process is ended, so that it does not begin to act on the page afterwards.
        let work = Task {
            end.begun = ContinuousClock.now
            do {
                try Task.checkCancellation()
                // Not through the daemon: it runs one script after the other, and would stand still with this one until the
                // dialog is answered, while the questions to Safari below wait behind it.
                end.value = .success(try await CommandDispatch.$avoidsDaemon.withValue(true) { try await step() })
            } catch { end.value = .failure(error) }
        }
        defer { work.cancel() }
        // A dialog that is there before the command runs is not that of the command.
        while end.begun == nil { try DaemonRequestContext.checkStillWanted(); try await Task.sleep(for: .milliseconds(1)) }
        let deadline = (end.begun ?? .now) + .milliseconds(dialog.within)
        // The first dialog that was seen, with the most that was seen of it. Only this one is pressed.
        var failedAt: ContinuousClock.Instant?, first: SafariBridge.BlockingDialog?
        while true {
            try DaemonRequestContext.checkStillWanted()
            // Both before the look: what it sees was there when the step had ended, and in time.
            let ended = end.value, now = ContinuousClock.now, late = now >= deadline
            let seen = try look()
            if case .failure(let error)? = ended {
                // Its command can have given up waiting for a page that stands still because of its dialog.
                let since = failedAt ?? now
                failedAt = since
                switch seen {
                case .nothing:
                    // The page of a tab that is not shown can still stand still because of its dialog.
                    let shown = await SafariBridge.readWindowAnchor(windowID: window)?.currentTabIndex
                    if shown == tab { throw error }
                    if shown != nil || now >= since + patience { throw StepDialogFault.notPressed("the step failed (\(redact(error.localizedDescription))), and its window is not known to show its tab any more; a dialog may be open in it") }
                case .one(let current): throw failed(error, with: current)
                case .notWhole:
                    if now >= since + patience { throw StepDialogFault.notPressed("the step failed (\(redact(error.localizedDescription))), and the window could not be looked at whole; a dialog may be open") }
                }
            } else if case .one(let current) = seen {
                // It can come up in parts, and lose some on its way out. What else is seen is another one.
                if let before = first, !isPart(before, of: current) {
                    if late || !isPart(current, of: before) { throw another(current) }
                } else {
                    first = current
                }
                if dialog.button(on: current) != nil {
                    let shown = late ? nil : await SafariBridge.readWindowAnchor(windowID: window)?.currentTabIndex
                    if let shown, shown != tab {
                        throw StepDialogFault.notPressed("the window of the step shows another tab by now; no button was pressed, and a dialog is open: \(describe(current))")
                    }
                    // Asked again: the dialog that is pressed has to be in time as well.
                    if ContinuousClock.now >= deadline { throw StepDialogFault.notPressed("the dialog could not be answered within \(dialog.within) ms after the step began, and is still open: \(describe(current))") }
                    // Not known which tab it shows: looked at again.
                    if shown != nil, let pressed = try press(end, seen: current) { return try await finish(end, after: pressed) }
                } else if late || !isUnfinished(current) {
                    throw another(current)
                }
            } else if case .failure? = end.value {
                // It failed during the look: the next one is after that.
            } else if seen == .nothing, let first {
                throw gone(first)
            } else if late {
                throw StepDialogFault.notPressed(seen == .notWhole
                    ? "the window could not be looked at whole for \(dialog.within) ms after the step began, so nothing was pressed; a dialog may be open"
                    : "no dialog came within \(dialog.within) ms after the step began"
                        + (end.value == nil ? "; its command had not ended and was stopped, and what it did by then is not known" : ""))
            }
            try await Task.sleep(for: interval)
        }
    }

    /// Whether a look can have come while the dialog was being put up. Only such a one is looked at again: one that has
    /// all its parts and is another ends the run, also when the right one would follow.
    private func isUnfinished(_ dialog: SafariBridge.BlockingDialog) -> Bool { !dialog.hasField && (dialog.parts.count < 2 || dialog.buttons.isEmpty) }

    private func failed(_ error: any Error, with current: SafariBridge.BlockingDialog) -> StepDialogFault {
        .notPressed("the step failed (\(redact(error.localizedDescription))), and a dialog is open: \(describe(current)); no button was pressed")
    }

    private func gone(_ dialog: SafariBridge.BlockingDialog) -> StepDialogFault {
        .notPressed("the dialog was gone before its button was pressed: \(describe(dialog))")
    }

    private func another(_ current: SafariBridge.BlockingDialog) -> StepDialogFault {
        .notPressed("the dialog is not the one of the script: \(describe(current)); no button was pressed, and the dialog is still open")
    }

    /// The dialog whose button was pressed; nil when it could not be read whole for it, or when the step has failed by then.
    /// It is read once more, and judged again, and a run that has ended by then presses nothing.
    private func press(_ end: Ended, seen: SafariBridge.BlockingDialog) throws -> SafariBridge.BlockingDialog? {
        var pressed: SafariBridge.BlockingDialog?, failure: (any Error)?
        let outcome = SafariBridge.pressDialogButton(expectedWindowID: window, windowIDs: [window]) { current in
            pressed = current
            if case .failure(let error)? = end.value { failure = error }
            return failure != nil || (try? DaemonRequestContext.checkStillWanted()) == nil || !Self.isSame(current, seen) ? nil : dialog.button(on: current).map { .at($0) }
        }
        let read = pressed.map { ": \(describe($0))" } ?? ""
        switch outcome {
        case .pressed: return pressed
        case .pressUnconfirmed(_, certainlyNotDelivered: false):
            throw StepDialogFault.notOver("Safari did not confirm that \(quoted(dialog.button)) was pressed; look at the page before you run it again\(read)")
        case .pressUnconfirmed, .indexOutOfRange: throw StepDialogFault.notPressed("Safari did not take the press of \(quoted(dialog.button)); the dialog is still open\(read)")
        case .inspectionIncomplete: return nil
        case .noDialogFound:
            // The next look sees that too, and has the error of the step then.
            if case .failure? = end.value { return nil }
            throw gone(seen)
        case .refused(let current):
            try DaemonRequestContext.checkStillWanted()
            if let failure { throw failed(failure, with: current) }
            if isPart(current, of: seen) { return nil }
            throw another(current)
        case .ambiguous(let messages): throw several(messages)
        case .accessibilityDenied: throw Self.unavailable(.accessibilityRequired(flag: "a step with 'dialog'"))
        case .sessionLocked: throw Self.unavailable(.guiSessionLocked)
        case .sessionUnavailable: throw Self.unavailable(.guiSessionUnavailable)
        }
    }

    /// Waits until the step has ended and a whole look after that sees no dialog. A second dialog is not answered, also when
    /// it says the same. How long the step takes is up to its command, which has a limit of its own.
    private func finish(_ end: Ended, after pressed: SafariBridge.BlockingDialog) async throws -> String {
        let latest = ContinuousClock.now + patience
        var gone = false, unread: ContinuousClock.Instant?
        while true {
            try DaemonRequestContext.checkStillWanted()
            let result = end.value, now = ContinuousClock.now
            let seen: Seen
            do { seen = try look() } catch let fault as StepDialogFault { throw StepDialogFault.notOver("the button was pressed, but \(fault.message)") }
            if seen != .notWhole { unread = nil }
            switch seen {
            case .nothing:
                if case .failure(let error)? = result, await SafariBridge.readWindowAnchor(windowID: window)?.currentTabIndex != tab {
                    throw StepDialogFault.notOver("the button was pressed, but the step failed (\(redact(error.localizedDescription))), and its window is not known to show its tab any more; a dialog may be open in it")
                }
                if let result { return try result.get() }
                gone = true
            case .one(let current):
                // On its way out it can still be seen, or a part of it.
                guard !gone, now < latest, isRest(current, of: pressed) else {
                    throw StepDialogFault.notOver("the button was pressed, but a dialog is open: \(describe(current))")
                }
            case .notWhole:
                let since = unread ?? now
                unread = since
                if now >= since + patience { throw StepDialogFault.notOver("the button was pressed, but the window could not be looked at whole afterwards; the dialog was: \(describe(pressed))") }
            }
            try await Task.sleep(for: interval)
        }
    }

    private static func isSame(_ one: SafariBridge.BlockingDialog, _ other: SafariBridge.BlockingDialog) -> Bool {
        one.hasField == other.hasField && one.parts.elementsEqual(other.parts) { $0.utf8.elementsEqual($1.utf8) }
            && one.buttons.elementsEqual(other.buttons) { $0.utf8.elementsEqual($1.utf8) }
    }

    /// Whether it is the first dialog, or not all of a dialog and nothing that the first one does not have.
    private func isRest(_ current: SafariBridge.BlockingDialog, of first: SafariBridge.BlockingDialog) -> Bool {
        // One button less can be another dialog.
        isPart(current, of: first) && (current.buttons.isEmpty || current.buttons.count == first.buttons.count)
    }

    /// Whether a look can have seen `some` while `all` was being put up or taken away: it is the same, or not all of a
    /// dialog, and has nothing that `all` does not have in the same order.
    private func isPart(_ some: SafariBridge.BlockingDialog, of all: SafariBridge.BlockingDialog) -> Bool {
        func isPart(_ some: [String], of all: [String]) -> Bool {
            var rest = all[...]
            return some.allSatisfy { text in
                guard let place = rest.firstIndex(where: { $0.utf8.elementsEqual(text.utf8) }) else { return false }
                rest = rest[(place + 1)...]
                return true
            }
        }
        return Self.isSame(some, all) || isUnfinished(some) && isPart(some.parts, of: all.parts) && isPart(some.buttons, of: all.buttons)
    }

    private func describe(_ dialog: SafariBridge.BlockingDialog) -> String {
        (dialog.parts.isEmpty ? [dialog.message] : dialog.parts).map(quoted).joined(separator: " ")
            + (dialog.hasField ? ", a text field" : "") + ", buttons " + dialog.buttons.map(quoted).joined(separator: ", ")
    }

    private func quoted(_ text: String) -> String { "\"" + TerminalText.escaped(redact(text), limit: 2000) + "\"" }

    private final class Ended: @unchecked Sendable {
        private let lock = NSLock()
        private var result: Result<String, any Error>?, start: ContinuousClock.Instant?
        var begun: ContinuousClock.Instant? {
            get { lock.withLock { start } }
            set { lock.withLock { start = newValue } }
        }
        var value: Result<String, any Error>? {
            get { lock.withLock { result } }
            set { lock.withLock { result = newValue } }
        }
    }
}

extension ScriptInterpreter {
    /// Runs the command of a step and answers its dialog. `target` is the target of the step.
    func dispatch(_ step: ScriptStep, args: [String], answering dialog: StepDialog, sharedTargetArgs: [String], store: VariableStore) async throws -> String {
        let meant: StepDialog
        do {
            meant = StepDialog(from: try await store.substitute(dialog.from), message: try await store.substitute(dialog.message),
                               button: try await store.substitute(dialog.button), within: dialog.within)
        } catch let error as ScriptDispatchError { throw StepDialogFault.notPressed("the step was not run: \(redact(error.message))") }
        if let problem = meant.problem { throw StepDialogFault.notPressed("the step was not run: 'dialog' \(problem)") }
        // Without the words of its target a command can be right that was not. A wrong one fails by itself, as it is written,
        // and opens no dialog, so none is answered.
        let command = try? SafariBrowser.parseAsRoot(CommandDispatch.invocation(cmd: step.cmd, args: args, sharedTargetArgs: sharedTargetArgs))
        // `--help` is a command of the parser, with this name.
        guard let command, type(of: command).configuration.commandName != "help" else {
            _ = try await dispatcher.dispatch(cmd: step.cmd, args: args, sharedTargetArgs: sharedTargetArgs)
            throw StepDialogFault.notPressed("the command only told about itself, so no dialog came")
        }
        let own = CommandDispatch.targetWords(cmd: step.cmd, args: args)
        let shown = try await shownTab(CommandDispatch.namesTarget(cmd: step.cmd, args: args) ? own : own + sharedTargetArgs)
        // The command gets this very tab. Looked up a second time, the front window could be another one by then.
        // As words of the step, where a secret among them is seen (`SecretStepDispatcher`); in front, because behind a `--`
        // they would be text.
        let words = shown.flags.map { flags in
            let rest = CommandDispatch.withoutTarget(cmd: step.cmd, args: args)
            return (cmd: rest.cmd, args: flags + rest.args)
        } ?? (cmd: step.cmd, args: args)
        let dispatcher = dispatcher
        return try await StepDialogAnswer(dialog: meant, window: shown.window, tab: shown.tab, redact: redact).run {
            try await dispatcher.dispatch(cmd: words.cmd, args: words.args, sharedTargetArgs: sharedTargetArgs)
        }
    }

    /// The tab of the step, with the flags that name it, nil when it keeps its own. Its window has to show it: the dialog of one that is not shown is not on the screen. Whatever
    /// goes wrong here ends the run, because it is not known where the dialog would come.
    private func shownTab(_ words: [String]) async throws -> (window: Int, tab: Int, flags: [String]?) {
        do {
            let target = try TargetOptions.parse(words)
            // By its own flags the command would not ask this any more (#494).
            try await BackgroundTabs.check(target, for: .changes)
            let windows = try await SafariBridge.listAllWindows()
            let found = try SafariBridge.resolveNativeTargetInWindows(target.resolve(), windows: windows, firstMatch: target.firstMatch, profile: target.resolveProfile())
            guard found.tabIndexInWindow == nil else {
                throw StepDialogFault.notPressed("its window shows another tab, and the dialog of a tab that is not shown cannot be answered")
            }
            guard let id = found.windowID, id > 0, let window = windows.first(where: { $0.windowID == id }), window.currentTabIndex > 0 else {
                throw StepDialogFault.notPressed("Safari gave no id for its window, or no tab that it shows")
            }
            // An address stays one: at that position there can be another page by then, and only the address says so.
            if target.hasURLFlag { return (id, window.currentTabIndex, nil) }
            let profile = target.profileFlag.map { ["--profile=" + $0] } ?? []
            return (id, window.currentTabIndex, ["--window-id", String(id), "--tab-in-window", String(window.currentTabIndex)] + profile)
        } catch let error as CancellationError {
            throw error
        } catch {
            throw StepDialogFault.notPressed("the step was not run: \((error as? StepDialogFault)?.message ?? redact(error.localizedDescription))")
        }
    }
}
