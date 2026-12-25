import Foundation

/// The secret values of one run (#493), as they can appear in a text: as they are, and as a
/// string of JavaScript or of JSON.
struct ScriptSecrets: Sendable {
    static let mark = "(secret)"
    private let forms: [String]

    init(_ values: [String]) {
        // The steps write a slash of a string as `\/`, `JSON.stringify` of a page does not. Twice: a page can answer with
        // the JSON of a text that has JSON in it.
        var forms = Set(values)
        for _ in 0..<2 { forms.formUnion(forms.flatMap { [Self.literal($0, []), Self.literal($0, .withoutEscapingSlashes)] }) }
        // The longest first: one secret can be a part of another.
        self.forms = forms.filter { !$0.isEmpty }.sorted { $0.count > $1.count }
    }

    private static func literal(_ value: String, _ options: JSONEncoder.OutputFormatting) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = options
        return (try? encoder.encode(value)).map { String(String(decoding: $0, as: UTF8.self).dropFirst().dropLast()) } ?? value
    }

    func isIn(_ text: String) -> Bool { forms.contains { text.range(of: $0, options: .literal) != nil } }

    /// Writes what the process of a step wrote to its stderr.
    func writer(to sink: @escaping @Sendable (String) -> Void = { FileHandle.standardError.write(Data($0.utf8)) }) -> @Sendable (String) -> Void {
        { sink(redacted($0)) }
    }

    func redacted(_ text: String) -> String {
        forms.reduce(text) { $0.replacingOccurrences(of: $1, with: Self.mark, options: .literal) }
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
/// therefore gets such a script on its standard input. The daemon does not get it either; it writes requests to its log.
/// The target of the whole script is not looked at: it is in the arguments of this process already.
struct SecretStepDispatcher: StepDispatcher {
    let secrets: ScriptSecrets
    var processes = ScriptProcesses()
    var note: ScriptProcesses.Note = { FileHandle.standardError.write(Data($0.utf8)) }
    let environment: [String: String]
    private let here = InProcessStepDispatcher(tellsOfSeveralMatches: true)

    init(secrets: ScriptSecrets, processes: ScriptProcesses = ScriptProcesses(), note: ScriptProcesses.Note? = nil,
         environment: [String: String] = ProcessInfo.processInfo.environment) {
        self.secrets = secrets
        self.processes = processes
        self.environment = environment
        if let note { self.note = note }
    }

    /// Whether a step can run in this process, whatever its values will be.
    static func canRunHere(cmd: String, args: [String]) -> Bool {
        let step = parts(cmd: cmd, args: args)
        return InProcessStepDispatcher.runsInProcess(cmd: step.cmd, args: step.args, text: step.text)
    }

    /// A step with what is behind its `--` apart. No parser reads it here, so it is text whatever it begins with.
    private static func parts(cmd: String, args: [String]) -> (cmd: String, args: [String], text: [String]) {
        let words = cmd.split(separator: " ").map(String.init)
        if let end = words.firstIndex(of: "--") { return (words[..<end].joined(separator: " "), [], words[(end + 1)...] + args) }
        guard let end = args.firstIndex(of: "--") else { return (cmd, args, []) }
        return (cmd, Array(args[..<end]), Array(args[(end + 1)...]))
    }

    func dispatch(cmd: String, args: [String], sharedTargetArgs: [String]) async throws -> String {
        let write = secrets.writer(to: note)
        guard ([cmd] + args).contains(where: secrets.isIn) else {
            // Its page can still answer with a secret.
            return try await CommandDispatch.dispatch(cmd: cmd, args: args, sharedTargetArgs: sharedTargetArgs) { try await processes.step($0, $1, write) }
        }
        let step = Self.parts(cmd: cmd, args: args)
        guard InProcessStepDispatcher.runsInProcess(cmd: step.cmd, args: step.args, text: step.text) else { throw ScriptDispatchError.secretInAnArgument(cmd) }
        let context = DaemonRequestContext(environment: environment), osascript = processes.osascript
        // What the step has to say comes when it is over, as from a process of its own.
        defer { context.diagnostics.forEach(write) }
        let value = try await CommandPacing(environment: environment).perform {
            try await DaemonRequestContext.$appleScriptRunner.withValue({ try await osascript(["-"], $0) }) {
                try await DaemonRequestContext.$appleScriptSourceFormRunner.withValue({ try await osascript(["-s", "s", "-"], $0) }) {
                    try await DaemonRequestContext.$current.withValue(context) {
                        guard step.cmd == "js" else {
                            return try await here.dispatch(cmd: step.cmd, args: step.args, text: step.text, sharedTargetArgs: sharedTargetArgs)
                        }
                        // The command itself: it says when the code threw or did not parse, which a bare `do JavaScript` swallows.
                        let own = InProcessStepDispatcher.extractTargetArgs(step.args), code = (InProcessStepDispatcher.stripTargetFlags(step.args) + step.text)[0]
                        let command = try JSCommand.parse((own.isEmpty ? sharedTargetArgs : own) + ["--", code])
                        return try await JSCommand.$note.withValue({ context.emit($0) }) { try await command.value(of: code) } ?? ""
                    }
                }
            }
        }
        return value.trimmingCharacters(in: .newlines)   // as from a process of its own
    }
}

extension SafariBridge {
    /// Runs a script that `osascript` reads from its standard input (`-`), so that nothing of it is in an argument of a
    /// process or in the message of a timeout (#493).
    static func osascript(_ arguments: [String], input: String, timeout: TimeInterval = defaultProcessTimeout) async throws -> String {
        try await runProcessWithTimeout("/usr/bin/osascript", arguments, timeout: timeout, input: Data(input.utf8))
    }
}
