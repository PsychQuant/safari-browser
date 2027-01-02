import ArgumentParser
import Foundation

struct ScriptCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "script",
        abstract: "Run, list, show and save scripts that have a name",
        discussion: """
        A script is the JSON of `exec`, with a description and parameters if it has some:

          {"description": "…", "params": {"id": {"pattern": "[0-9]{6}"}},
           "steps": [{"cmd": "fill", "args": ["#id", "$id"]}]}

        A name is looked for in .safari-browser/scripts at the top of the repository, then in
        ~/.config/safari-browser/scripts. --dir names one folder, and then only that is used.
        """,
        subcommands: [Run.self, List.self, Show.self, Save.self])

    struct Folder: ParsableArguments {
        @Option(name: .long, help: "Look only in this folder, for example the scripts of a plugin")
        var dir: String?
        var library: ScriptLibrary { ScriptLibrary(directory: dir) }

        /// An empty one, as from a variable that is not set, would be the working directory.
        func validate() throws {
            guard dir?.isEmpty != true else { throw ValidationError("--dir needs a folder.") }
        }
    }

    struct Run: AsyncParsableCommand {
        static let configuration = CommandConfiguration(
            abstract: "Run a script by its name",
            discussion: "Prints the results of the steps as `exec` does. The exit code is 1 when a step ended the run.")

        @Argument(help: "Name of the script") var name: String
        @Option(name: .long, help: "Value of a parameter, as name=value (repeatable)") var arg: [String] = []
        @Option(name: .long, help: "Value of a parameter from an environment variable, as name=VARIABLE (repeatable); it is in no argument of a process, and the output has (secret) in its place, but not in the place of a form that the page made of it, such as %20 for a space, or of a part of it, such as the 40 characters of a field that `snapshot` shows")
        var argEnv: [String] = []
        @Option(name: .long, help: "Maximum number of steps allowed in one invocation") var maxSteps: Int = ScriptInterpreter.defaultMaxSteps
        @OptionGroup var folder: Folder
        @OptionGroup var target: TargetOptions

        func validate() throws {
            // `exec` puts the marker around a whole run only when the daemon runs it, which never happens here.
            guard target.markTabResolved(env: [:]) == .off else {
                throw ValidationError("--mark-tab and --mark-tab-persist are not applied to a script.")
            }
        }

        func run() async throws {
            try await finish { try await execute(library: folder.library, environment: ProcessInfo.processInfo.environment) }
        }

        /// The results are printed also when a step ended the run, and then the exit code says so.
        func finish(output: (String) -> Void = { print($0) }, _ run: () async throws -> (output: String, stopped: Bool)) async throws {
            let (text, stopped) = try await run()
            output(text)
            if stopped { throw ExitCode.failure }
        }

        /// The run without what surrounds it, so that a test sees every process it starts and all that it says.
        func execute(library: ScriptLibrary, environment: [String: String], processes: ScriptProcesses = ScriptProcesses(),
                     note: @escaping ScriptProcesses.Note = { FileHandle.standardError.write(Data($0.utf8)) }) async throws -> (output: String, stopped: Bool) {
            let entry = try library.find(name)
            if !entry.alsoAt.isEmpty {
                let others = entry.alsoAt.map(\.rawValue).joined(separator: ", ")
                note("note: running the \(entry.location.rawValue) script \(entry.file.path); there is one with this name in: \(others).\n")
            }
            // The flags are usage errors. The variable is inherited by the process of each step, so a script runs with it.
            if target.markTabResolved(env: environment) != .off {
                note("note: the tab-ownership marker (SAFARI_BROWSER_MARK_TAB) is not applied around a script. A `click` step marks its tab for its own duration, unless it has a secret in it.\n")
            }
            let script = try NamedScript(Data(contentsOf: entry.file), maxSteps: maxSteps)
            try ExecCommand.checkPacing(of: script.steps, environment: environment)
            let given = try script.values(arguments: arg, fromEnvironment: argEnv, environment: environment)
            let secrets = try await script.check(given)
            let target = ExecCommand.usesExecLevelTarget(script.steps, marked: false) ? try await self.target.pinWindowAtStart(for: .stepsDecide) : self.target
            return try await PreferredProfile.$setting.withValue(PreferredProfile.forSteps(of: target)) {
                let results = try await URLText.$secretsOut.withValue(secrets.redactedInAddress) {
                    try await ScriptInterpreter(
                        maxSteps: maxSteps, dispatcher: SecretStepDispatcher(secrets: secrets, processes: processes, note: note, environment: environment),
                        values: given.values, redact: secrets.redacted).runSteps(script.steps, target: target, conditions: script.conditions)
                }
                let safe = secrets.redacted(results)
                let output = StepResult.encodeArray(safe)
                if let line = PreferredProfile.note(afterResults: safe, of: script.steps) { note(secrets.redacted(line)) }
                return (output, Self.stopped(script.steps, results))
            }
        }

        /// Whether a step ended the run: its error with `onError: abort`, or a check of it that failed.
        static func stopped(_ steps: [ScriptStep], _ results: [StepResult]) -> Bool {
            guard let last = results.last, last.status == .error, steps.indices.contains(last.step) else { return false }
            return steps[last.step].onError == .abort || ScriptInterpreter.checkCodes.contains(last.errorCode ?? "")
        }
    }

    struct List: AsyncParsableCommand {
        static let configuration = CommandConfiguration(abstract: "List the scripts: name, place, description, parameters")
        @Flag(name: .long, help: "Print JSON, with the path and the rules of each parameter") var json = false
        @OptionGroup var folder: Folder

        func run() async throws { try list(folder.library) }

        func list(_ library: ScriptLibrary) throws {
            let entries = try library.list()
            if json { print(ScriptLibrary.json(entries)) } else { entries.forEach { print($0.line) } }
        }
    }

    struct Show: AsyncParsableCommand {
        static let configuration = CommandConfiguration(abstract: "Print a script without running it")
        @Argument(help: "Name of the script") var name: String
        @OptionGroup var folder: Folder

        func run() async throws { try show(in: folder.library) }

        /// The bytes of the file go to stdout as they are, so that it can be saved from there: a script can be in UTF-16
        /// (#570). Where it is goes to stderr.
        func show(in library: ScriptLibrary, output: (Data) -> Void = { FileHandle.standardOutput.write($0) }) throws {
            let entry = try library.find(name), file = try Data(contentsOf: entry.file)
            FileHandle.standardError.write(Data("\(entry.location.rawValue): \(entry.file.path)\n".utf8))
            output(file)
        }
    }

    struct Save: AsyncParsableCommand {
        static let configuration = CommandConfiguration(abstract: "Check a script and save it under a name")
        @Argument(help: "Name of the script") var name: String
        @Option(name: .long, help: "Path of the JSON file") var script: String
        @Option(name: .long, help: "Where to save it: project (the repository) or global (every project of yours)",
                transform: { text in
                    guard let place = ScriptLibrary.Location(rawValue: text), place != .directory else { throw ValidationError("--to takes project or global.") }
                    return place
                })
        var to: ScriptLibrary.Location
        @Flag(name: .long, help: "Replace a script that has this name") var force = false

        func run() async throws { try save(in: ScriptLibrary()) }

        /// Prints the path of the file that was saved.
        func save(in library: ScriptLibrary) throws {
            let path = (script as NSString).expandingTildeInPath
            guard FileManager.default.fileExists(atPath: path) else { throw SafariBrowserError.fileNotFound(script) }
            print(try library.save(Data(contentsOf: URL(fileURLWithPath: path)), as: name, to: to, force: force).path)
        }
    }
}
