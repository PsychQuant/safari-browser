import Foundation

/// The secret values of one run (#493), as they can appear in a text: as they are, and as a string of JavaScript.
struct ScriptSecrets: Sendable {
    static let mark = "(secret)"
    private let forms: [String]

    init(_ values: [String]) {
        let literals = values.compactMap { value in (try? JSONEncoder().encode(value)).map { String(String(decoding: $0, as: UTF8.self).dropFirst().dropLast()) } }
        // The longest first: one secret can be a part of another.
        forms = Set(values + literals).filter { !$0.isEmpty }.sorted { $0.count > $1.count }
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

/// Runs the steps that have a secret in their arguments in this process, and the others as `exec` does (#493). Every
/// process shows its arguments to all others, so a secret must not become one: not of a child, not of `osascript`, which
/// therefore gets such a script on its standard input. The daemon does not get it either; it writes requests to its log.
struct SecretStepDispatcher: StepDispatcher {
    /// A step without a secret in its arguments. Its page can still answer with one.
    private struct Child: StepDispatcher {
        let secrets: ScriptSecrets
        func dispatch(cmd: String, args: [String], sharedTargetArgs: [String]) async throws -> String {
            try await CommandDispatch.dispatch(cmd: cmd, args: args, sharedTargetArgs: sharedTargetArgs) {
                try await CommandDispatch.runSubprocess(executable: $0, arguments: $1, stderrWriter: secrets.writer())
            }
        }
    }

    let secrets: ScriptSecrets
    private let others: any StepDispatcher
    /// Runs an AppleScript; true for one whose result is read in source form.
    private let run: @Sendable (String, Bool) async throws -> String
    private let here = InProcessStepDispatcher()

    init(secrets: ScriptSecrets, others: (any StepDispatcher)? = nil,
         run: @escaping @Sendable (String, Bool) async throws -> String = { try await SafariBridge.runOnStandardInput($0, sourceForm: $1) }) {
        self.secrets = secrets
        self.others = others ?? Child(secrets: secrets)
        self.run = run
    }

    /// Whether a step can run in this process, whatever its values will be.
    static func canRunHere(_ step: ScriptStep) -> Bool { InProcessStepDispatcher.runsInProcess(cmd: step.cmd, args: step.args) }

    func dispatch(cmd: String, args: [String], sharedTargetArgs: [String]) async throws -> String {
        guard ([cmd] + args + sharedTargetArgs).contains(where: secrets.isIn) else {
            return try await others.dispatch(cmd: cmd, args: args, sharedTargetArgs: sharedTargetArgs)
        }
        guard InProcessStepDispatcher.runsInProcess(cmd: cmd, args: args) else { throw ScriptDispatchError.secretInAnArgument(cmd) }
        let run = run
        return try await CommandPacing(environment: ProcessInfo.processInfo.environment).perform {
            try await DaemonRequestContext.$appleScriptRunner.withValue({ try await run($0, false) }) {
                try await DaemonRequestContext.$appleScriptSourceFormRunner.withValue({ try await run($0, true) }) {
                    try await here.dispatch(cmd: cmd, args: args, sharedTargetArgs: sharedTargetArgs)
                }
            }
        }
    }
}

extension SafariBridge {
    /// Runs a script that `osascript` reads from its standard input, so that nothing of it is in an argument of a process
    /// or in the message of a timeout (#493).
    static func runOnStandardInput(_ script: String, sourceForm: Bool, timeout: TimeInterval = defaultProcessTimeout) async throws -> String {
        try await runProcessWithTimeout("/usr/bin/osascript", sourceForm ? ["-s", "s", "-"] : ["-"], timeout: timeout, input: Data(script.utf8))
    }
}
