import Foundation

/// Top-level executor for `safari-browser exec` scripts. Coordinates the
/// parser, variable store, expression evaluator, and command dispatcher
/// per the script-exec capability spec.
struct ScriptInterpreter {
    static let defaultMaxSteps: Int = 1000

    let maxSteps: Int
    let dispatcher: any StepDispatcher
    /// #493: names that have a value before the first step, the parameters of a script.
    let values: [String: String]
    /// #493: takes the secrets of a run out of a text. A message that quotes a value cuts and escapes it, and after that
    /// nobody finds the secret in it.
    let redact: @Sendable (String) -> String
    /// The errors of a check and of a dialog. They end a run whatever `onError` says.
    static let checkCodes: Set = ["checkFailed", "readBackFailed", "dialogNotPressed", "dialogNotOver"]

    init(
        maxSteps: Int = ScriptInterpreter.defaultMaxSteps,
        dispatcher: any StepDispatcher = SubprocessStepDispatcher(),
        values: [String: String] = [:],
        redact: @escaping @Sendable (String) -> String = { $0 }
    ) {
        self.maxSteps = maxSteps
        self.dispatcher = dispatcher
        self.values = values
        self.redact = redact
    }

    /// Parses and executes a script document. Returns the result array
    /// for the caller to encode and emit. Parse-time errors throw
    /// `ScriptParseError`; per-step runtime errors are recorded inline
    /// in the returned result array per `onError` semantics.
    func run(source: String, target: TargetOptions) async throws -> [StepResult] {
        let steps = try Self.parseScript(source: source, maxSteps: maxSteps)
        return try await runSteps(steps, target: target)
    }

    /// Run an already-parsed step list. Used by the daemon
    /// `exec.runScript` handler which receives steps as JSON objects
    /// already validated against `ScriptStep`.
    func runSteps(_ steps: [ScriptStep], target: TargetOptions) async throws -> [StepResult] {
        let sharedTargetArgs = Self.encodeTargetArgs(target)
        let store = VariableStore()
        for (name, value) in values { await store.bind(name: name, value: value) }

        var results: [StepResult] = []
        results.reserveCapacity(steps.count)

        for (index, step) in steps.enumerated() {
            // The step and the questions of its checks have the pacing of the step (#289, #493).
            let paced = ScriptInterpreter(maxSteps: maxSteps, dispatcher: PacedStepDispatcher(dispatcher: dispatcher, own: step.pacing), values: values, redact: redact)
            func failed(_ error: any Error, args: [String]?) async throws -> (result: StepResult, endsTheRun: Bool) {
                try await paced.failed(error, at: index, step, args: args, sharedTargetArgs: sharedTargetArgs, store: store)
            }
            // A cancelled run starts no further step: a step with side effects must not run for a
            // caller that has gone. The daemon cancels an in-flight request when it shuts down, when its
            // listener fails, and when the client of that request is gone (#242).
            try DaemonRequestContext.checkStillWanted()
            // Evaluate `if:` first — skipped steps never substitute or run.
            if let condition = step.ifExpression {
                do {
                    let pass = try await ExpressionEvaluator.evaluate(condition, store: store)
                    if !pass {
                        results.append(.skipped(step: index, reason: "if:false"))
                        continue
                    }
                } catch let err as ScriptDispatchError {
                    let end = try await failed(err, args: nil)
                    results.append(end.result)
                    if end.endsTheRun { break }
                    continue
                }
            }

            // Substitute `$var` references in args before dispatch.
            let substitutedArgs: [String]
            do {
                var collected: [String] = []
                collected.reserveCapacity(step.args.count)
                let code = ScriptCode.positions(cmd: step.cmd, args: step.args)
                for (position, arg) in step.args.enumerated() {
                    let value: String
                    if let front = code[position] {
                        value = String(arg.prefix(front)) + (try await store.substitute(
                            inCode: String(arg.dropFirst(front)), expressionOnly: step.cmd.split(separator: " ").first == "wait"))
                    } else {
                        value = try await store.substitute(arg)
                    }
                    if Self.readsAsOption(value, at: position, of: step) {
                        throw ScriptDispatchError.valueReadAsOption(arg)
                    }
                    collected.append(value)
                }
                substitutedArgs = collected
            } catch let err as ScriptDispatchError {
                let end = try await failed(err, args: nil)
                results.append(end.result)
                if end.endsTheRun { break }
                continue
            }

            // Dispatch and bind the result.
            do {
                if let check = step.before,
                   let fault = try await paced.fault(of: check, at: CommandDispatch.targetWords(cmd: step.cmd, args: substitutedArgs), sharedTargetArgs: sharedTargetArgs, store: store) {
                    results.append(.error(step: index, code: "checkFailed", message: "the step was not run: \(fault)"))
                    break
                }
                let value: String
                if let dialog = step.dialog {
                    value = try await paced.dispatch(step, args: substitutedArgs, answering: dialog, sharedTargetArgs: sharedTargetArgs, store: store)
                } else {
                    value = try await paced.dispatcher.dispatch(
                        cmd: step.cmd,
                        args: substitutedArgs,
                        sharedTargetArgs: sharedTargetArgs
                    )
                }
                if let varName = step.varName {
                    await store.bind(name: varName, value: value)
                }
                if let check = step.after,
                   let fault = try await paced.fault(of: check, at: CommandDispatch.targetWords(cmd: step.cmd, args: substitutedArgs), sharedTargetArgs: sharedTargetArgs, store: store) {
                    results.append(.error(step: index, code: "readBackFailed", message: "the step ran, but \(fault)"))
                    break
                }
                results.append(.ok(step: index, value: value, varName: step.varName))
            } catch is CancellationError {
                // Not a step error: it must not be recorded as `internalError` and, under
                // `onError: continue`, followed by the next step.
                throw CancellationError()
            } catch let fault as StepDialogFault {
                results.append(.error(step: index, code: fault.code, message: fault.message))
                break
            } catch {
                let end = try await failed(error, args: substitutedArgs)
                results.append(end.result)
                if end.endsTheRun { break }
            }
        }

        return results
    }

    /// The result of a step that failed, and whether the run ends with it. `onError: continue` is about the error of the
    /// step, and not about what the next step needs: a click that timed out can have done its work, or not. So `after` is
    /// asked, and the run ends when it does not hold (#493). `args` is nil when the step failed before its words had their
    /// values: the ones that name its tab get them here, and without them nothing can be asked.
    private func failed(_ error: any Error, at index: Int, _ step: ScriptStep, args: [String]?, sharedTargetArgs: [String],
                        store: VariableStore) async throws -> (result: StepResult, endsTheRun: Bool) {
        let code: String, message: String
        switch error {
        case let error as ScriptDispatchError: (code, message) = (error.code, error.message)
        case let error as SafariBrowserError: (code, message) = (Self.errorCode(for: error), error.errorDescription ?? "\(error)")
        case let error as BackgroundTabNotNamed: (code, message) = ("tabNotNamed", error.message)
        case let error as WindowNotNamed: (code, message) = ("windowNotNamed", error.message)
        default: (code, message) = ("internalError", "\(error)")
        }
        guard step.onError == .continue, let check = step.after,
              let fault = try await faultAfterFailure(of: check, step, args: args, sharedTargetArgs: sharedTargetArgs, store: store) else {
            return (.error(step: index, code: code, message: message), step.onError == .abort)
        }
        return (.error(step: index, code: "readBackFailed", message: "the step failed (\(message)), and \(fault)"), true)
    }

    private func faultAfterFailure(of check: StepCheck, _ step: ScriptStep, args: [String]?, sharedTargetArgs: [String],
                                   store: VariableStore) async throws -> String? {
        var target = CommandDispatch.targetWords(cmd: step.cmd, args: args ?? step.args)
        if args == nil {
            do {
                for index in target.indices { target[index] = try await store.substitute(target[index]) }
            } catch let error as ScriptDispatchError { return "`\(check.js)` could not be asked: \(error.message)" }
        }
        return try await fault(of: check, at: target, sharedTargetArgs: sharedTargetArgs, store: store)
    }

    /// The words of a page must not become an option of the step's command (#492). The script's own `-` and what follows
    /// its `--` are its business; one `-` alone is a value for the parser.
    static func readsAsOption(_ value: String, at position: Int, of step: ScriptStep) -> Bool {
        value.unicodeScalars.first == "-" && value != "-" && step.args[position].unicodeScalars.first != "-"
            && !step.args.prefix(position).contains("--") && !step.cmd.split(separator: " ").contains("--")
    }

    /// Maps a `SafariBrowserError` case to a stable string code for the
    /// result array. The set is intentionally narrow — we only enumerate
    /// the cases that meaningfully reach an exec script. Everything else
    /// degrades to `appleScriptFailed`.
    private static func errorCode(for err: SafariBrowserError) -> String {
        switch err {
        case .fileNotFound: return "fileNotFound"
        case .documentNotFound: return "documentNotFound"
        case .ambiguousWindowMatch: return "ambiguousWindowMatch"
        case .elementNotFound, .foundNothing: return "elementNotFound"
        case .timeout, .processTimedOut: return "timeout"
        default: return "appleScriptFailed"
        }
    }

    /// Parses raw JSON source into a list of `ScriptStep` values, applying
    /// the max-steps cap. Throws `ScriptParseError` on any structural
    /// problem so the caller can surface the error before any step runs.
    static func parseScript(source: String, maxSteps: Int) throws -> [ScriptStep] {
        let trimmed = source.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw ScriptParseError.invalidScriptFormat("empty script input")
        }
        guard let data = trimmed.data(using: .utf8) else {
            throw ScriptParseError.invalidScriptFormat("source is not UTF-8")
        }

        let raw: Any
        do {
            raw = try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
        } catch {
            throw ScriptParseError.invalidScriptFormat("not valid JSON: \(error.localizedDescription)")
        }

        guard let arr = raw as? [Any] else {
            throw ScriptParseError.invalidScriptFormat("script root must be a JSON array")
        }
        if arr.count > maxSteps {
            throw ScriptParseError.maxStepsExceeded(actual: arr.count, cap: maxSteps)
        }

        var steps: [ScriptStep] = []
        steps.reserveCapacity(arr.count)
        for (index, raw) in arr.enumerated() {
            guard let obj = raw as? [String: Any] else {
                throw ScriptParseError.invalidStepSchema("step \(index): must be a JSON object")
            }
            // Re-encode → Decode through ScriptStep's strict Decodable to
            // benefit from the unknown-key rejection logic, while keeping
            // the index in the error message for human readability.
            do {
                let stepData = try JSONSerialization.data(withJSONObject: obj, options: [])
                let decoder = JSONDecoder()
                let step = try decoder.decode(ScriptStep.self, from: stepData)
                steps.append(step)
            } catch let err as ScriptParseError {
                let msg = err.message
                throw ScriptParseError.invalidStepSchema("step \(index): \(msg)")
            } catch {
                throw ScriptParseError.invalidStepSchema("step \(index): \(error.localizedDescription)")
            }
        }
        return steps
    }

    /// Reconstructs the CLI flags for the exec-level target so subprocess
    /// dispatch can pass them to each step that doesn't override.
    static func encodeTargetArgs(_ options: TargetOptions) -> [String] {
        var out: [String] = []
        if let url = options.url { out.append(contentsOf: ["--url", url]) }
        if let urlExact = options.urlExact { out.append(contentsOf: ["--url-exact", urlExact]) }
        if let urlEndswith = options.urlEndswith { out.append(contentsOf: ["--url-endswith", urlEndswith]) }
        if let urlRegex = options.urlRegex { out.append(contentsOf: ["--url-regex", urlRegex]) }
        // #60: propagate --profile so exec sub-steps inherit the parent's
        // profile scope. Omitting it dropped the filter silently for honored
        // sub-commands (e.g. get url) in both the subprocess and daemon paths.
        // Only the flag: a preferred profile (#554) is no word of a step, see `PreferredProfile.forSteps`.
        if let profile = options.profileFlag { out += profile.hasPrefix("-") ? ["--profile=" + profile] : ["--profile", profile] }
        if let window = options.window { out.append(contentsOf: ["--window", String(window)]) }
        // #352: without it every subprocess step would fall back to the front window.
        if let windowID = options.windowID { out.append(contentsOf: ["--window-id", String(windowID)]) }
        // #354: the `--window N` an exec-level id was pinned from, so a step's miss names it.
        if let n = options.pinnedFromWindow { out.append(contentsOf: ["--pinned-from-window", String(n)]) }
        if let tab = options.tab { out.append(contentsOf: ["--tab", String(tab)]) }
        if let document = options.document { out.append(contentsOf: ["--document", String(document)]) }
        if let tabInWindow = options.tabInWindow {
            out.append(contentsOf: ["--tab-in-window", String(tabInWindow)])
        }
        if options.firstMatch { out.append("--first-match") }
        return out
    }
}
