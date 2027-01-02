import Foundation

/// Section 10 v2 of `script-exec-command` — in-process step dispatcher.
/// Routes each step's command directly to `SafariBridge` without
/// spawning a subprocess. Used by the daemon's `exec.runScript`
/// handler so the entire client-daemon interaction is one socket round
/// trip; per-step subprocess overhead is eliminated.
///
/// In-process (only for the argument shapes `runsInProcess` accepts, #220): `js`, `documents`, `get url`, `get title`, `get text`,
/// `get source`, and, since #219, `click`, `fill`, `type`, `press` and the `storage local|session` subcommands
/// (`supportedCommands`). `wait` and `snapshot` still run as child processes, but for a plain delay (#654). Any other command throws
/// `unsupportedInExec`, and a supported command with arguments outside those
/// shapes throws `unsupportedArguments`; the client runs a script containing
/// either through the subprocess path (`screenshot` / `pdf` / `upload` are
/// unsupported on that path too).
struct InProcessStepDispatcher: StepDispatcher {
    /// #170: the shared exec target, resolved once per exec run and verified
    /// before each reuse. A new dispatcher is created for every
    /// `exec.runScript` request, so this never carries Safari state across
    /// requests. Before, every step rebuilt and re-resolved the shared target —
    /// one full window/tab enumeration per step for a `--url` target.
    private let sharedResolution = SharedTargetResolution()
    /// #354 verify F20: the exec-level `--window N`, pinned on the first step that needs it (see `SharedWindowPin`).
    private let sharedWindowPin: SharedWindowPin

    // Pair the validated options with the exact words the request parsed.
    // Re-encoding can change their spelling or turn one word into two.
    private let validated: (arguments: [String], options: TargetOptions)?

    func sharedOptions(for arguments: [String], hasOverride: Bool) -> TargetOptions? {
        guard !hasOverride, let validated,
              validated.arguments.elementsEqual(arguments, by: { $0.utf8.elementsEqual($1.utf8) }) else { return nil }
        return validated.options
    }

    /// `sharedTarget` (#354): the exec-level target when the request already made its one attempt before the
    /// run — the daemon's whole-run marker pins, or checks an id against `--profile`, before it wraps the title.
    /// Steps that use the exec-level arguments then get exactly that value (the id with its profile check, or
    /// the position if the id could not be read) and make no attempt of their own, so a read that succeeds
    /// later cannot move them to a window the marker was not wrapped on.
    init(sharedTarget: TargetOptions? = nil, validatedTarget: (arguments: [String], options: TargetOptions)? = nil,
         tellsOfSeveralMatches: Bool = false) {
        validated = validatedTarget
        sharedWindowPin = SharedWindowPin(settled: sharedTarget)
        self.tellsOfSeveralMatches = tellsOfSeveralMatches
    }

    /// #493: whether `--first-match` says that several tabs match, as the command of the step does. A whole script in the
    /// daemon does not (document-targeting).
    private let tellsOfSeveralMatches: Bool

    /// Only a `--url` target (any matcher form) is effectively reused: it
    /// resolves to a tab that can be re-checked by its URL, while
    /// `verifyResolvedTab` refuses any target with nothing to check by
    /// (`--document N`, positional flags, `--profile` alone), so those are
    /// resolved afresh every step. Each reuse first checks that the tab still
    /// shows the whole address it showed when it was resolved (#241); if not, the cache is dropped and the
    /// target is resolved afresh, as each step of the subprocess path does
    /// for itself — so a navigated, moved or closed tab gives the same
    /// found / not-found outcome on both paths (verify R1: get steps used to
    /// read the cached tab unchecked). A failed resolution leaves nothing
    /// cached. A change between the check and the step itself is not
    /// detected; the subprocess path has the same gap between its resolution
    /// and its read.
    /// #354 verify F20: `ExecCommand.execute` pins the exec-level `--window N` before the run is routed, so the
    /// arguments usually arrive as `--window-id W`. When that pin could not read the id, they arrive as
    /// `--window N`: the first step that needs them tries once more, and every later step of this request uses
    /// what that one attempt returned (the id, or — if it could not be read again — the position), so a run
    /// is not left counting windows at every step just because Safari was slow once.
    ///
    /// Verify round 2: an id that arrives pinned under `--profile` (`--window-id W --pinned-from-window N`) is
    /// checked against the profile here too, once per request. The arguments are text from another process, so
    /// they prove nothing about W; the check `pinWindowAtStart` makes is what lets the later steps address W
    /// without enumerating again.
    final class SharedWindowPin: @unchecked Sendable {
        private let lock = NSLock()
        private var cached: (key: [UInt8], options: TargetOptions)?

        /// `settled`: the request's own attempt, made before the run; no step repeats it.
        init(settled: TargetOptions? = nil) {
            cached = settled.map { (Self.key(ScriptInterpreter.encodeTargetArgs($0)), $0) }
        }

        private static func key(_ args: [String]) -> [UInt8] { Array(args.joined(separator: "\u{0}").utf8) }

        func options(for args: [String], _ target: TargetOptions, note: ((String) -> Void)? = nil) async throws -> TargetOptions {
            let key = Self.key(args)
            if let hit = lock.withLock({ cached.flatMap { $0.key == key ? $0.options : nil } }) { return hit }
            guard target.window != nil || target.awaitsProfileCheckAtStart else { return target }
            let result = try await target.pinWindowAtStart(for: .stepsDecide, note: note)
            lock.withLock { cached = (key, result) }
            return result
        }
    }

    final class SharedTargetResolution: @unchecked Sendable {
        private let lock = NSLock()
        /// Keyed by the target arguments' UTF-8 bytes, not by `String` equality: Swift treats canonically
        /// equivalent text (NFC and NFD spellings of the same pattern) as equal, while AppleScript and
        /// the JavaScript it embeds tell them apart. Within one run the exec-level arguments never change,
        /// so this is a guard against serving one spelling's resolution for another, not a path a real
        /// run takes; a spurious miss is the worst it can cost.
        /// `shown` is the target with the address its tab showed then, whole, in the place of the pattern (#241):
        /// another tab that the pattern accepts too does not pass for the resolved one.
        private var cached: (args: [[UInt8]], target: SafariBridge.TargetDocument, shown: SafariBridge.TargetDocument)?
        /// The tab found last. It is not used again; it stays when a look finds nothing, so that the next tab can be compared with it.
        private var last: (args: [[UInt8]], window: Int, tab: Int, address: String)?

        func resolve(
            args: [String],
            verify: (SafariBridge.TargetDocument) async throws -> Bool = SafariBridge.verifyResolvedTab,
            firstMatchNote: ((String) -> Void)? = nil,
            _ resolver: () async throws -> (target: SafariBridge.TargetDocument, address: String?)
        ) async throws -> SafariBridge.TargetDocument {
            // A cancelled request starts no resolution and dispatches no step
            // (verify R6, R7): cancellation is cooperative, so it is checked on
            // entry, whatever the check raised, and after the check returns.
            try Task.checkCancellation()
            let key = args.map { Array($0.utf8) }
            if let hit = lock.withLock({ cached }), hit.args == key {
                // Any failure of the check counts as "not verified": the
                // daemon's NSAppleScript errors carry no -1719 / -1728 and are
                // localized, so a closed tab or window cannot be recognised
                // by its message (verify R2). A check that threw used to skip
                // this reset and leave every later step failing.
                let verified: Bool
                do {
                    verified = try await verify(hit.shown)
                } catch {
                    if error is CancellationError { throw CancellationError() }
                    verified = false
                }
                try Task.checkCancellation()
                if verified { return hit.target }
                lock.withLock { cached = nil }
            }
            let (target, address) = try await resolver()
            // A request cancelled while it resolved caches and dispatches nothing
            // (verify R7, Codex).
            try Task.checkCancellation()
            if case .resolvedTab(let window, let tab, _, _) = target, let address {
                // --first-match takes one of several tabs without an error. Another address is the only sign that it is
                // another tab: a tab that opened a page shows one too, and a tab that only moved does not. The note names
                // no address, because a page chooses it.
                if let last = lock.withLock({ last }), last.args == key, last.address != address {
                    firstMatchNote?("note: --first-match: the first match now shows another address than before, so it can be another tab. The next steps use tab \(tab) of window id \(window); before it was tab \(last.tab) of window id \(last.window).\n")
                }
                lock.withLock { last = (key, window, tab, address) }
            }
            if case .resolvedTab(let window, let tab, .some, let profile) = target, let address {
                let shown = SafariBridge.TargetDocument.resolvedTab(
                    windowID: window, tabInWindow: tab, rematch: .exact(address), profile: profile)
                lock.withLock { cached = (key, target, shown) }
            }
            return target
        }
    }

    /// Phase 1 commands this dispatcher handles directly. v2.0 ships the
    /// most-common read commands; v2.1 adds `get text` and `get source`
    /// which are also pure-read (no Safari state mutation). #219 adds the commands that are one
    /// JavaScript call whose script and result handling the CLI command shares with this dispatcher
    /// (`perform` / `StorageScripts`): `click`, `fill`, `type`, `press` and the `storage` subcommands.
    /// `wait` (a polling loop with its own timeout) and `snapshot` (chunked reads and options) are not
    /// here: a script that has one still runs as one child process per step, but for a plain delay
    /// (`SubprocessStepDispatcher.localWait`).
    /// #494: whether a step of this path changes the page, or runs the caller's code in it.
    static func changesThePage(cmd: String, args: [String]) -> Bool {
        let words = cmd.split(separator: " ").map(String.init) + args // `storage local` can have its verb in `args`
        return switch words[0] {
        case "js", "click", "fill", "type", "press": true
        case "storage": words.count < 3 || words[2] != "get"
        default: false
        }
    }

    static let supportedCommands: Set<String> = [
        "js",
        "documents",
        "get url",
        "get title",
        "get text",
        "get source",
        "click",
        "fill",
        "type",
        "press",
        "storage local get",
        "storage local set",
        "storage local remove",
        "storage local clear",
        "storage session get",
        "storage session set",
        "storage session remove",
        "storage session clear",
    ]

    /// Whether `cmd` is one of the in-process commands. Not enough to run a step in-process:
    /// see `runsInProcess`, which also looks at the arguments (#220).
    static func isSupported(_ cmd: String) -> Bool {
        supportedCommands.contains(cmd)
    }

    /// #220: whether a step is one this dispatcher runs *exactly* as the CLI command would.
    /// The command being supported is not enough — the dispatcher reads only the target flags,
    /// so anything else on the step (a selector for `get text`, `--file` for `js`, a stray
    /// positional, a step-level `--first-match` with no target flag of its own) it would ignore
    /// or misread while a child process running the CLI command honours or rejects it. A step
    /// outside this closed list of shapes is run by a child process, and so is the whole script
    /// (the client pre-flights with this; the dispatcher enforces it too, before resolving).
    ///
    /// `text` is what a script wrote behind `--`: arguments that are no options, whatever they begin with (#493). Only a
    /// caller that has taken the `--` out gives them; a step that still has one is not of these shapes.
    static func runsInProcess(cmd: String, args: [String], text: [String] = []) -> Bool {
        guard supportedCommands.contains(cmd) else { return false }
        // A target flag needs a value that is not another option: a child's parser reads
        // `--url --first-match` as a flag missing its value, while `stripTargetFlags` here would
        // take `--first-match` for the value.
        var index = 0
        while index < args.count {
            if TargetOptions.targetFlagNames.contains(args[index]) {
                guard index + 1 < args.count, !args[index + 1].hasPrefix("-") else { return false }
                index += 2
            } else {
                index += 1
            }
        }
        let hasTargetFlag = args.contains { TargetOptions.targetFlagNames.contains($0) }
        if args.contains("--first-match"), !hasTargetFlag { return false }
        let front = stripTargetFlags(args), rest = front + text
        let hasNoOption = !front.contains { $0.hasPrefix("-") }
        switch cmd {
        case "js":
            // Exactly the code; text that starts like an option is misread by a child's parser.
            return rest.count == 1 && hasNoOption
        case "documents":
            // In-process is always JSON, and so is a `documents` child under exec (#220).
            return rest.isEmpty || rest == ["--json"]
        case "press":
            // As below, and the key must have a name: an empty key or one made only of `+` is reported
            // by the CLI command's own error, so a child process runs it.
            return rest.count == 1 && hasNoOption && rest[0].contains { $0 != "+" }
        case "click", "storage local get", "storage local remove",
             "storage session get", "storage session remove":
            // Exactly one positional; a value that starts like an option is misread by a child's parser (#219).
            return rest.count == 1 && hasNoOption
        case "fill", "type", "storage local set", "storage session set":
            return rest.count == 2 && hasNoOption
        default:
            return rest.isEmpty
        }
    }

    func dispatch(
        cmd: String,
        args: [String],
        sharedTargetArgs: [String]
    ) async throws -> String {
        try await dispatch(cmd: cmd, args: args, text: [], sharedTargetArgs: sharedTargetArgs)
    }

    func dispatch(cmd: String, args: [String], text: [String], sharedTargetArgs: [String]) async throws -> String {
        // Cancelled before the step starts: nothing is resolved or dispatched for it.
        try Task.checkCancellation()
        BlockingDialogGate.shared.beginCommand()
        // #226: a `js` step is one logical `js` command, which `JSCommand` runs inside a single-probe
        // allowance (#181): at most one real dialog probe, and a timeout reports the original error
        // instead of a second inspection. That allowance is around the resolution of the target too, so it
        // is opened here, per step (`beginCommand` above already gives each step its own
        // evidence and budget). The other in-process commands never had it as their own processes.
        if cmd == "js" {
            return try await BlockingDialogGate.withSingleProbe {
                try await self.runStep(cmd: cmd, args: args, text: text, sharedTargetArgs: sharedTargetArgs)
            }
        }
        return try await runStep(cmd: cmd, args: args, text: text, sharedTargetArgs: sharedTargetArgs)
    }

    private func runStep(cmd: String, args: [String], text: [String], sharedTargetArgs: [String]) async throws -> String {

        // Reconstruct the per-step target. If the step has its own
        // target flags, those override; otherwise use the shared exec
        // target args. We parse the args back into a `TargetOptions`
        // so we can call the SafariBridge resolver directly.
        let stepHasTargetFlag = args.contains { TargetOptions.targetFlagNames.contains($0) }
        let effectiveTargetArgs = stepHasTargetFlag
            ? Self.extractTargetArgs(args)
            : sharedTargetArgs
        let cmdArgs = Self.stripTargetFlags(args) + text

        // A step that cannot run in-process must not pay for a resolution
        // first, nor report a resolution error instead of its own (verify R2).
        guard Self.supportedCommands.contains(cmd) else { throw ScriptDispatchError.unsupportedInExec(cmd) }
        guard Self.runsInProcess(cmd: cmd, args: args, text: text) else {
            throw ScriptDispatchError.unsupportedArguments(cmd)
        }

        // Reuse only the parsed flags. Pinning, URL revalidation and the
        // command-specific background checks still run below.
        let target = try sharedOptions(for: effectiveTargetArgs, hasOverride: stepHasTargetFlag)
            ?? Self.parseTargetOptions(from: effectiveTargetArgs)
        // #170: resolve to a concrete target (a `--url` / `--document` target
        // becomes an identity-anchored `.resolvedTab` with its URL guard and
        // bounded retry, #79). Steps without their own target flags share one
        // resolution per exec run. The resolution now also honours `--profile`,
        // which this path parsed but never handed to the bridge (#60 intent).
        // #354: a step's own `--window N` is resolved to its window id at the start of that step. The
        // exec-level arguments usually arrive pinned: `ExecCommand.execute` read the id once, before the run
        // was routed, so they read `--window-id W`. `sharedWindowPin` settles them once per request, on the
        // first step that needs them (unless the request already did): a `--window N` gets one more attempt,
        // and an id under `--profile` is checked against it, because arguments from another process are not
        // proof of the profile.
        let resolveConcrete = { (options: TargetOptions) in
            try await SafariBridge.resolveWithAddress(
                options.resolve(), firstMatch: options.firstMatch,
                warnWriter: tellsOfSeveralMatches ? { DaemonRequestContext.current?.emit($0) } : nil, profile: options.resolveProfile())
        }
        // #494: a step that names no tab, in a run that names none either. A subprocess step asks for itself.
        if cmd != "documents" {
            try await BackgroundTabs.check(target, for: Self.changesThePage(cmd: cmd, args: cmdArgs) ? .changes : .reads,
                                           warn: { DaemonRequestContext.current?.emit($0) })
        }
        let resolved = cmd == "documents" ? target.resolve()
            // `js` looks its window up once, so the note that it is looked up at each step is not for it (#283).
            : stepHasTargetFlag ? try await resolveConcrete(target.pinWindowAtStart(for: .stepsDecide, note: cmd == "js" ? { _ in } : nil)).target
            : try await sharedResolution.resolve(args: effectiveTargetArgs, firstMatchNote: target.firstMatch ? { DaemonRequestContext.current?.emit($0) } : nil, {
                // A dispatcher for one step (that of a step with a secret) settles it for this step alone.
                try await resolveConcrete(sharedWindowPin.options(for: effectiveTargetArgs, target, note: cmd == "js" && tellsOfSeveralMatches ? { _ in } : nil))
            })
        // A step with its own target flags resolves outside the shared object, and a resolver that
        // finishes after the request was cancelled still returns a target: check again before the
        // command runs, so no command's AppleScript follows a cancellation.
        try Task.checkCancellation()
        // #510: a window without an id is a number of Safari's own by now, not to be counted within the profile again.
        let within = SafariBridge.profile(target.resolveProfile(), for: resolved, foundBy: target.resolve())

        switch cmd {
        case "js":
            // `runsInProcess` has already required exactly one argument; this stays a refusal with
            // the same code as every other shape the dispatcher does not run, were that list loosened.
            guard let code = cmdArgs.first else {
                throw ScriptDispatchError.unsupportedArguments(cmd)
            }
            // As the command runs it (#283): Safari takes a bare script for a program, where `return` is an error, and it
            // answers an error with nothing. `resolved` was checked against a `--profile` when it was settled.
            let say: @Sendable (String) -> Void = { DaemonRequestContext.current?.emit($0) }
            let given = (target: target.resolve(), profile: target.resolveProfile()), tellOfTheOther = tellsOfSeveralMatches ? say : nil
            let value = try await JSCommand.$note.withValue(say) {
                try await PageVisibilityWatch.$warn.withValue(say) {
                    try await PageVisibilityWatch.reading {
                        try await JSCommand.value(of: code, in: resolved, given: given, firstMatch: target.firstMatch, warnWriter: tellOfTheOther)
                    }
                }
            }
            return (value ?? "").trimmingCharacters(in: .newlines)   // as from a process of its own

        case "click":
            guard cmdArgs.count == 1 else { throw ScriptDispatchError.unsupportedArguments(cmd) }
            try await ClickCommand.perform(
                selector: cmdArgs[0], target: resolved, firstMatch: target.firstMatch,
                warnWriter: nil, profile: within)
            return ""

        case "fill":
            guard cmdArgs.count == 2 else { throw ScriptDispatchError.unsupportedArguments(cmd) }
            try await FillCommand.perform(
                selector: cmdArgs[0], text: cmdArgs[1], target: resolved, firstMatch: target.firstMatch,
                warnWriter: nil, profile: within)
            return ""

        case "type":
            guard cmdArgs.count == 2 else { throw ScriptDispatchError.unsupportedArguments(cmd) }
            try await TypeCommand.perform(
                selector: cmdArgs[0], text: cmdArgs[1], target: resolved, firstMatch: target.firstMatch,
                warnWriter: nil, profile: within)
            return ""

        case "press":
            guard cmdArgs.count == 1 else { throw ScriptDispatchError.unsupportedArguments(cmd) }
            try await PressCommand.perform(
                key: cmdArgs[0], target: resolved, firstMatch: target.firstMatch,
                warnWriter: nil, profile: within)
            return ""

        case "storage local get", "storage local set", "storage local remove", "storage local clear",
             "storage session get", "storage session set", "storage session remove", "storage session clear":
            // The same script as the CLI subcommand (`StorageScripts`); only `get` has a value to return.
            let parts = cmd.split(separator: " ").map(String.init)
            let area = parts[1] == "local" ? "localStorage" : "sessionStorage"
            let script: String
            switch (parts[2], cmdArgs.count) {
            case ("get", 1): script = StorageScripts.get(area, key: cmdArgs[0])
            case ("set", 2): script = StorageScripts.set(area, key: cmdArgs[0], value: cmdArgs[1])
            case ("remove", 1): script = StorageScripts.remove(area, key: cmdArgs[0])
            case ("clear", 0): script = StorageScripts.clear(area)
            default: throw ScriptDispatchError.unsupportedArguments(cmd)
            }
            guard parts[2] == "get" else {
                try await SafariBridge.carryOut(script, target: resolved, firstMatch: target.firstMatch, warnWriter: nil, profile: within)
                return ""
            }
            return try await SafariBridge.value(
                of: script, target: resolved, firstMatch: target.firstMatch, warnWriter: nil, profile: within)

        case "get url":
            return try await SafariBridge.getCurrentURL(
                target: resolved,
                firstMatch: target.firstMatch,
                warnWriter: nil
            )

        case "get title":
            return try await SafariBridge.getCurrentTitle(
                target: resolved,
                firstMatch: target.firstMatch,
                warnWriter: nil
            )

        case "get text":
            // Same two steps as `GetText.run` (#220): native text first; a page whose native
            // text is empty is read through its innerText, in chunks for a large page.
            var tab = resolved
            let native = try await SafariBridge.getCurrentText(
                following: &tab,
                firstMatch: target.firstMatch,
                warnWriter: nil
            )
            guard native.isEmpty else { return native }
            return try await SafariBridge.doJavaScriptLarge("document.body.innerText", target: tab, firstMatch: target.firstMatch)

        case "get source":
            return try await SafariBridge.getCurrentSource(
                target: resolved,
                firstMatch: target.firstMatch,
                warnWriter: nil
            )

        case "documents":
            // Reuse the existing JSON encoder used by `documents --json`, and
            // its --profile filter (#47), which this path used to skip (verify R3).
            let profile = target.resolveProfile()
            let documents = try await SafariBridge.listAllDocuments().filter { profile == nil || $0.profile == profile }
            guard !documents.isEmpty else { return "[]" }
            let observation = WindowDialogObservation.capture()
            DocumentsCommand.emitDialogWarning(DocumentsCommand.dialogWarnings(commandName: "documents",
                statuses: documents.map { observation.status(for: $0.windowID) }, includeLegend: false))
            let array = DocumentsCommand.jsonRows(documents, observation: observation,
                visibility: await PageVisibility.states(of: documents, observation: observation))
            let data = try JSONSerialization.data(
                withJSONObject: array,
                options: [.prettyPrinted, .sortedKeys]
            )
            return String(data: data, encoding: .utf8) ?? "[]"

        default:
            // Outside the v2.0 supported set — surface via the standard
            // `unsupportedInExec` so the client knows it can fall back
            // to subprocess dispatch for this script.
            throw ScriptDispatchError.unsupportedInExec(cmd)
        }
    }

    // MARK: - Helpers

    /// Pull out only the `--url` / `--window` / `--tab` / etc. pairs
    /// from args. Used when a step has its own target overrides.
    static func extractTargetArgs(_ args: [String]) -> [String] {
        var out: [String] = []
        var i = 0
        while i < args.count {
            let a = args[i]
            if TargetOptions.targetFlagNames.contains(a) {
                out.append(a)
                if i + 1 < args.count {
                    out.append(args[i + 1])
                    i += 2
                } else {
                    i += 1
                }
            } else if a == "--first-match" {
                out.append(a)
                i += 1
            } else {
                i += 1
            }
        }
        return out
    }

    /// Drop the `--url` / `--window` / `--tab` / etc. pairs from args
    /// so the remaining list is the command-positional + non-target flags.
    static func stripTargetFlags(_ args: [String]) -> [String] {
        var out: [String] = []
        var i = 0
        while i < args.count {
            let a = args[i]
            if TargetOptions.targetFlagNames.contains(a) {
                // Skip flag and its value
                i += 2
            } else if a == "--first-match" {
                i += 1
            } else {
                out.append(a)
                i += 1
            }
        }
        return out
    }

    /// Parse a list of `--url …` / `--window …` / etc. flag pairs back
    /// into a `TargetOptions` instance using ArgumentParser. The empty
    /// list produces a default `TargetOptions` (front window).
    static func parseTargetOptions(from args: [String]) throws -> TargetOptions {
        return try TargetOptions.parse(args)
    }
}
