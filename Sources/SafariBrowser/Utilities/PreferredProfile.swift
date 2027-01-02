import ArgumentParser
import Foundation

/// The Safari profile that commands use when they are given no `--profile` (#554): the variable, else the file of the
/// person. A closed list, in this order; the flag wins over both.
struct PreferredProfile: Equatable, Sendable {
    enum Source: Equatable, Sendable {
        case environment, file(String)
        /// The `--profile` of the script that this command is a step of.
        case run
    }

    enum Setting: Equatable, Sendable {
        case none
        case named(PreferredProfile)
        /// It is there and cannot be used. A command that would need it stops: all profiles are not what was asked for.
        case unusable(String)
    }

    let name: String
    let source: Source

    static let key = "SAFARI_BROWSER_PROFILE"
    static let fileKey = "profile"
    /// Where a script has the profile from that it hands to the process of a step: the path of the file, or `--profile`, behind
    /// the number of its own process. From anybody but the parent it says nothing: a person can have set it.
    static let originKey = "SAFARI_BROWSER_PROFILE_ORIGIN"
    private static let runFlag = "--profile", longest = 64 * 1024

    /// What counts for this run. Only `CLIExecution` sets it, from the environment of the command: a test reads nothing
    /// of the person, and the daemon and the MCP server do not put what they were started with on the commands of others.
    @TaskLocal static var setting: Setting = .none

    /// Whether this command was told to go without a preferred profile. A command that it gives for the next step says so too.
    @TaskLocal static var isSwitchedOff = ProcessInfo.processInfo.processName != "xctest" && ProcessInfo.processInfo.environment[key] == ""
    /// What a command begins with that has to run without the preferred profile.
    static let withoutIt = "\(key)= "

    static var current: PreferredProfile? {
        if case .named(let preferred) = setting { return preferred }
        return nil
    }

    /// Refuses a command that has no flag when the setting cannot be used.
    static func requireUsable() throws {
        if case .unusable(let reason) = setting { throw ValidationError(reason) }
    }

    /// The home folder whose file counts. nil under XCTest, where the file of the person must not be read.
    @TaskLocal static var home: URL? = home(inProcess: ProcessInfo.processInfo.processName)

    static func home(inProcess name: String) -> URL? { name == "xctest" ? nil : FileManager.default.homeDirectoryForCurrentUser }

    static func file(in home: URL) -> URL { home.appendingPathComponent(".config/safari-browser/config.json") }

    /// An empty variable is an answer as well: no preferred profile for this command, whatever the file says.
    static func read(environment: [String: String], home: URL? = Self.home, parent: Int32 = getppid()) -> Setting {
        if let name = environment[key] {
            let words = (environment[originKey] ?? "").split(separator: " ", maxSplits: 1).map(String.init)
            let origin = words.count == 2 && words[0] == String(parent) ? words[1] : nil
            guard !name.isEmpty else { return .none }
            if let problem = TargetOptions.problem(ofProfile: name) { return .unusable("\(key) \(problem)") }
            return .named(.init(name: name, source: origin.map { $0 == runFlag ? .run : .file($0) } ?? .environment))
        }
        guard let home else { return .none }
        let path = file(in: home).path, shown = TerminalText.escaped(path, limit: 1024)
        let instead = "Correct the file, or give --profile. With an empty \(key) a command does not read it."
        var info = stat()
        // The one that is judged is the one that is read. A pipe is not waited for.
        let descriptor = open(path, O_RDONLY | O_NONBLOCK | O_CLOEXEC)
        guard descriptor >= 0 else {
            let code = errno
            // Nothing is there only when nobody put anything there: a link that leads nowhere, the file's own or that of
            // its folder, and a file in the place of the folder are a setting that is broken.
            var there = stat()
            let broken = [path, URL(fileURLWithPath: path).deletingLastPathComponent().path, home.appendingPathComponent(".config").path]
                .first { lstat($0, &there) == 0 && ($0 == path || stat($0, &info) != 0 || info.st_mode & S_IFMT != S_IFDIR) }
            return code == ENOENT && broken == nil ? .none
                : .unusable("\(shown) cannot be read: \(String(cString: strerror(code)))\(broken.map { $0 == path ? "" : " (see \(TerminalText.escaped($0, limit: 1024)))" } ?? ""). \(instead)")
        }
        let file = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        guard fstat(descriptor, &info) == 0, info.st_mode & S_IFMT == S_IFREG else { return .unusable("\(shown) is not a file. \(instead)") }
        guard let data = try? file.read(upToCount: longest + 1) ?? Data() else { return .unusable("\(shown) cannot be read. \(instead)") }
        guard data.count <= longest else { return .unusable("\(shown) is longer than \(longest / 1024) KB. \(instead)") }
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return .unusable("\(shown) is not a JSON object such as {\"\(fileKey)\": \"Work\"}. \(instead)")
        }
        // A mistyped key would else mean every profile, without a word.
        let unknown = object.keys.filter { $0 != fileKey }.sorted()
        guard unknown.isEmpty else {
            return .unusable("\(shown) has a key that is not known: \(TerminalText.escaped(unknown.joined(separator: ", "), limit: 120)). The only one is \"\(fileKey)\". \(instead)")
        }
        guard let value = object[fileKey] else { return .none }
        guard let name = value as? String else { return .unusable("\"\(fileKey)\" in \(shown) is not a text. \(instead)") }
        // Of two profiles the parser takes one and says nothing of the other.
        guard isOneMember(data) else { return .unusable("\(shown) names a profile more than once. \(instead)") }
        if let problem = TargetOptions.problem(ofProfile: name) { return .unusable("\"\(fileKey)\" in \(shown) \(problem) \(instead)") }
        return .named(.init(name: name, source: .file(path)))
    }

    /// Whether the object, which has no other key and no other value than a text, has at most one member: outside of the
    /// texts a comma then stands nowhere.
    private static func isOneMember(_ json: Data) -> Bool {
        var isText = false, isEscaped = false
        for byte in json {
            if isEscaped { isEscaped = false } else if isText, byte == UInt8(ascii: "\\") { isEscaped = true }
            else if byte == UInt8(ascii: "\"") { isText.toggle() } else if byte == UInt8(ascii: ","), !isText { return false }
        }
        return true
    }

    /// The same for a message.
    var place: String { TerminalText.escaped(origin, limit: 1024) }

    /// Where it comes from.
    var origin: String {
        switch source {
        case .environment: return Self.key
        case .file(let path): return path
        case .run: return Self.runFlag
        }
    }

    /// The line in front of an error that says that no window or tab was found, where the error of a step leaves it out: the person did not type the profile.
    var note: String {
        "note: only the windows of the profile \"\(TerminalText.escaped(name, limit: 1024))\" were looked at, because \(place) names it. "
            + "--profile takes another one for this command, and an empty \(Self.key) takes all.\n"
    }

    /// The line for a command that found nothing, unless a `--profile` was given to it or to its script.
    static func noteOnNothing(flag: Bool) -> String? {
        guard let current, current.source != .run, !flag else { return nil }
        return current.note
    }

    /// Whether `error` is one of a target that was not found, and the profile did not come from a flag.
    static func note(after error: Error, arguments: [String]) -> String? {
        switch error {
        case SafariBrowserError.documentNotFound, SafariBrowserError.dialogScopeNotFound: return noteOnNothing(flag: hasFlag(arguments))
        default: return nil
        }
    }

    /// The same for the steps that ran in one process, here or in the daemon. The process of a step says it itself.
    static func note(afterResults json: String, of steps: [ScriptStep]) -> String? {
        note(afterRows: StepResult.decodeRows(json), of: steps)
    }

    static func note(afterResults results: [StepResult], of steps: [ScriptStep]) -> String? {
        guard let warning = noteOnNothing(flag: false) else { return nil }
        return results.contains { result in
            guard result.errorCode == "documentNotFound", steps.indices.contains(result.step) else { return false }
            let step = steps[result.step]
            return !hasFlag(step.cmd.split(separator: " ").map(String.init) + step.args)
        } ? warning : nil
    }

    static func note(afterRows rows: [Any], of steps: [ScriptStep]) -> String? {
        guard let results = rows as? [[String: Any]] else { return nil }
        let missed = results.contains { result in
            guard let index = result["step"] as? Int, steps.indices.contains(index),
                  (result["error"] as? [String: Any])?["code"] as? String == "documentNotFound" else { return false }
            return !hasFlag(steps[index].cmd.split(separator: " ").map(String.init) + steps[index].args)
        }
        return missed ? noteOnNothing(flag: false) : nil
    }

    /// Whether `--profile` is among the words of a command. After `--` everything is text.
    static func hasFlag(_ words: [String]) -> Bool {
        words.prefix { $0 != "--" }.contains { $0 == "--profile" || $0.hasPrefix("--profile=") }
    }

    // MARK: Scripts

    /// What counts for the steps of a script: the `--profile` of the run, else what counts for the run. A step that names a
    /// tab gives up all target flags of the run, and would look in every profile, or in the preferred one when the run was
    /// given another. Without a setting nothing changes.
    ///
    /// It is no word of the step. There it would be replaced like the script's own words, could be read as an option, and
    /// would come before anybody knows which flags the step has when its values are in it.
    static func forSteps(of target: TargetOptions) -> Setting {
        guard setting != .none, let flag = target.profileFlag else { return setting }
        return .named(.init(name: flag, source: .run))
    }

    /// The same for the process of a step. Also "none" is said: the file can have changed since the script began.
    static var variables: [String: String] {
        switch setting {
        case .none: return [key: "", originKey: ""]
        case .named(let preferred): return [key: preferred.name, originKey: preferred.source == .environment ? "" : "\(getpid()) \(preferred.origin)"]
        case .unusable: return [:]
        }
    }

    /// The steps for the daemon, which knows no setting: there the profile is a word. nil when it cannot be one, and for
    /// a list of the tabs: an empty one does not say whether tabs of other profiles were left out, and the process of the
    /// step does.
    static func forDaemon(_ steps: [ScriptStep], of target: TargetOptions) -> [ScriptStep]? {
        guard case .named(let preferred) = forSteps(of: target) else { return steps }
        guard !preferred.name.contains("$"), !preferred.name.hasPrefix("-") else { return nil }
        guard preferred.source == .run || !steps.contains(where: { $0.cmd.split(separator: " ").first == "documents" }) else { return nil }
        return steps.map { step in
            guard CommandDispatch.namesTarget(cmd: step.cmd, args: step.args), !hasFlag(step.cmd.split(separator: " ").map(String.init) + step.args) else { return step }
            var scoped = step
            scoped.args += [runFlag, preferred.name] // a step with `--` does not run there
            return scoped
        }
    }
}
