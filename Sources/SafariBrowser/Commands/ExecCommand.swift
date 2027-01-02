import ArgumentParser
import Foundation

struct ExecCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "exec",
        abstract: "Execute a JSON script of safari-browser steps in a single invocation",
        discussion: """
        Reads a JSON array of step objects from --script <path> or stdin and runs
        them serially with shared target resolution and variable capture.

        Prints one JSON array with an entry for each step that was run or skipped.
        A step that fails ends it, unless "onError": "continue" lets the script go
        on. The exit code is not 0 when a step failed, in both cases.

        See the script-exec capability spec for the full schema.
        """
    )

    @Option(name: .long, help: "Path to JSON script file (omit to read from stdin)")
    var script: String?

    @Option(name: .long, help: "Maximum number of steps allowed in one invocation")
    var maxSteps: Int = ScriptInterpreter.defaultMaxSteps

    @OptionGroup var target: TargetOptions

    func run() async throws {
        let pacingEnabled: Bool
        if let active = CommandPacing.currentEnabled { pacingEnabled = active }
        else { pacingEnabled = try CommandPacing(environment: ProcessInfo.processInfo.environment).isEnabled }
        try await PerformanceTrace.spanAsync(.execRun) {
            // #51: exec honors --profile transitively — encodeTargetArgs (#60)
            // propagates the parent's --profile into every sub-step's
            // sharedTargetArgs, so the filter reaches the dispatched commands.
            let source: String
            if let scriptPath = script {
                let path = (scriptPath as NSString).expandingTildeInPath
                guard FileManager.default.fileExists(atPath: path) else {
                    throw SafariBrowserError.fileNotFound(scriptPath)
                }
                source = try String(contentsOfFile: path, encoding: .utf8)
            } else {
                source = readStdinAsString()
            }

            try await execute(
                source: source, pacingEnabled: pacingEnabled, daemonOptedIn: SafariBridge.shouldUseDaemonAuto(),
                viaDaemon: { pinned, steps in try await pinned.runViaDaemon(steps: steps) })
        }
    }

    /// Test seam: what runs the steps of a script that the command line started.
    @TaskLocal static var stepDispatcher: any StepDispatcher = SubprocessStepDispatcher()

    /// The part of `run()` after the script is read (#220). `viaDaemon` is the daemon request,
    /// injected so a test can see whether `run()` sends a script there or runs it locally.
    ///
    /// Section 10 v2 of `script-exec-command`: when daemon is opt-in active AND every step in the
    /// script can run in-process — its command is supported and its arguments are a shape the
    /// dispatcher honours exactly, with no argument that begins with a variable reference — send the entire script as a single
    /// `exec.runScript` request. This eliminates per-step subprocess + socket-handshake overhead
    /// from the client path. Otherwise (daemon off, or any step cannot run in-process) fall through
    /// to the local interpreter which uses the SubprocessStepDispatcher.
    /// An older daemon cannot pace in-process steps. Choose the known per-step CLI boundary before
    /// sending any batch; each child can still use the ordinary daemon router and its compiled cache.
    ///
    /// #354: `--window N` is resolved to its window id once, here, before the script is routed, so the run
    /// starts from `--window-id W` on both paths: `viaDaemon` receives the pinned command (its envelope
    /// carries the id) and the local interpreter hands the id to every step. The script is parsed (and its
    /// step limit checked) first, so a script that cannot run never reaches Safari, and a script none of whose
    /// steps uses the exec-level target (each names its own, or is `documents`) is not pinned (verify F12,
    /// F25). `stepDispatcher` is a seam so a test can see what the local path gives each step without
    /// starting a process.
    func execute(
        source: String, pacingEnabled: Bool, daemonOptedIn: Bool,
        viaDaemon: (ExecCommand, [ScriptStep]) async throws -> DaemonResults?,
        note: (String) -> Void = { FileHandle.standardError.write(Data($0.utf8)) },
        environment: [String: String] = ProcessInfo.processInfo.environment,
        stepDispatcher: any StepDispatcher = Self.stepDispatcher
    ) async throws {
        let steps = try ScriptInterpreter.parseScript(source: source, maxSteps: maxSteps)
        try Self.checkPacing(of: steps, environment: environment)
        var pinned = self
        // The note about a read that failed is not written: the daemon makes one more attempt, and step by step each
        // command makes its own. Whoever cannot read the id then says so; that note could be untrue by then (#377).
        var readFailed = false
        if Self.usesExecLevelTarget(steps, marked: target.markTabResolved(env: environment) != .off) {
            pinned.target = try await target.pinWindowAtStart(for: .stepsDecide, note: { _ in readFailed = true })
        }
        let command = pinned
        let target = command.target
        if case .daemon(let parsed) = Self.route(
            steps: steps, pacingEnabled: pacingEnabled, daemonOptedIn: daemonOptedIn),
           let scoped = PreferredProfile.forDaemon(parsed, of: target), let results = try await viaDaemon(command, scoped) {
            if target.profileFlag == nil, let line = PreferredProfile.note(afterRows: results.rows, of: parsed) { note(line) }
            return try Self.finish(results.text, failed: StepResult.hasError(inRows: results.rows))
        }

        // What stays true when the attempt of a step succeeds: the steps do not share it (#563).
        if readFailed, let n = target.window, steps.map(Self.windowLookups).reduce(0, +) > 1 {
            note("note: the id of window \(n) could not be read before the first step (no such window or tab, or Safari did not answer in time), so each step that uses it, and each check of a step, looks up which window is number \(n) then. When another window comes to the front between two of them, they can act in different windows. `--window-id` names one window for all steps; `\(ProgramName.running) documents --json` shows the ids, as window_id.\n")
        }

        // Only the daemon wraps a whole run in the tab-ownership marker. A script that runs step by
        // step gets none around the run (the flags are not forwarded to a step's command; the
        // environment variable is inherited by each step's own process, so a step that marks the
        // tab marks it for its own duration), and a marker that was asked for must not fail
        // without a word (#220). Said only for a script that parses, because one that does not
        // never runs.
        if target.markTabResolved(env: environment) != .off {
            note("note: the tab-ownership marker (--mark-tab, --mark-tab-persist or SAFARI_BROWSER_MARK_TAB) is applied around a whole run only when the daemon runs the whole script; this script runs each step as its own command (a step is outside the shapes the daemon runs in-process or has a `before`, an `after` or a `dialog`, pacing is on, the daemon is not in use, or the daemon does not announce a capability this script needs: run `\(ProgramName.running) daemon stop` and then `\(ProgramName.running) daemon start`), so no marker is applied around the run.\n")
        }
        let interpreter = ScriptInterpreter(maxSteps: maxSteps, dispatcher: stepDispatcher)
        let results = try await PreferredProfile.$setting.withValue(PreferredProfile.forSteps(of: target)) {
            try await interpreter.runSteps(steps, target: target)
        }
        try Self.finish(StepResult.encodeArray(results), failed: results.contains { $0.status == .error })
    }

    /// A number that a paced step cannot use is an error before the first step, not when that step is reached (#289).
    static func checkPacing(of steps: [ScriptStep], environment: [String: String]) throws {
        guard steps.contains(where: { $0.pacing == .cauchy }) else { return }
        _ = try CommandPacing(environment: environment.merging(CommandPacing.variables) { $1 }
            .merging([CommandPacing.key: CommandPacing.Mode.cauchy.rawValue]) { $1 })
    }

    /// Prints the result array, and ends with an exit code that is not 0 when a step failed, whatever its `onError` said
    /// (#558). The array has the reason, so nothing is said on stderr.
    private static func finish(_ results: String, failed: Bool) throws {
        print(results)
        if failed { throw ExitCode.failure }
    }

    /// Of the steps with the exec-level target, `documents` lists every tab, a `wait` for a time alone asks Safari for
    /// nothing, and a command that `exec` does not run fails before it starts. `cmd` can have arguments of the command.
    private static func windowLookups(_ step: ScriptStep) -> Int {
        guard !CommandDispatch.namesTarget(cmd: step.cmd, args: step.args) else { return 0 }
        // A check is a command of its own, also at a step that looks at no tab (#493).
        let checks = [step.before, step.after].filter { $0 != nil }.count
        let words = step.cmd.split(separator: " ").map(String.init) + step.args
        guard let command = words.first, CommandDispatch.phase1Commands.contains(command), command != "documents" else { return checks }
        let waitsForATime = command == "wait" && !words.contains { word in
            ["--js", "--for-url"].contains { word == $0 || word.hasPrefix($0 + "=") }
        }
        return checks + (waitsForATime ? 0 : 1)
    }

    /// #354: whether anything in the run reads the exec-level target — the marker around a daemon run, or a step
    /// that names no target flag of its own and is not `documents` (which lists every tab).
    static func usesExecLevelTarget(_ steps: [ScriptStep], marked: Bool) -> Bool {
        marked || steps.contains { step in
            // A check of a `documents` step looks at a tab, though the step does not (#493).
            (step.cmd != "documents" || step.before != nil || step.after != nil) && !CommandDispatch.namesTarget(cmd: step.cmd, args: step.args)
        }
    }

    /// Where a script runs (#220). Pure, so the decision `run()` makes is testable: the whole
    /// script goes to the daemon only when pacing is off, the daemon is opted in, the script
    /// parses, and every step can run in-process.
    enum Route: Equatable {
        case daemon([ScriptStep])
        case subprocess
    }

    static func route(source: String, maxSteps: Int, pacingEnabled: Bool, daemonOptedIn: Bool) -> Route {
        guard !pacingEnabled, daemonOptedIn,
              let steps = try? ScriptInterpreter.parseScript(source: source, maxSteps: maxSteps) else { return .subprocess }
        return route(steps: steps, pacingEnabled: pacingEnabled, daemonOptedIn: daemonOptedIn)
    }

    static func route(steps: [ScriptStep], pacingEnabled: Bool, daemonOptedIn: Bool) -> Route {
        guard !pacingEnabled, daemonOptedIn, allStepsRunInProcess(steps) else { return .subprocess }
        return .daemon(steps)
    }

    /// Returns true when every step is one the in-process dispatcher runs exactly as
    /// the CLI command would (`InProcessStepDispatcher.runsInProcess`, #220): the
    /// command is in `supportedCommands` and its arguments have a shape the
    /// dispatcher honours. Used as a pre-flight gate so the client doesn't send a
    /// script whose steps would partially fail, or quietly differ, in the daemon path.
    static func allStepsRunInProcess(_ steps: [ScriptStep]) -> Bool {
        for step in steps {
            // The daemon does not wait between the steps that it runs (#289).
            if step.pacing == .cauchy { return false }
            // An older daemon does not know the checks and the dialog of a step, and none of them may be missed (#493).
            if step.before != nil || step.after != nil || step.dialog != nil { return false }
            // A step with an argument that begins with a variable has no shape until it runs
            // (`$code` may become `-1`), and a refusal at run time comes after earlier steps have
            // already run and cannot fall back — so such a step is not sent to the daemon (#220).
            // A reference after the first character cannot change the shape.
            if step.args.contains(where: VariableStore.beginsWithReference) { return false }
            // The same for the text a script inserts into its code as it is (#286).
            if step.cmd == "js", step.args.contains(where: { ScriptCode.rawReference(in: Array($0), at: 0) != nil }) { return false }
            // The key of a `press` has a name only if some character of it is not `+`, so its shape depends on
            // every character: a reference anywhere in it (`+$k` with `$k` empty) can leave it nameless (#219).
            if step.cmd == "press", step.args.contains(where: VariableStore.containsReference) { return false }
            if !InProcessStepDispatcher.runsInProcess(cmd: step.cmd, args: step.args) {
                return false
            }
        }
        return true
    }

    static func hasReferenceInCode(_ steps: [ScriptStep]) -> Bool {
        steps.contains { step in
            ScriptCode.positions(cmd: step.cmd, args: step.args).keys.contains { position in
                VariableStore.containsReference(step.args[position]) || step.args[position].contains("${raw:")
            }
        }
    }

    /// The result array of the daemon: its text, which is printed, and its rows. The text is read once, here (#704).
    struct DaemonResults {
        let text: String
        let rows: [Any]

        init(_ text: String) throws {
            guard let rows = (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [Any] else { throw Self.invalid }
            self.text = text
            self.rows = rows
        }

        static let invalid = DaemonClient.Error.requestOutcomeUnknown("invalid exec results payload")
    }

    /// Send the script to the daemon's `exec.runScript` handler. Returns
    /// the result array on success. Returns nil only when the
    /// request is known not to have executed and local fallback is safe.
    ///
    /// #355: steps that run in the daemon enumerate windows with the daemon's own code, so the
    /// script goes only to a daemon that announces the structured enumeration
    /// (`DaemonProtocol.Capability.sourceForm`); an older one gets nothing, and the per-step path
    /// runs the script. `note` is a seam for the fallback line.
    func runViaDaemon(
        steps: [ScriptStep],
        note: (String) -> Void = { FileHandle.standardError.write(Data($0.utf8)) },
        send: (Data, DaemonProtocol.Capability) async throws -> Data = {
            try await DaemonClient.sendRequest(
                name: DaemonClient.resolveName(flag: nil), method: "exec.runScript", params: $0,
                requestId: Int.random(in: 1...Int.max), timeout: 60.0, requiredCapability: $1)
        }
    ) async throws -> DaemonResults? {
        // Re-encode steps + target as the envelope the handler expects.
        // Section 7 of tab-ownership-marker v2: forward the resolved
        // markTab mode so the daemon wraps the entire execution in one
        // marker (saves 2 round-trips for wrap+unwrap vs per-step).
        let envelope = daemonEnvelope(steps: steps)
        let envelopeData: Data
        do {
            envelopeData = try JSONSerialization.data(withJSONObject: envelope, options: [])
        } catch {
            return nil
        }

        do {
            // An older daemon would insert a captured value into the code of a `js` step as it is (#286).
            let resultData = try await send(envelopeData, Self.hasReferenceInCode(steps) ? .valuesInCode : .sourceForm)
            return try Self.daemonResults(from: resultData)
        } catch let err as DaemonClient.Error {
            // Only pre-execution failures permit local fallback. A lost reply
            // after transmission cannot establish that the script did not run.
            if err.fallbackReason == nil {
                // #489: which window the step that waits is for is not known here. A dialog in any of them can hold it.
                if err.isTimeout, let line = BlockingDialogGate.shared.otherWindowLine(than: nil, after: .unprobed) { note(line + "\n") }
                throw err
            }
            note("[daemon fallback: \(err.fallbackReason ?? "")]\n")
            return nil
        }
    }

    /// Serialize only the two supported probe flags, including explicit false
    /// values so a long-lived daemon cannot override this client's settings.
    func daemonEnvelope(
        steps: [ScriptStep],
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> [String: Any] {
        var target = target
        target.profileFlag = target.profile // the preferred one as a flag: the daemon knows no setting (#554)
        var envelope: [String: Any] = [
            "steps": steps.map { $0.toDictionary() },
            "targetArgs": ScriptInterpreter.encodeTargetArgs(target),
            "maxSteps": maxSteps,
            "markTab": target.markTabResolved().rawValue,
            "dialogProbe": DialogProbeOptions(environment: environment).dictionary,
        ]
        if PerformanceTrace.isActive { envelope["timing"] = true }
        return envelope
    }

    static func daemonResults(from data: Data) throws -> DaemonResults {
        guard let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let results = dict["results"] as? String else { throw DaemonResults.invalid }
        return try DaemonResults(results)
    }

    private func readStdinAsString() -> String {
        var collected = Data()
        let stdin = FileHandle.standardInput
        while case let chunk = stdin.availableData, !chunk.isEmpty {
            collected.append(chunk)
        }
        return String(data: collected, encoding: .utf8) ?? ""
    }
}
