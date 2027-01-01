import ArgumentParser
import Foundation

/// Subprocess-based step dispatcher (v1 default). Spawns the same
/// `safari-browser` binary as a subprocess per step. Subprocess routing
/// inherits the daemon opt-in automatically (the child binary calls
/// `runViaRouter` at the bridge layer), so when the caller is in daemon
/// mode each step still rides the warm daemon at ~50ms per call.
///
/// Section 10 v2 of `script-exec-command` introduces `InProcessStepDispatcher`
/// that runs INSIDE the daemon, eliminating per-step subprocess spawn cost
/// for the supported commands. This enum keeps the v1 path available for
/// stateless invocations and as a fallback when the daemon path is
/// unavailable.
enum CommandDispatch {
    /// Phase 1 commands per Requirement: Phase 1 command coverage.
    static let phase1Commands: Set<String> = [
        "click", "fill", "type", "press",
        "js", "documents", "wait", "snapshot",
        // Multi-word commands handled via prefix match below
        "get", "storage",
    ]

    /// Commands explicitly outside Phase 1 — `unsupportedInExec`.
    static let unsupportedCommands: Set<String> = [
        "screenshot", "pdf", "upload",
    ]

    /// Dispatches one step. Returns the step's stdout result on success.
    /// Throws `ScriptDispatchError.unsupportedInExec` when the command is
    /// outside the Phase 1 set, or rethrows the underlying subprocess
    /// error (`failure(saying:)`) so the calling step records
    /// it correctly.
    static func dispatch(
        cmd: String,
        args: [String],
        sharedTargetArgs: [String],
        runner: (_ executable: String, _ arguments: [String]) async throws -> String = { try await runSubprocess(executable: $0, arguments: $1) }
    ) async throws -> String {
        let cmdParts = cmd.split(separator: " ").map(String.init)
        let head = cmdParts.first ?? ""

        if unsupportedCommands.contains(head) {
            throw ScriptDispatchError.unsupportedInExec(cmd)
        }
        if !phase1Commands.contains(head) {
            throw ScriptDispatchError.unsupportedInExec(cmd)
        }

        let invocation = invocation(cmd: cmd, args: args, sharedTargetArgs: sharedTargetArgs)
        // The file that runs, not the name it was called by: called through PATH, that name would be looked up in the
        // current directory (#289).
        return try await runner(MCPWorkerContext.executableURL().path, invocation)
    }

    /// The argument list of the child that runs one step. Pure, so the shape is testable.
    ///
    /// A step without a target flag of its own gets the exec-level target flags. A
    /// `documents` step is asked for `--json` (#220): exec's own results are JSON, the
    /// in-process dispatcher has always answered `documents` with the same JSON rows
    /// (`[]` when there are none), and the CLI's default text listing made the same
    /// script return a different shape depending on which path ran it.
    static func invocation(cmd: String, args: [String], sharedTargetArgs: [String]) -> [String] {
        let cmdParts = cmd.split(separator: " ").map(String.init)
        let targetArgs = namesTarget(cmd: cmd, args: args) ? [] : sharedTargetArgs
        var stepArgs = args
        if cmdParts == ["documents"], !stepArgs.contains("--json") { stepArgs.append("--json") }
        // After `--` everything is text, so the target goes in front of it (#492).
        let words = cmdParts + stepArgs, end = words.firstIndex(of: "--") ?? words.endIndex
        return words[..<end] + targetArgs + words[end...]
    }

    /// Whether a step has a target flag of its own, written as `--url x` or `--url=x`, in `args` or in `cmd`. After
    /// `--` everything is text: a text that is spelled like a flag does not take the script's target away (#500).
    static func namesTarget(cmd: String, args: [String]) -> Bool {
        (cmd.split(separator: " ").map(String.init) + args).prefix { $0 != "--" }.contains { word in
            TargetOptions.targetFlagNames.contains(String(word.prefix { $0 != "=" }))
        }
    }

    /// The target flags of a step with their values and `--first-match`, each as a word of its own, for another command
    /// that is about the same tab (#493).
    static func targetWords(cmd: String, args: [String]) -> [String] {
        targetSplit((cmd.split(separator: " ").map(String.init) + args)).target
    }

    /// The step without the words that `targetWords` gives.
    static func withoutTarget(cmd: String, args: [String]) -> (cmd: String, args: [String]) {
        // Together, because the value of a flag that ends `cmd` is the first of `args`.
        let words = targetSplit(cmd.split(separator: " ").map(String.init) + args).rest
        return (words.first ?? "", Array(words.dropFirst()))
    }

    private static func targetSplit(_ all: [String]) -> (target: [String], rest: [String]) {
        let words = Array(all.prefix { $0 != "--" })
        var found: [String] = [], rest: [String] = [], index = 0
        while index < words.count {
            let word = words[index], parts = word.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
            if word == "--first-match" {
                found.append(word)
            } else if TargetOptions.targetFlagNames.contains(parts[0]) {
                if parts.count == 2 {
                    found += parts[1].hasPrefix("-") ? [word] : parts
                } else {
                    found += words[index...].prefix(2)
                    index += 1
                }
            } else {
                rest.append(word)
            }
            index += 1
        }
        return (found, rest + all.dropFirst(words.count))
    }

    /// Whether the words of a step begin with a command that a script can use, down to its subcommand (`storage local
    /// get`). A word of `args` that is a reference is not known before the run (#493); `cmd` has none.
    static func isCommand(cmd: String, args: [String]) -> Bool {
        var words = (cmd.split(separator: " ").map(String.init) + args)[...]
        guard let head = words.first, phase1Commands.contains(head) else { return false }
        var command: any ParsableCommand.Type = SafariBrowser.self
        while !command.configuration.subcommands.isEmpty {
            guard let word = words.popFirst() else { return false }
            if VariableStore.containsReference(word) { return true }
            guard let next = command.configuration.subcommands.first(where: { $0._commandName == word }) else { return false }
            command = next
        }
        return true
    }

    /// Whether the commands that are started here keep away from the daemon, which writes requests and results to its log.
    @TaskLocal static var avoidsDaemon = false

    /// Executes the running `safari-browser` binary with the given
    /// arguments. Drains both pipes concurrently and relays stderr on either
    /// success or failure. Non-zero exit raises an error that
    /// the step loop translates into a `StepResult.error`.
    static func runSubprocess(
        executable: String, arguments: [String],
        stderrWriter: @escaping @Sendable (String) -> Void = {
            FileHandle.standardError.write(Data($0.utf8))
        }
    ) async throws -> String {
        // What the run says of the pacing (#289) and of the profile (#554), and that this command keeps away from the daemon (#493).
        let own = CommandPacing.variables.merging(PreferredProfile.variables) { $1 }.merging(avoidsDaemon ? [MCPWorkerContext.directKey: "1"] : [:]) { $1 }
        let process = MCPCommandProcess(), start = Start()
        // Nobody waits for the command of a cancelled step, and it must not go on with the page (#493).
        return try await withTaskCancellationHandler { try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                process.executableURL = URL(fileURLWithPath: executable)
                process.arguments = arguments
                if !own.isEmpty { process.environment = ProcessInfo.processInfo.environment.merging(own) { $1 } }
                let stdoutPipe = Pipe()
                let stderrPipe = Pipe()
                process.standardOutput = stdoutPipe
                process.standardError = stderrPipe
                do {
                    try start.run(process)
                    let output = PipeData()
                    let errors = PipeData()
                    let readers = DispatchGroup()
                    readers.enter()
                    DispatchQueue.global(qos: .userInitiated).async {
                        output.set(stdoutPipe.fileHandleForReading.readDataToEndOfFile())
                        readers.leave()
                    }
                    readers.enter()
                    DispatchQueue.global(qos: .userInitiated).async {
                        errors.set(stderrPipe.fileHandleForReading.readDataToEndOfFile())
                        readers.leave()
                    }
                    process.waitUntilExit()
                    readers.wait()
                    let stdoutText = String(decoding: output.value, as: UTF8.self)
                    let stderrText = String(decoding: errors.value, as: UTF8.self)
                    if !stderrText.isEmpty { stderrWriter(stderrText) }
                    if process.terminationStatus != 0 {
                        let errorText = PerformanceTrace.isEnabled(ProcessInfo.processInfo.environment)
                            ? PerformanceTrace.removingOwnSummaryLines(from: stderrText, processID: process.processIdentifier)
                            : stderrText
                        // What it printed can be text of a page, so it is said as it is.
                        if errorText.isEmpty { throw SafariBrowserError.appleScriptFailed(stdoutText.trimmingCharacters(in: .whitespacesAndNewlines)) }
                        throw failure(saying: withoutLeadingNotes(errorText).trimmingCharacters(in: .whitespacesAndNewlines))
                    }
                    continuation.resume(returning: stdoutText.trimmingCharacters(in: .newlines))
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        } } onCancel: { start.stop(process) }
    }

    /// Starts a process, unless it was stopped before.
    private final class Start: @unchecked Sendable {
        private let lock = NSLock()
        private var isStopped = false

        func run(_ process: MCPCommandProcess) throws {
            try lock.withLock {
                if isStopped { throw CancellationError() }
                try process.run()
            }
        }

        func stop(_ process: MCPCommandProcess) {
            lock.withLock {
                isStopped = true
                process.terminate()
            }
        }
    }

    /// What the message of a failed step is made of: not what the command said on the way to its error (#377, #379),
    /// the lines that this program itself begins with `note: ` or `[daemon fallback: `. Only at the front, because
    /// behind the first line of an error the text can be that of a page. They stay on stderr.
    static func withoutLeadingNotes(_ text: String) -> String {
        var rest = text[...]
        while rest.hasPrefix("note: ") || rest.hasPrefix("[daemon fallback: ") {
            guard let end = rest.firstIndex(of: "\n") else { return text }
            rest = rest[rest.index(after: end)...]
        }
        return rest.allSatisfy(\.isWhitespace) ? text : String(rest)
    }

    /// The command writes `Error: ` and what it says of the error. For an error that the daemon can have as well, that is
    /// what the daemon says of it (#244).
    private static func failure(saying text: String) -> SafariBrowserError {
        let mark = "Error: "
        return text.hasPrefix(mark) ? .stepCommandFailed(String(text.dropFirst(mark.count))) : .appleScriptFailed(text)
    }

    private final class PipeData: @unchecked Sendable {
        private let lock = NSLock()
        private var data = Data()
        func set(_ value: Data) { lock.lock(); defer { lock.unlock() }; data = value }
        var value: Data { lock.lock(); defer { lock.unlock() }; return data }
    }
}

/// Adapter that wraps the subprocess `CommandDispatch` enum as a
/// `StepDispatcher` so `ScriptInterpreter` can be parameterized over
/// dispatch strategies.
struct SubprocessStepDispatcher: StepDispatcher {
    // Keep traced runs on the child path: each child reports its own PID.
    // Flags, targets and invalid durations still need normal CLI diagnostics.
    static func localWait(cmd: String, args: [String], sharedTargetArgs: [String], tracing: Bool) -> UInt64? {
        guard cmd == "wait", !tracing, sharedTargetArgs.isEmpty, args.count == 1,
              args[0].utf8.allSatisfy({ (48...57).contains($0) }),
              let milliseconds = Int(args[0]) else { return nil }
        return try? WaitCommand.nanoseconds(forMilliseconds: milliseconds)
    }

    func dispatch(
        cmd: String,
        args: [String],
        sharedTargetArgs: [String]
    ) async throws -> String {
        if let duration = Self.localWait(cmd: cmd, args: args, sharedTargetArgs: sharedTargetArgs,
                                         tracing: PerformanceTrace.isActive) {
            try Task.checkCancellation()
            try await Task.sleep(nanoseconds: duration)
            return ""
        }
        return try await CommandDispatch.dispatch(
            cmd: cmd,
            args: args,
            sharedTargetArgs: sharedTargetArgs
        )
    }
}

/// Runs what belongs to one step with the pacing of that step, which wins over that of the run (#289).
struct PacedStepDispatcher: StepDispatcher {
    let dispatcher: any StepDispatcher
    let own: CommandPacing.Mode?

    func dispatch(cmd: String, args: [String], sharedTargetArgs: [String]) async throws -> String {
        let step = own.map { [CommandPacing.key: $0.rawValue] } ?? [:]
        return try await CommandPacing.$variables.withValue(CommandPacing.variables.merging(step) { $1 }) {
            try await dispatcher.dispatch(cmd: cmd, args: args, sharedTargetArgs: sharedTargetArgs)
        }
    }
}

// MARK: - Helpers shared with TargetOptions

extension TargetOptions {
    /// Flag names that indicate per-step target overrides. Listed
    /// explicitly so the dispatcher can detect when a step's args
    /// supersede the exec-level shared target.
    static let targetFlagNames: Set<String> = [
        "--url", "--url-exact", "--url-endswith", "--url-regex", "--profile",
        "--window", "--window-id", "--tab", "--document", "--tab-in-window",
    ]
}
