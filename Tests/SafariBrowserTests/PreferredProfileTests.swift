import ArgumentParser
import Foundation
import XCTest
@testable import SafariBrowser

/// #554: the profile that commands use when they are given no `--profile`.
final class PreferredProfileTests: XCTestCase, @unchecked Sendable {
    private var home = URL(fileURLWithPath: "/")

    override func setUpWithError() throws {
        home = FileManager.default.temporaryDirectory.appendingPathComponent("preferred-profile-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
    }

    override func tearDown() { try? FileManager.default.removeItem(at: home) }

    private func write(_ text: String) throws {
        let file = PreferredProfile.file(in: home)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: file)
    }

    private func read(_ environment: [String: String] = [:]) -> PreferredProfile.Setting {
        PreferredProfile.read(environment: environment, home: home)
    }

    private var path: String { PreferredProfile.file(in: home).path }

    private static func variable(_ name: String) -> PreferredProfile.Setting { .named(.init(name: name, source: .environment)) }

    // MARK: Where it is read

    // spectra-scenario: preferred-profile / Where the preferred profile is set / the variable, the file, neither
    func testTheVariableWinsOverTheFile() throws {
        XCTAssertEqual(read(), .none)
        XCTAssertEqual(read([PreferredProfile.key: "Work"]), Self.variable("Work"))
        try write(#"{"profile": "個人"}"#)
        XCTAssertEqual(read(), .named(.init(name: "個人", source: .file(path))))
        XCTAssertEqual(read([PreferredProfile.key: "Work"]), Self.variable("Work"))
        XCTAssertEqual(read([PreferredProfile.key: ""]), .none, "an empty variable turns the file off")
        try write("{}")
        XCTAssertEqual(read(), .none)
        for name in ["Work, Home", #"a\", \"b"#, "a\\\\"] {
            try write(#"{"profile": "\#(name)"}"#)
            guard case .named = read() else { return XCTFail("\(name) is one name: \(read())") }
        }
    }

    // spectra-scenario: preferred-profile / A setting that cannot be used stops the command / files that cannot be used
    func testAFileThatCannotBeUsedIsNoMissingFile() throws {
        for (text, said) in [
            (#"{"profil": "Work"}"#, "a key that is not known: profil"), (#"["Work"]"#, "is not a JSON object"), ("Work", "is not a JSON object"),
            ("", "is not a JSON object"), (#"{"profile": 1}"#, "is not a text"), (#"{"profile": null}"#, "is not a text"), (#"{"profile": ""}"#, "requires a non-empty name"),
            (#"{"profile": "a\u0007"}"#, "contains control characters"),
            (#"{"profile": "Work", "profile": "Home"}"#, "names a profile more than once"), (#"{"profile": "Work", "\u0070rofile": "Work"}"#, "names a profile more than once"),
            (#"{"profile": "a\"", "profile": "Work"}"#, "names a profile more than once"),
        ] {
            try write(text)
            guard case .unusable(let reason) = read() else { XCTFail("\(text) was taken as \(read())"); continue }
            XCTAssertTrue(reason.contains(said), "\(text): \(reason)")
            XCTAssertTrue(reason.contains(path), reason)
            XCTAssertEqual(read([PreferredProfile.key: ""]), .none, "the file is not read")
        }
        try FileManager.default.removeItem(atPath: path)
        try FileManager.default.createSymbolicLink(atPath: path, withDestinationPath: "/nowhere/at/all")
        guard case .unusable = read() else { return XCTFail("a link that leads nowhere was taken for no file") }
        let files = FileManager.default, folder = URL(fileURLWithPath: path).deletingLastPathComponent(), config = folder.deletingLastPathComponent()
        try files.removeItem(at: folder)
        try Data().write(to: folder)
        guard case .unusable(let blocked) = read() else { return XCTFail("a file in the place of the folder was taken for no setting") }
        XCTAssertTrue(blocked.contains("(see \(folder.path))"), blocked)
        try files.removeItem(at: folder)
        XCTAssertEqual(read(), .none, "there is a .config, as on most Macs, and nothing of this program in it")
        try files.createSymbolicLink(atPath: folder.path, withDestinationPath: "/nowhere/at/all")
        guard case .unusable = read() else { return XCTFail("a folder that is a link to nowhere was taken for no setting") }
        try files.removeItem(at: config)
        try Data().write(to: config)
        guard case .unusable = read() else { return XCTFail("a file in the place of .config") }
        try files.removeItem(at: config)
        try write(String(repeating: " ", count: 65 * 1024) + #"{"profile": "Work"}"#)
        guard case .unusable(let long) = read() else { return XCTFail("a long file") }
        XCTAssertTrue(long.contains("is longer than 64 KB"), long)
        try files.removeItem(atPath: path)
        XCTAssertEqual(mkfifo(path, 0o600), 0)
        guard case .unusable = read() else { return XCTFail("a pipe") }
        guard case .unusable = read([PreferredProfile.key: "  "]) else { return XCTFail("a blank name") }
        guard case .unusable(let reason) = read([PreferredProfile.key: "a\u{1b}[31m"]) else { return XCTFail() }
        XCTAssertEqual(reason, "SAFARI_BROWSER_PROFILE contains control characters; use printable Unicode only.")
        guard case .unusable = read([PreferredProfile.key: "a\u{9B}2J"]) else { return XCTFail("one of the second block") }
        // Set by a person, the place says nothing.
        XCTAssertThrowsError(try ClickCommand.parse(["#a", "--profile", "  "]), "blank is as good as empty")
        // Also from the parent, an empty one is none, and one that no flag takes is none that can be used.
        XCTAssertEqual(read([PreferredProfile.key: "", PreferredProfile.originKey: "\(getppid()) --profile"]), .none)
        guard case .unusable = read([PreferredProfile.key: "Work\t", PreferredProfile.originKey: "\(getppid()) --profile"]) else { return XCTFail("a control character") }
        for origin in ["", "--profile", "/h/config.json", "1 --profile", "1 /h/config.json", "\(getppid())"] {
            XCTAssertEqual(read([PreferredProfile.key: "Work", PreferredProfile.originKey: origin]), Self.variable("Work"), "only the parent says where it is from: \(origin)")
        }
    }

    /// A test must not read the file of the person who runs it.
    func testATestReadsNoSettingOfThePerson() {
        XCTAssertNil(PreferredProfile.home)
        XCTAssertEqual(PreferredProfile.home(inProcess: "safari-browser"), FileManager.default.homeDirectoryForCurrentUser, "the program does")
        XCTAssertEqual(PreferredProfile.setting, .none)
    }

    // MARK: What it does to a command

    // spectra-scenario: preferred-profile / A command without --profile uses the preferred one / the flag, the setting, neither
    func testTheFlagWinsOverTheSetting() throws {
        XCTAssertNil(try TargetOptions.parse([]).profile)
        try PreferredProfile.$setting.withValue(Self.variable("Work")) {
            XCTAssertEqual(try TargetOptions.parse([]).profile, "Work")
            XCTAssertEqual(try TargetOptions.parse(["--profile", "Home"]).profile, "Home")
            XCTAssertFalse(try TargetOptions.parse([]).hasExplicitTarget)
            XCTAssertEqual(try DialogScopeOptions.parse([]).profile, "Work")
            XCTAssertEqual(try DialogScopeOptions.parse(["--profile", "Home"]).profile, "Home")
        }
    }

    // spectra-scenario: preferred-profile / A setting that cannot be used stops the command / a command that names a profile runs
    func testASettingThatCannotBeUsedStopsOnlyWhatNeedsIt() throws {
        try PreferredProfile.$setting.withValue(.unusable("the file is broken")) {
            for parse in [{ _ = try TargetOptions.parse([]) }, { _ = try DialogScopeOptions.parse([]) }] {
                XCTAssertThrowsError(try parse()) { XCTAssertTrue(TargetOptions.message(for: $0).contains("the file is broken"), "\($0)") }
            }
            XCTAssertEqual(try TargetOptions.parse(["--profile", "Home"]).profile, "Home")
            XCTAssertNoThrow(try DialogScopeOptions.parse(["--profile", "Home"]))
            XCTAssertNoThrow(try SafariBrowser.parseAsRoot(["history"]))
        }
    }

    /// Runs a whole command line against the stand-in, whose first window is of another profile.
    private func run(_ words: [String], _ environment: [String: String] = [:], on fake: PinFakeSafari) async throws -> (code: Int32, stderr: String) {
        var said = Data()
        let code = try await PreferredProfile.$home.withValue(home) {
            try await fake.drive {
                await CLIExecution.execute(arguments: words, environment: environment, sleep: { _ in }, diagnosticSink: { if $0 == .stderr { said.append($1) } })
            }
        }
        return (code, String(decoding: said, as: UTF8.self))
    }

    /// What a command writes to standard error itself.
    private func stderr(_ body: () async -> Void) async throws -> String {
        let file = home.appendingPathComponent("stderr-\(UUID().uuidString)")
        let descriptor = open(file.path, O_CREAT | O_RDWR, S_IRUSR | S_IWUSR)
        guard descriptor >= 0 else { throw POSIXError(.EIO) }
        fflush(nil)
        let saved = dup(STDERR_FILENO)
        defer { close(saved); close(descriptor) }
        dup2(descriptor, STDERR_FILENO)
        await body()
        fflush(nil)
        dup2(saved, STDERR_FILENO)
        return try String(contentsOf: file, encoding: .utf8)
    }

    // spectra-scenario: preferred-profile / A command without --profile uses the preferred one / the window in front is of another profile
    func testAClickGoesToTheWindowOfThePreferredProfile() async throws {
        for (environment, file) in [([PreferredProfile.key: "Work"], nil), ([:], #"{"profile": "Work"}"#)] as [([String: String], String?)] {
            if let file { try write(file) }
            let fake = PinFakeSafari()
            let ran = try await run(["click", "#go"], environment, on: fake)
            XCTAssertEqual(ran.code, 0, ran.stderr)
            XCTAssertTrue(fake.scripts.contains { $0.contains("window id 5822") }, fake.transcript)
            XCTAssertFalse(fake.scripts.contains { $0.contains("window id 4711") || $0.contains("front window") }, fake.transcript)
        }
    }

    // spectra-scenario: preferred-profile / A preferred profile without a window stops the command / no window of that profile
    func testWithoutAWindowOfThePreferredProfileNothingIsDone() async throws {
        let fake = PinFakeSafari()
        let ran = try await run(["click", "#go"], [PreferredProfile.key: "School"], on: fake)
        XCTAssertNotEqual(ran.code, 0)
        XCTAssertTrue(fake.scripts.allSatisfy(PinFakeSafari.isEnumeration), fake.transcript)
        XCTAssertTrue(ran.stderr.hasPrefix("note: only the windows of the profile \"School\" were looked at, because SAFARI_BROWSER_PROFILE names it. "
            + "--profile takes another one for this command, and an empty SAFARI_BROWSER_PROFILE takes all.\n"), ran.stderr)
        XCTAssertFalse(CommandDispatch.withoutLeadingNotes(ran.stderr).contains("note: only"), "it is no part of the error of a step")
        let typed = try await run(["click", "#go", "--profile", "School"], [PreferredProfile.key: "Work"], on: PinFakeSafari())
        XCTAssertNotEqual(typed.code, 0)
        XCTAssertFalse(typed.stderr.contains("note: only the windows"), typed.stderr)
        // A list without a row is no error, and says why it is empty.
        for (words, noted) in [(["documents", "--json"], true), (["documents", "--json", "--profile", "School"], false)] {
            var code: Int32?
            let said = try await stderr { code = try? await self.run(words, [PreferredProfile.key: "School"], on: PinFakeSafari()).code }
            XCTAssertEqual(code, 0, said)
            XCTAssertEqual(said.contains("note: only the windows of the profile \"School\""), noted, said)
        }
        // Text after `--` is no flag.
        let text = try await run(["fill", "#q", "--", "--profile"], [PreferredProfile.key: "School"], on: PinFakeSafari())
        XCTAssertTrue(text.stderr.contains("note: only the windows"), text.stderr)
    }

    func testAFileThatIsBrokenStopsTheCommandBeforeSafariIsAsked() async throws {
        try write(#"{"profil": "Work"}"#)
        let fake = PinFakeSafari()
        let ran = try await run(["click", "#go"], on: fake)
        XCTAssertEqual(ran.code, 64)
        XCTAssertTrue(ran.stderr.contains("a key that is not known: profil"), ran.stderr)
        XCTAssertEqual(fake.scripts, [])
        let off = try await run(["click", "#go"], [PreferredProfile.key: ""], on: fake)
        XCTAssertEqual(off.code, 0, off.stderr)
    }

    // spectra-scenario: preferred-profile / open --new-window under a preferred profile / the setting is named
    func testANewWindowSaysWhereTheProfileComesFrom() throws {
        try PreferredProfile.$setting.withValue(Self.variable("Work")) {
            XCTAssertThrowsError(try OpenCommand.parse(["https://a.example/", "--new-window"])) {
                let text = OpenCommand.message(for: $0)
                XCTAssertTrue(text.contains("cannot honor --profile \"Work\"") && text.contains("The profile comes from SAFARI_BROWSER_PROFILE."), text)
            }
            XCTAssertThrowsError(try OpenCommand.parse(["https://a.example/", "--new-window", "--profile", "Home"])) {
                XCTAssertFalse(OpenCommand.message(for: $0).contains("comes from"))
            }
        }
    }

    // spectra-scenario: preferred-profile / pdf-cache under a preferred profile / a tab, and a row of the list
    func testPDFCacheTakesNoTabUnderAPreferredProfile() async throws {
        XCTAssertThrowsError(try PDFCacheGet.parse(["a.pdf", "--url", "x", "--profile", "Work"]))
        XCTAssertNoThrow(try PDFCacheGet.parse(["a.pdf", "--url", "x"]))
        try PreferredProfile.$setting.withValue(Self.variable("Work")) {
            for tab in [["--url", "x"], ["--window", "1"], ["--window-id", "5822"]] {
                XCTAssertThrowsError(try PDFCacheGet.parse(["a.pdf"] + tab)) {
                    let text = PDFCacheGet.message(for: $0)
                    XCTAssertTrue(text.contains("SAFARI_BROWSER_PROFILE names the profile \"Work\"") && text.contains("save-pdf"), text)
                }
            }
            XCTAssertNoThrow(try PDFCacheGet.parse(["a.pdf", "--key", "9F3A62C1"]))
            XCTAssertNoThrow(try PDFCacheGet.parse(["a.pdf", "--source", "webkit-pdfs", "--file", "a.pdf"]))
        }
    }

    // MARK: Hosts and scripts

    // spectra-scenario: preferred-profile / Where the preferred profile is set / a program that works for others
    func testAHostDoesNotPutItsSettingOnTheCommandsOfOthers() throws {
        try PreferredProfile.$setting.withValue(Self.variable("Work")) {
            for (words, setting) in [(["daemon", "__serve"], PreferredProfile.Setting.none), (["mcp"], .none), (["click", "#go"], Self.variable("Work"))] {
                XCTAssertEqual(CLIExecution.preferredProfile(for: try SafariBrowser.parseAsRoot(words)), setting, "\(words)")
            }
        }
    }

    /// What the process of each step is given, and what the daemon gets.
    private final class Seen: StepDispatcher, @unchecked Sendable {
        var words: [[String]] = [], shared: [[String]] = [], variables: [[String: String]] = []
        func dispatch(cmd: String, args: [String], sharedTargetArgs: [String]) async throws -> String {
            words.append([cmd] + args); shared.append(sharedTargetArgs); variables.append(PreferredProfile.variables)
            return "--profile=Home"
        }
    }

    private func exec(_ steps: String, _ flags: [String], daemon: ((ExecCommand, [ScriptStep]) -> String)? = nil,
                      notes: ((String) -> Void)? = nil, on seen: Seen = Seen()) async throws -> Seen {
        try await ExecCommand.parse(flags).execute(source: steps, pacingEnabled: false, daemonOptedIn: daemon != nil, viaDaemon: { try (daemon?($0, $1)).map(ExecCommand.DaemonResults.init) },
                                                   note: { notes?($0) }, environment: [:], stepDispatcher: seen)
        return seen
    }

    private static func handed(_ name: String, _ origin: String = "", by process: Int32 = getpid()) -> [String: String] {
        [PreferredProfile.key: name, PreferredProfile.originKey: origin.isEmpty ? "" : "\(process) \(origin)"]
    }

    // spectra-scenario: preferred-profile / A script keeps to one profile / the process of a step
    func testTheProcessOfAStepGetsTheProfileOfTheRun() async throws {
        let steps = ##"[{"cmd": "click", "args": ["#a", "--url", "b"], "var": "flag"}, {"cmd": "fill #q --url b --", "args": ["text"]}, {"cmd": "click", "args": ["#a", "$flag"]}, {"cmd": "click", "args": ["#a"]}]"##
        let words = [["click", "#a", "--url", "b"], ["fill #q --url b --", "text"], ["click", "#a"]]
        let file = PreferredProfile.Setting.named(.init(name: "個人", source: .file("/h/config.json")))
        let dash = Self.variable("-W $flag"), broken = PreferredProfile.Setting.unusable("the file is broken")
        for (setting, flags, handed) in [(.none, [], Self.handed("")), (.none, ["--profile", "Home"], Self.handed("")), (Self.variable("Work"), [], Self.handed("Work")),
                                         (file, [], Self.handed("個人", "/h/config.json")), (file, ["--profile", "Home"], Self.handed("Home", "--profile")),
                                         (dash, [], Self.handed("-W $flag")), (broken, ["--profile", "Home"], Self.handed("Home", "--profile"))]
            as [(PreferredProfile.Setting, [String], [String: String])] {
            try await PreferredProfile.$setting.withValue(setting) {
                let seen = Seen()
                // The third step fails: a value that begins with "-" is no option of it (#492).
                do { _ = try await exec(steps.replacingOccurrences(of: #""$flag"]}"#, with: ##""$flag"], "onError": "continue"}"##), flags, on: seen) } catch is ExitCode { }
                XCTAssertEqual(seen.words, words, "the words of a step are those of the script")
                XCTAssertEqual(seen.variables, [handed, handed, handed], "\(setting) \(flags)")
                XCTAssertEqual(seen.shared, [flags, flags, flags])
            }
        }
    }

    /// The child reads what it was handed, and not what the file says by then.
    func testAChildReadsWhatItWasHanded() async throws {
        try write(#"{"profile": "Work"}"#)
        for setting in [PreferredProfile.Setting.none, Self.variable("Home"), .named(.init(name: "個人", source: .file("/h/config.json"))), .named(.init(name: "Home", source: .run)),
                        .named(.init(name: "Work", source: .file("/a\nb c/config.json")))] {
            XCTAssertEqual(PreferredProfile.$setting.withValue(setting) { PreferredProfile.read(environment: PreferredProfile.variables, home: home, parent: getpid()) }, setting)
        }
        let out = try await PreferredProfile.$setting.withValue(.named(.init(name: "a b", source: .file("/h/c")))) {
            try await CommandDispatch.runSubprocess(executable: "/usr/bin/env", arguments: [])
        }
        XCTAssertTrue(out.contains("SAFARI_BROWSER_PROFILE=a b\n") && out.contains("SAFARI_BROWSER_PROFILE_ORIGIN=\(getpid()) /h/c"), "the process of a step has them")
        let none = try await CommandDispatch.runSubprocess(executable: "/usr/bin/env", arguments: [])
        XCTAssertTrue(none.split(separator: "\n").contains("SAFARI_BROWSER_PROFILE="))
    }

    // spectra-scenario: preferred-profile / A script keeps to one profile / in the daemon
    func testTheDaemonGetsTheProfileAsAFlag() async throws {
        let steps = ##"[{"cmd": "click", "args": ["#a"]}, {"cmd": "click", "args": ["#a", "--url", "b"]}, {"cmd": "click", "args": ["#a", "--url", "b", "--profile", "School"]}]"##
        let own = [["#a"], ["#a", "--url", "b"], ["#a", "--url", "b", "--profile", "School"]]
        let inside = ScriptStep(cmd: "click --profile=School", args: ["#a", "--url", "b"])
        XCTAssertEqual(try PreferredProfile.$setting.withValue(Self.variable("Work")) { PreferredProfile.forDaemon([inside], of: try TargetOptions.parse([]))?.map(\.args) }, [inside.args])
        for (setting, flags, profile) in [(.none, ["--profile", "Home"], nil), (Self.variable("Work"), [], "Work"), (Self.variable("Work"), ["--profile", "Home"], "Home"),
                                          (.unusable("the file is broken"), ["--profile", "Home"], "Home")] as [(PreferredProfile.Setting, [String], String?)] {
            try await PreferredProfile.$setting.withValue(setting) {
                var sent: [[String]] = [], shared: [String]?
                _ = try await exec(steps, flags, daemon: { sent = $1.map(\.args); shared = $0.daemonEnvelope(steps: $1, environment: [:])["targetArgs"] as? [String]; return "[]" })
                XCTAssertEqual(sent, [own[0], own[1] + (profile.map { ["--profile", $0] } ?? []), own[2]], "\(setting)")
                XCTAssertEqual(shared, ["--profile", profile ?? "Home"])
            }
        }
        // An empty list would not say what was left out. With the `--profile` of the run nothing has to be said.
        for (flags, taken) in [([], false), (["--profile", "Home"], true)] {
            try await PreferredProfile.$setting.withValue(Self.variable("Work")) {
                var asked = false
                _ = try await exec(#"[{"cmd": "documents"}]"#, flags, daemon: { _, _ in asked = true; return "[]" })
                XCTAssertEqual(asked, taken)
            }
        }
        // As a word, these would not be the name any more.
        for name in ["$flag", "-Work"] {
            try await PreferredProfile.$setting.withValue(Self.variable(name)) {
                let seen = try await exec(steps, [], daemon: { _, _ in XCTFail(name); return "[]" })
                XCTAssertEqual(seen.variables.map { $0[PreferredProfile.key] }, [name, name, name])
            }
        }
        XCTAssertEqual(ScriptInterpreter.encodeTargetArgs(try TargetOptions.parse(["--profile=-Work"])), ["--profile=-Work"])
    }

    // spectra-scenario: preferred-profile / A preferred profile without a window stops the command / a step
    func testAStepThatFindsNothingSaysWhereTheProfileIsSet() async throws {
        let steps = ##"[{"cmd": "click", "args": ["#a", "--url", "b"]}, {"cmd": "click", "args": ["#a", "--url", "b", "--profile", "School"]}]"##
        func result(_ step: Int, _ code: String) -> String { #"[{"step": \#(step), "status": "error", "error": {"code": "\#(code)", "message": "x"}}]"# }
        for (setting, flags, answer, noted) in [(Self.variable("Work"), [], result(0, "documentNotFound"), true), (Self.variable("Work"), [], result(1, "documentNotFound"), false),
                                                (Self.variable("Work"), [], result(0, "elementNotFound"), false), (Self.variable("Work"), ["--profile", "Home"], result(0, "documentNotFound"), false),
                                                (.none, [], result(0, "documentNotFound"), false)] as [(PreferredProfile.Setting, [String], String, Bool)] {
            await PreferredProfile.$setting.withValue(setting) {
                var notes: [String] = []
                _ = try? await exec(steps, flags, daemon: { _, _ in answer }, notes: { notes.append($0) })
                XCTAssertEqual(notes.contains { $0.contains("SAFARI_BROWSER_PROFILE names it") }, noted, "\(flags) \(answer) \(notes)")
            }
        }
        // The process of a step says it itself, and not when the run was given the profile.
        let child = try await run(["click", "#go"], Self.handed("School", "/h/config.json", by: getppid()), on: PinFakeSafari())
        XCTAssertTrue(child.stderr.contains("because /h/config.json names it"), child.stderr)
        let given = try await run(["click", "#go"], Self.handed("School", "--profile", by: getppid()), on: PinFakeSafari())
        XCTAssertNotEqual(given.code, 0)
        XCTAssertFalse(given.stderr.contains("note: only the windows"), given.stderr)
    }

    // MARK: config

    // spectra-scenario: preferred-profile / config shows what is set / text and JSON
    func testConfigSaysWhatIsSetAndWhere() throws {
        let preferred = PreferredProfile(name: "Work", source: .environment), file = PreferredProfile(name: "個人", source: .file("/h/config.json"))
        XCTAssertEqual(try ConfigCommand.text(preferred, file: "/h/config.json", json: false), "profile: Work (from SAFARI_BROWSER_PROFILE)")
        XCTAssertEqual(try ConfigCommand.text(file, file: "/h/config.json", json: false), "profile: 個人 (from /h/config.json)")
        XCTAssertEqual(try ConfigCommand.text(nil, file: "/h/config.json", json: false),
                       "profile: none, so commands look at the windows of every profile\nfile: /h/config.json")
        XCTAssertEqual(try ConfigCommand.text(file, file: "/h/config.json", json: true), #"{"file":"/h/config.json","profile":"個人","source":"file"}"#)
        XCTAssertEqual(try ConfigCommand.text(nil, file: "/h/config.json", json: true), #"{"file":"/h/config.json","profile":null,"source":null}"#)
        try PreferredProfile.$setting.withValue(.unusable("the file is broken")) {
            XCTAssertThrowsError(try ConfigCommand.parse([]).run())
        }
    }
}
