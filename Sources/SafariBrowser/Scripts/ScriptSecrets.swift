import Foundation

/// The secret values of one run (#493), as they can appear in a text: as they are, as a step or a page gives them back,
/// and each of these as a string of JavaScript or of JSON. A form that a page makes itself, such as `%20` for a space, is
/// not known here.
struct ScriptSecrets: Sendable {
    static let mark = "(secret)"
    private let forms: [String]
    /// The same, the text of a dialog, which is shown on one line with one space for each run of them, the text of an element
    /// in a listing, where a tab or a no-break space is such a space as well (#669), and a word in the
    /// single quotes of the shell, as `find` quotes what it searched for (#570). All of them also with escapes in the place of
    /// control characters, as an error shows a text of a page (#581). They are taken out of what is written, and make no word
    /// of a step a secret: `a b` is not the secret `a  b`.
    private let shown: [String]
    /// The parameters that the values belong to, where there are some.
    private let named: [String: String]

    init(_ given: NamedScript.Values) { self.init(given.secrets, named: given.values.filter { given.secretNames.contains($0.key) }) }

    init(_ values: [String], named: [String: String] = [:]) {
        self.named = named
        // Remove only byte-identical duplicates before expanding spellings.
        // Do not collapse canonically equivalent Unicode or different contexts.
        let given = Self.longestFirst(values.flatMap(Self.asGivenBack))
        forms = Self.written(given)
        let all = Self.written(Self.longestFirst(given + given.map(BlockingDialogWarning.oneLine) + given.map(Self.folded)))
        let written = Self.longestFirst(all + all.map(\.escapedForSingleQuotes))
        let texts = Self.longestFirst(written + written.map(BlockingDialogWarning.oneLine) + written.map(Self.folded))
        let escaped = texts.map(TerminalText.visible) + texts.map(UploadFrame.oneLine) + texts.map { TerminalText.escaped($0) }
        // The message of a step loses the spaces at its ends after that.
        shown = Self.longestFirst(texts + escaped + escaped.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) })
    }

    /// The steps write a slash of a string as `\/`, `JSON.stringify` of a page does not. Twice: a page can answer with the
    /// JSON of a text that has JSON in it.
    private static func written(_ values: [String]) -> [String] {
        var forms = values
        for _ in 0..<2 { forms = longestFirst(forms + forms.flatMap { [literal($0, []), literal($0, .withoutEscapingSlashes)] }) }
        return forms
    }

    /// Each once, and the longest first: one secret can be a part of another. Two that Swift takes for equal, such as an
    /// accented letter and a letter with an accent behind it, are not the same bytes and both stay.
    private static func longestFirst(_ forms: [String]) -> [String] {
        var seen = Set<[UInt8]>()
        return forms.filter { !$0.isEmpty && seen.insert(Array($0.utf8)).inserted }.sorted { $0.utf16.count > $1.utf16.count }
    }

    /// The value of a step has no line breaks at its ends, and the message of one no spaces either. An input of a page takes
    /// line breaks out, and a text area makes each of them `\n`. A variable that was read from a file often ends with one.
    private static func asGivenBack(_ value: String) -> [String] {
        let area = value.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        return [value, area].flatMap { [$0, $0.trimmingCharacters(in: .newlines), $0.trimmingCharacters(in: .whitespacesAndNewlines)] }
            + [area.replacingOccurrences(of: "\n", with: "")]
    }

    /// As `trim()` and `/\s+/g` of JavaScript leave a text, with which `snapshot` folds the text of an element (#669).
    static func folded(_ value: String) -> String {
        value.unicodeScalars.split { scalar in
            switch scalar.value {
            case 0x09...0x0D, 0x20, 0xA0, 0x1680, 0x2000...0x200A, 0x2028, 0x2029, 0x202F, 0x205F, 0x3000, 0xFEFF: true
            default: false
            }
        }.map { String(String.UnicodeScalarView($0)) }.joined(separator: " ")
    }

    private static func literal(_ value: String, _ options: JSONEncoder.OutputFormatting) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = options
        return (try? encoder.encode(value)).map { String(decoding: $0.dropFirst().dropLast(), as: UTF8.self) } ?? value
    }

    var isEmpty: Bool { forms.isEmpty }

    /// Whose value is in the words of a step that cannot take one, for its error; "" when none is. A script can have it in its
    /// own words, where nobody would look for a secret (#570). A name can have the value in it as well: whoever shows the error takes the values out of it.
    func whose(_ words: [String], in place: String) -> String {
        let names = named.filter { parameter in words.contains(where: ScriptSecrets([parameter.value]).isShownIn) }.keys.sorted()
        return names.isEmpty ? "" : ". \(place) contain the value of \(names.map { "`\($0)`" }.joined(separator: " and "))"
    }

    func isIn(_ text: String) -> Bool { forms.contains { text.range(of: $0, options: .literal) != nil } }

    /// For the words of a step with the captured values in them. A script can capture a listing, and that shows the control
    /// characters of a label as escapes (#664).
    func isShownIn(_ text: String) -> Bool { isIn(text) || forms.contains { text.range(of: TerminalText.visible($0), options: .literal) != nil } }

    /// Writes what the process of a step wrote to its stderr.
    func writer(to sink: @escaping @Sendable (String) -> Void = { FileHandle.standardError.write(Data($0.utf8)) }) -> @Sendable (String) -> Void {
        { sink(redacted($0)) }
    }

    func redacted(_ text: String) -> String { replaced(text) { _ in Self.mark } }

    /// All places are looked for in the text as it is, and those that overlap are one: when one form was taken out after the
    /// other, the first could take the beginning of the next, and the rest of that one stayed (#581).
    private func replaced(_ text: String, with mark: (ArraySlice<UInt8>) -> String) -> String {
        guard !shown.isEmpty else { return text }
        let bytes = Array(text.utf8)
        // For each place the length of the longest form that begins there. A list of the places can be far longer than the text.
        var lengths: [UInt32] = []
        bytes.withUnsafeBytes { whole in
            guard let start = whole.baseAddress else { return }
            for form in shown {
                let form = Array(form.utf8)
                var at = 0
                while at < whole.count, let found = memmem(start + at, whole.count - at, form, form.count) {
                    if lengths.isEmpty { lengths = .init(repeating: 0, count: whole.count) }
                    let first = UnsafeRawPointer(found) - start
                    lengths[first] = max(lengths[first], UInt32(clamping: form.count))
                    at = first + 1
                }
            }
        }
        guard !lengths.isEmpty else { return text }
        var out: [UInt8] = [], at = 0
        while at < bytes.count {
            guard lengths[at] > 0 else { out.append(bytes[at]); at += 1; continue }
            let first = at
            var end = at
            repeat { end = max(end, at + Int(lengths[at])); at += 1 } while at < end
            out += Array(mark(bytes[first..<end]).utf8)
        }
        return String(decoding: out, as: UTF8.self)
    }

    /// An address is shown up to its first `?` or `#`. When that is in a secret, the text without the secret has to have it
    /// still, or what stands behind it would be shown.
    func redactedInAddress(_ address: String) -> String {
        replaced(address) { secret in Self.mark + (secret.first { $0 == UInt8(ascii: "?") || $0 == UInt8(ascii: "#") }.map { String(UnicodeScalar($0)) } ?? "") }
    }

    func redacted(_ results: [StepResult]) -> [StepResult] {
        results.map { result in
            switch result.status {
            case .ok: return .ok(step: result.step, value: redacted(result.value ?? ""), varName: result.varName)
            case .skipped: return result
            case .error: return .error(step: result.step, code: result.errorCode ?? "", message: redacted(result.errorMessage ?? ""))
            }
        }
    }
}

/// The two places where `script run` starts a process: the command of a step, and `osascript` for a step with a secret.
struct ScriptProcesses: Sendable {
    typealias Note = @Sendable (String) -> Void
    var step: @Sendable (_ executable: String, _ arguments: [String], _ note: @escaping Note) async throws -> String = {
        try await CommandDispatch.runSubprocess(executable: $0, arguments: $1, stderrWriter: $2)
    }
    var osascript: @Sendable (_ arguments: [String], _ input: String) async throws -> String = { try await SafariBridge.osascript($0, input: $1) }
}

/// Runs the steps that have a secret in their arguments in this process, and the others as `exec` does (#493). Every
/// process shows its arguments to all others, so a secret must not become one: not of a child, not of `osascript`, which
/// therefore gets such a script on its standard input. No step of a run with a secret goes to the daemon: it writes
/// requests and results to its log, and the page can answer any step with the secret.
/// The target of the whole script is not looked at: it is in the arguments of this process already.
struct SecretStepDispatcher: StepDispatcher {
    let secrets: ScriptSecrets
    var processes = ScriptProcesses()
    var note: ScriptProcesses.Note = { FileHandle.standardError.write(Data($0.utf8)) }
    let environment: [String: String]

    init(secrets: ScriptSecrets, processes: ScriptProcesses = ScriptProcesses(), note: ScriptProcesses.Note? = nil,
         environment: [String: String] = ProcessInfo.processInfo.environment) {
        self.secrets = secrets
        self.processes = processes
        self.environment = environment
        if let note { self.note = note }
    }

    /// Why a step cannot take a secret, whatever the value is. Nil when it can: then it runs in this process.
    static func obstacle(cmd: String, args: [String]) -> String? {
        func runsHere(_ words: [String]) -> Bool {
            let step = parts(cmd: words.first ?? "", args: Array(words.dropFirst()))
            return InProcessStepDispatcher.runsInProcess(cmd: step.cmd, args: step.args, text: step.text)
        }
        let words = cmd.split(separator: " ").map(String.init) + args, others = words.filter { $0 != "--first-match" }
        if runsHere(words) { return nil }
        return others.count < words.count && runsHere(others)
            ? "this step cannot take a secret with --first-match and no target flag of its own; leave --first-match out, or give the step a target flag beside it"
            : "`\(cmd)` cannot take a secret, because it runs in a process of its own and its arguments are visible there"
    }

    /// A step as its command reads it. The words of `cmd` and of `args` are one command line: a subcommand can be in either
    /// (`storage local` and `set`), and `--url=x` is `--url x`. What is behind the `--` is apart: no parser reads it here, so
    /// it is text whatever it begins with.
    private static func parts(cmd: String, args: [String]) -> (cmd: String, args: [String], text: [String]) {
        let words = cmd.split(separator: " ").map(String.init) + args, end = words.firstIndex(of: "--") ?? words.endIndex
        let front = words[..<end].flatMap { word -> [String] in
            let pair = word.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
            return pair.count == 2 && TargetOptions.targetFlagNames.contains(pair[0]) && !pair[1].hasPrefix("-") ? pair : [word]
        }
        let size = (1...3).last { InProcessStepDispatcher.supportedCommands.contains(front.prefix($0).joined(separator: " ")) } ?? 1
        return (front.prefix(size).joined(separator: " "), Array(front.dropFirst(size)), Array(words[end...].dropFirst()))
    }

    func dispatch(cmd: String, args: [String], sharedTargetArgs: [String]) async throws -> String {
        let write = secrets.writer(to: note)
        guard ([cmd] + args).contains(where: secrets.isShownIn) else {
            // Its page can still answer with a secret.
            return try await CommandDispatch.$avoidsDaemon.withValue(!secrets.isEmpty) {
                try await CommandDispatch.dispatch(cmd: cmd, args: args, sharedTargetArgs: sharedTargetArgs) { try await processes.step($0, $1, write) }
            }
        }
        if let why = Self.obstacle(cmd: cmd, args: args) { throw ScriptDispatchError.secretInAnArgument(why + secrets.whose([cmd] + args, in: "The words of the step, with the captured values put in,")) }
        let step = Self.parts(cmd: cmd, args: args)
        // A new one for each step, as each has a process of its own otherwise: it looks for its tab and says what it finds.
        let here = InProcessStepDispatcher(tellsOfSeveralMatches: true)
        let context = DaemonRequestContext(environment: environment), osascript = processes.osascript
        // What the step has to say comes when it is over, as from a process of its own.
        defer { context.diagnostics.forEach(write) }
        let value = try await CommandPacing(environment: environment.merging(CommandPacing.variables) { $1 }).perform {
            try await DaemonRequestContext.$appleScriptRunner.withValue({ try await osascript(["-"], $0) }) {
                try await DaemonRequestContext.$appleScriptSourceFormRunner.withValue({ try await osascript(SafariBridge.sourceFormOsascriptArguments, $0) }) {
                    try await DaemonRequestContext.$current.withValue(context) {
                        try await here.dispatch(cmd: step.cmd, args: step.args, text: step.text, sharedTargetArgs: sharedTargetArgs)
                    }
                }
            }
        }
        return value.trimmingCharacters(in: .newlines)   // as from a process of its own
    }
}

extension SafariBridge {
    /// Runs a script that `osascript` reads from its standard input (`-`), so that nothing of it is in an argument of a
    /// process, which the other programs of the person can read (#493, #590). An address can have a token in it. It ends when the caller of `runAppleScript` wants the script to end.
    static func osascript(
        _ arguments: [String], input: String, timeout: TimeInterval? = nil, stderrWriter: (@Sendable (String) -> Void)? = nil
    ) async throws -> String {
        // As for an argument: what comes after a NUL may not arrive.
        guard !input.utf8.contains(0) else { throw SafariBrowserError.appleScriptFailed("The script has a NUL character in it, so it was not run") }
        return try await runProcessWithTimeout("/usr/bin/osascript", arguments, timeout: timeout ?? scriptTimeLimit ?? defaultProcessTimeout,
                                        stderrWriter: stderrWriter, input: Data(input.utf8))
    }
}
