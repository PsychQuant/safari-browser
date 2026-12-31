import ArgumentParser
import Foundation

/// The same parser, command structs and diagnostics serve standalone and
/// persistent execution. Only the outer main entry point exits the process.
enum CLIExecution {
    enum Mode { case standalone, persistent }
    enum Stream { case stdout, stderr }
    struct Diagnostic {
        let exitCode: Int32
        let stream: Stream
        let bytes: Data
    }

    static func diagnostic(for error: Error) -> Diagnostic {
        let code = SafariBrowser.exitCode(for: error).rawValue
        let message = SafariBrowser.fullMessage(for: error)
        let plain = SafariBrowser.message(for: error)
        if let hint = SafariBrowser.gluedFlagHint(forErrorMessage: plain) ?? CommandPacing.placeHint(forErrorMessage: plain) {
            return Diagnostic(exitCode: code, stream: .stderr, bytes: Data((message + "\n" + hint + "\n").utf8))
        }
        // ArgumentParser's nonempty success messages are help/CleanExit; bare
        // ExitCode (including success) has no message. Mirror its print newline.
        return Diagnostic(exitCode: code, stream: code == 0 ? .stdout : .stderr,
                          bytes: message.isEmpty ? Data() : Data((message + "\n").utf8))
    }

    /// The daemon and the MCP server, which work for other commands as long as they run.
    static func isHost(_ command: any ParsableCommand) -> Bool {
        command is DaemonServeCommand || command is MCPCommand || command is MCPSupervisorCommand || command is MCPPersistentWorkerCommand
    }

    /// What a host does for others goes by their settings (#554): a client of the daemon sends its profile with the
    /// request, and the MCP server starts a command for each call.
    static func preferredProfile(for command: any ParsableCommand) -> PreferredProfile.Setting {
        isHost(command) ? .none : PreferredProfile.setting
    }

    /// `dialogProbe` is a test seam: what the persistent mode asks for a dialog, instead of Accessibility. So is `sleep`,
    /// for the wait of the pacing.
    static func execute(arguments: [String]? = nil, mode: Mode = .standalone,
                        environment: [String: String] = ProcessInfo.processInfo.environment,
                        dialogProbe: ((BlockingDialogGate.WindowKey) -> BlockingDialogState)? = nil,
                        sleep: (UInt64) async throws -> Void = { try await Task.sleep(nanoseconds: $0) },
                        diagnosticSink: (Stream, Data) -> Void = writeDiagnostic) async -> Int32 {
        let invocation = mode == .persistent ? MCPInvocationContext(probe: dialogProbe, environment: environment) : nil
        let timing = mode == .persistent ? invocation?.timing
            : (PerformanceTrace.isEnabled(environment) ? PerformanceTrace.Collector() : nil)
        let span = timing?.begin(.command)
        let context = timing.map { PerformanceTrace.Context(collector: $0, parentID: span) }
        func finish(_ code: Int32) {
            let outcome: PerformanceTrace.Outcome = code == 0 ? .ok : .error
            if let span { timing?.end(span, outcome: outcome) }
            if let summary = timing?.finish(status: outcome), let line = PerformanceTrace.line(summary) {
                diagnosticSink(.stderr, line)
            }
        }
        let preferred = PreferredProfile.read(environment: environment)
        var words: [String] = []
        do {
            try await PreferredProfile.$setting.withValue(preferred) { try await MCPInvocationContext.$current.withValue(invocation) {
                try await PerformanceTrace.$context.withValue(context) {
                    try MCPWorkerContext.validate(environment: environment,
                                                  currentImage: MCPWorkerContext.currentImageIdentifier)
                    let given = try CommandPacing.takeFlags(arguments ?? Array(CommandLine.arguments.dropFirst()), environment: environment)
                    words = given.rest
                    let command = try SafariBrowser.parseAsRoot(given.rest)
                    try validate(command, mode: mode)
                    // The server starts commands of its own long after this run; it would lose the flag without a word.
                    if command is MCPCommand, !given.variables.isEmpty {
                        let variables = given.variables.merging([CommandPacing.key: "cauchy"], uniquingKeysWith: { flag, _ in flag })
                            .sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: " ")
                        throw ValidationError("--pacing is for one command. For the commands that the MCP server runs, start it with the variables: \(variables) safari-browser \(given.rest.map(SelfUpdateRunner.shellWord).joined(separator: " "))")
                    }
                    // Long-lived hosts own no command-wide timing collector.
                    if isHost(command) { _ = timing?.finish(status: .ok) }
                    try await PreferredProfile.$setting.withValue(preferredProfile(for: command)) {
                        try await CommandPacing.$variables.withValue(given.variables) {
                            try await runParsed(command, environment: environment.merging(given.variables, uniquingKeysWith: { _, flag in flag }), sleep: sleep)
                        }
                    }
                }
            } }
            finish(0)
            return 0
        } catch {
            let output = diagnostic(for: error)
            finish(output.exitCode)
            // In front, where a script leaves the notes of a step out of its error (`withoutLeadingNotes`).
            if let note = PreferredProfile.$setting.withValue(preferred, operation: { PreferredProfile.note(after: error, arguments: words) }) {
                diagnosticSink(.stderr, Data(note.utf8))
            }
            if !output.bytes.isEmpty { diagnosticSink(output.stream, output.bytes) }
            return output.exitCode
        }
    }

    /// Keep parser diagnostics outside this boundary. Hidden wrappers delegate
    /// here again for the actual public command, without adding their own wait.
    static func runParsed(_ command: any ParsableCommand, environment: [String: String],
                          sleep: (UInt64) async throws -> Void = { try await Task.sleep(nanoseconds: $0) }) async throws {
        let configuration = type(of: command).configuration
        // ArgumentParser returns its internal HelpCommand from parseAsRoot;
        // its reserved public name identifies it without a private type cast.
        // Visibility is not an execution role: tab's public default action is
        // hidden from help. Exempt only the actual internal hosts/wrapper.
        let exempt = configuration.commandName == "help"
            || command is MCPWorkerCommand || command is MCPSupervisorCommand || command is MCPPersistentWorkerCommand
            || command is NativeUploadWorkerCommand
            || !configuration.subcommands.isEmpty
            || command is SafariBrowser || command is WaitCommand || command is MCPCommand
            || command is DaemonCommand || command is DaemonStartCommand || command is DaemonStopCommand
            || command is DaemonStatusCommand || command is DaemonLogsCommand || command is DaemonServeCommand
        if exempt { return try await invoke(command, environment: environment, sleep: sleep) }
        let policy = try CommandPacing(environment: environment)
        try await CommandPacing.$currentEnabled.withValue(policy.isEnabled) {
            if command is ExecCommand || command is ScriptCommand.Run { try await invoke(command, environment: environment, sleep: sleep) }
            else { try await policy.perform(sleep: sleep) { try await invoke(command, environment: environment, sleep: sleep) } }
        }
    }

    private static func invoke(_ parsed: any ParsableCommand, environment: [String: String],
                               sleep: (UInt64) async throws -> Void) async throws {
        if var worker = parsed as? MCPWorkerCommand {
            return try await worker.run(environment: environment, sleep: sleep)
        }
        var command = parsed
        if var asynchronous = command as? any AsyncParsableCommand { try await asynchronous.run() }
        else { try command.run() }
    }

    static func validate(_ command: any ParsableCommand, mode: Mode) throws {
        if mode == .persistent {
            let configuration = type(of: command).configuration
            guard configuration.shouldDisplay, !(command is MCPCommand) else {
                throw ValidationError("Recursive or hidden MCP dispatch is not allowed")
            }
        }
    }

    private static func writeDiagnostic(_ stream: Stream, _ bytes: Data) {
        let handle = stream == .stdout ? FileHandle.standardOutput : FileHandle.standardError
        try? handle.write(contentsOf: bytes)
    }
}
