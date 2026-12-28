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
            guard let number = given.raw as? Int, (0...Self.longestWithin).contains(number) else {
                throw refuse("takes a whole number of milliseconds from 0 to \(Self.longestWithin) as 'within'")
            }
            within = number
        }
        self.init(from: from, message: message, button: button, within: within)
        // One with a reference is looked at when the reference has its value.
        if !texts.contains(where: VariableStore.containsReference), let problem { throw refuse(problem) }
    }

    var dictionary: [String: Any] { ["from": from, "message": message, "button": button, "within": within] }

    /// Why no dialog can be the one that is meant; nil when one can.
    var problem: String? {
        if from.range(of: #"\A[a-z][a-z0-9+.-]*://(\[[0-9a-f:.]+\]|[^\s/:?#@\[\]]+)(:[0-9]+)?\z"#, options: .regularExpression) == nil {
            return "takes scheme, host and, if it has one, port as 'from', such as https://forms.example, and nothing behind it"
        }
        if message.trimmingCharacters(in: .newlines).isEmpty { return "needs the text of the dialog as 'message'" }
        if button.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return "needs the title of the button as 'button'" }
        return nil
    }

    /// The button to press on `dialog`, by its place, or nil when it is not the dialog that is meant.
    func button(on dialog: SafariBridge.BlockingDialog) -> Int? {
        // The heading is Safari's and the text behind it is the page's. Joined they could not be told apart: a page can
        // write another address into its text, or put more in front of the sentence that the script has.
        guard dialog.parts.count == 2, names(dialog.parts[0]),
              Self.same(dialog.parts[1], message),
              case .found(let index) = DialogDismissCommand.selectButton(titled: button, from: dialog.buttons) else { return nil }
        return index
    }

    /// Whether the heading has the address, and not one that only begins or ends as it does.
    private func names(_ heading: String) -> Bool {
        let parts = heading.components(separatedBy: from)
        guard parts.count == 2, heading.components(separatedBy: "://").count == 2 else { return false }
        func continues(_ character: Unicode.Scalar?) -> Bool { character.map { CharacterSet.alphanumerics.contains($0) || ".-_@/%+".unicodeScalars.contains($0) } ?? false }
        // In front, a language without spaces can have a letter of its own.
        let front = parts[0].unicodeScalars.last.flatMap { $0.isASCII ? $0 : nil }
        let behind = parts[1].unicodeScalars
        if behind.first == ":", let next = behind.dropFirst().first, CharacterSet.decimalDigits.contains(next) { return false }
        return !continues(front) && !continues(behind.first)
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
        case .many: throw StepDialogFault.notPressed("more than one dialog is open in the window of the step")
        case .accessibilityDenied: throw StepDialogFault.notPressed(SafariBrowserError.accessibilityRequired(flag: "a step with 'dialog'").localizedDescription)
        case .sessionLocked: throw StepDialogFault.notPressed(SafariBrowserError.guiSessionLocked.localizedDescription)
        case .sessionUnavailable: throw StepDialogFault.notPressed(SafariBrowserError.guiSessionUnavailable.localizedDescription)
        }
    }

    /// A step does not run when its dialog could not be answered, or when another one is there already.
    func prepare() async throws {
        let end = ContinuousClock.now + patience
        while true {
            try DaemonRequestContext.checkStillWanted()
            do {
                switch try look() {
                case .nothing: return
                case .one(let other): throw StepDialogFault.notPressed("a dialog is open already: \(describe(other))")
                case .notWhole: if ContinuousClock.now >= end { throw StepDialogFault.notPressed("the window could not be looked at whole") }
                }
            } catch let fault as StepDialogFault { throw StepDialogFault.notPressed("the step was not run: \(fault.message)") }
            try await Task.sleep(for: interval)
        }
    }

    func run(_ step: @escaping @Sendable () async throws -> String) async throws -> String {
        try await prepare()
        let end = Ended()
        // Not a child of this task: a step that waits for a dialog which nobody answers must not hold the run.
        let work = Task {
            do { end.value = .success(try await step()) } catch { end.value = .failure(error) }
        }
        defer { work.cancel() }
        let deadline = ContinuousClock.now + .milliseconds(dialog.within)
        var other: SafariBridge.BlockingDialog?
        while true {
            try DaemonRequestContext.checkStillWanted()
            // A step that failed opens no dialog any more, or its command gave up waiting for the page.
            if case .failure(let error)? = end.value { throw error }
            let seen = try look()
            if case .one(let current) = seen {
                if dialog.button(on: current) != nil {
                    if try press() { return try await finish(end) }
                } else if other == current {
                    // Twice: the first look can come while the dialog is being put up.
                    throw StepDialogFault.notPressed("the dialog is not the one of the script: \(describe(current)); no button was pressed, and the dialog is still open")
                } else {
                    other = current
                }
            }
            if ContinuousClock.now >= deadline {
                throw StepDialogFault.notPressed(seen == .notWhole
                    ? "the window could not be looked at whole for \(dialog.within) ms after the step began, so nothing was pressed; a dialog may be open"
                    : "no dialog came within \(dialog.within) ms after the step began")
            }
            try await Task.sleep(for: interval)
        }
    }

    /// Whether the button was pressed. The dialog is read once more for it, and judged again.
    private func press() throws -> Bool {
        switch SafariBridge.pressDialogButton(expectedWindowID: window, windowIDs: [window], deciding: dialog.button(on:)) {
        case .pressed: return true
        case .pressUnconfirmed(_, certainlyNotDelivered: false):
            throw StepDialogFault.notOver("Safari did not confirm that \"\(dialog.button)\" was pressed; look at the page before you run it again")
        default: return false
        }
    }

    /// Waits for the step and for the dialog to be gone. A second dialog is not answered, also when it says the same.
    private func finish(_ end: Ended) async throws -> String {
        let latest = ContinuousClock.now + patience
        var gone = false
        while true {
            try DaemonRequestContext.checkStillWanted()
            let seen: Seen
            do { seen = try look() } catch let fault as StepDialogFault { throw StepDialogFault.notOver("the button was pressed, but \(fault.message)") }
            switch seen {
            case .nothing: gone = true
            case .one(let current) where gone || ContinuousClock.now >= latest:
                throw StepDialogFault.notOver("the button was pressed, but a dialog is open: \(describe(current))")
            case .one: break
            case .notWhole:
                if !gone, ContinuousClock.now >= latest { throw StepDialogFault.notOver("the button was pressed, but the window could not be looked at whole afterwards") }
            }
            if gone, let result = end.value { return try result.get() }
            try await Task.sleep(for: interval)
        }
    }

    private func describe(_ dialog: SafariBridge.BlockingDialog) -> String {
        func quoted(_ text: String) -> String { "\"" + TerminalText.escaped(redact(text), limit: 200) + "\"" }
        return (dialog.parts.isEmpty ? [dialog.message] : dialog.parts).map(quoted).joined(separator: " ")
            + ", buttons " + dialog.buttons.map(quoted).joined(separator: ", ")
    }

    private final class Ended: @unchecked Sendable {
        private let lock = NSLock()
        private var result: Result<String, any Error>?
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
        } catch let error as ScriptDispatchError { throw StepDialogFault.notPressed("the step was not run: \(error.message)") }
        if let problem = meant.problem { throw StepDialogFault.notPressed("the step was not run: 'dialog' \(problem)") }
        let own = CommandDispatch.targetWords(cmd: step.cmd, args: args)
        let window = try await Self.windowShowing(CommandDispatch.namesTarget(cmd: step.cmd, args: args) ? own : own + sharedTargetArgs)
        let dispatcher = dispatcher
        return try await StepDialogAnswer(dialog: meant, window: window, redact: redact).run {
            try await dispatcher.dispatch(cmd: step.cmd, args: args, sharedTargetArgs: sharedTargetArgs)
        }
    }

    /// The window that shows the tab of the step: the dialog of a tab that no window shows is not on the screen.
    private static func windowShowing(_ words: [String]) async throws -> Int {
        let target = try TargetOptions.parse(words)
        try await WindowChoice.check(target)
        let found = try await SafariBridge.resolveNativeTarget(
            from: target.resolve(), firstMatch: target.firstMatch, warnWriter: nil, profile: target.resolveProfile(), probeDialog: false)
        guard found.tabIndexInWindow == nil else {
            throw StepDialogFault.notPressed("the step was not run: its window shows another tab, and the dialog of a tab that is not shown cannot be answered")
        }
        guard let id = found.windowID, id > 0 else { throw StepDialogFault.notPressed("the step was not run: Safari gave no id for its window") }
        return id
    }
}
