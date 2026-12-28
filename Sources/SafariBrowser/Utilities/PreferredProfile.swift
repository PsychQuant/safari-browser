import ArgumentParser
import Foundation

/// The Safari profile that commands use when they are given no `--profile` (#554): the variable, else the file of the
/// person. A closed list, in this order; the flag wins over both.
struct PreferredProfile: Equatable, Sendable {
    enum Source: Equatable, Sendable { case environment, file(String) }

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

    /// What counts for this run. Only `CLIExecution` sets it, from the environment of the command: a test reads nothing
    /// of the person, and the daemon and the MCP server do not put what they were started with on the commands of others.
    @TaskLocal static var setting: Setting = .none

    static var current: PreferredProfile? {
        if case .named(let preferred) = setting { return preferred }
        return nil
    }

    /// Refuses a command that has no flag when the setting cannot be used.
    static func requireUsable() throws {
        if case .unusable(let reason) = setting { throw ValidationError(reason) }
    }

    /// The home folder whose file counts. nil under XCTest, where the file of the person must not be read.
    @TaskLocal static var home: URL? = ProcessInfo.processInfo.processName == "xctest" ? nil
        : FileManager.default.homeDirectoryForCurrentUser

    static func file(in home: URL) -> URL { home.appendingPathComponent(".config/safari-browser/config.json") }

    /// An empty variable is an answer as well: no preferred profile for this command, whatever the file says.
    static func read(environment: [String: String], home: URL? = Self.home) -> Setting {
        if let name = environment[key] {
            guard !name.isEmpty else { return .none }
            if let problem = TargetOptions.problem(ofProfile: name) { return .unusable("\(key) \(problem)") }
            return .named(.init(name: name, source: .environment))
        }
        guard let home else { return .none }
        let path = file(in: home).path
        let instead = "Correct the file, or give --profile. With an empty \(key) a command does not read it."
        var info = stat()
        // Also a link that leads nowhere is a file that someone put there.
        guard lstat(path, &info) == 0 else {
            let code = errno
            return code == ENOENT || code == ENOTDIR ? .none
                : .unusable("\(path) cannot be read: \(String(cString: strerror(code))). \(instead)")
        }
        guard let data = FileManager.default.contents(atPath: path) else { return .unusable("\(path) cannot be read. \(instead)") }
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return .unusable("\(path) is not a JSON object such as {\"\(fileKey)\": \"Work\"}. \(instead)")
        }
        // A mistyped key would else mean every profile, without a word.
        let unknown = object.keys.filter { $0 != fileKey }.sorted()
        guard unknown.isEmpty else {
            return .unusable("\(path) has a key that is not known: \(TerminalText.escaped(unknown.joined(separator: ", "), limit: 120)). The only one is \"\(fileKey)\". \(instead)")
        }
        guard let value = object[fileKey] else { return .none }
        guard let name = value as? String else { return .unusable("\"\(fileKey)\" in \(path) is not a text. \(instead)") }
        if let problem = TargetOptions.problem(ofProfile: name) { return .unusable("\"\(fileKey)\" in \(path) \(problem) \(instead)") }
        return .named(.init(name: name, source: .file(path)))
    }

    /// Where it comes from, for a message.
    var origin: String {
        switch source {
        case .environment: return Self.key
        case .file(let path): return path
        }
    }

    /// The line after an error that says that no window or tab was found: the person did not type the profile.
    var note: String {
        "note: only the windows of the profile \"\(TerminalText.escaped(name, limit: 254))\" were looked at, because \(origin) names it. "
            + "--profile takes another one for this command, and an empty \(Self.key) takes all.\n"
    }

    /// Whether `error` is one of a target that was not found, and the profile did not come from a flag.
    static func note(after error: Error, arguments: [String]) -> String? {
        guard let current, !hasFlag(arguments) else { return nil }
        switch error {
        case SafariBrowserError.documentNotFound, SafariBrowserError.dialogScopeNotFound: return current.note
        default: return nil
        }
    }

    /// Whether `--profile` is among the words of a command. After `--` everything is text.
    static func hasFlag(_ words: [String]) -> Bool {
        words.prefix { $0 != "--" }.contains { $0 == "--profile" || $0.hasPrefix("--profile=") }
    }

    /// The steps of a script that name a tab but no profile get the one of the run. Such a step gives up all target flags
    /// of the run, and would look in every profile when it runs in the daemon, or in the preferred one when the run
    /// was given another. Without a setting nothing changes.
    static func scoped(_ steps: [ScriptStep], to target: TargetOptions) -> [ScriptStep] {
        guard current != nil, let profile = target.profile else { return steps }
        return steps.map { step in
            let words = step.cmd.split(separator: " ").map(String.init) + step.args
            guard CommandDispatch.namesTarget(cmd: step.cmd, args: step.args), !hasFlag(words) else { return step }
            var scoped = step
            scoped.args.insert(contentsOf: ["--profile", profile], at: step.args.firstIndex(of: "--") ?? step.args.endIndex)
            return scoped
        }
    }
}
