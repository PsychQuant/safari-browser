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
    }

    // spectra-scenario: preferred-profile / A setting that cannot be used stops the command / files that cannot be used
    func testAFileThatCannotBeUsedIsNoMissingFile() throws {
        for (text, said) in [
            (#"{"profil": "Work"}"#, "a key that is not known: profil"), (#"["Work"]"#, "is not a JSON object"), ("Work", "is not a JSON object"),
            ("", "is not a JSON object"), (#"{"profile": 1}"#, "is not a text"), (#"{"profile": null}"#, "is not a text"), (#"{"profile": ""}"#, "requires a non-empty name"),
            (#"{"profile": "a\u0007"}"#, "contains control characters"),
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
        guard case .unusable(let reason) = read([PreferredProfile.key: "a\u{1b}[31m"]) else { return XCTFail() }
        XCTAssertEqual(reason, "SAFARI_BROWSER_PROFILE contains control characters; use printable Unicode only.")
    }

    /// A test must not read the file of the person who runs it.
    func testATestReadsNoSettingOfThePerson() {
        XCTAssertNil(PreferredProfile.home)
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
        XCTAssertTrue(ran.stderr.hasSuffix("note: only the windows of the profile \"School\" were looked at, because SAFARI_BROWSER_PROFILE names it. "
            + "--profile takes another one for this command, and an empty SAFARI_BROWSER_PROFILE takes all.\n"), ran.stderr)
        let typed = try await run(["click", "#go", "--profile", "School"], [PreferredProfile.key: "Work"], on: PinFakeSafari())
        XCTAssertNotEqual(typed.code, 0)
        XCTAssertFalse(typed.stderr.contains("note: only the windows"), typed.stderr)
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

    // spectra-scenario: preferred-profile / pdf-cache under a preferred profile / the flag is refused, the setting is not
    func testPDFCacheKeepsToTheTabsOfThePreferredProfile() async throws {
        XCTAssertThrowsError(try PDFCacheGet.parse(["a.pdf", "--url", "x", "--profile", "Work"]))
        let fake = PinFakeSafari()
        let empty = PDFCachePaths(cacheRoot: home.appendingPathComponent("cache"), temporaryRoot: home.appendingPathComponent("tmp"))
        final class Asked: @unchecked Sendable { var target: SafariBridge.TargetDocument? }
        let asked = Asked()
        await PreferredProfile.$setting.withValue(Self.variable("Work")) {
            do {
                let command = try PDFCacheGet.parse([home.appendingPathComponent("a.pdf").path, "--window", "1"])
                try await fake.drive { try await command.run(paths: empty, tabURL: { target, _ in asked.target = target; return ("https://a.example/a.pdf", false) }) }
                XCTFail("there is no cache")
            } catch { }
        }
        guard case .windowID(let window, tabInWindow: nil, _)? = asked.target else { return XCTFail("\(String(describing: asked.target))") }
        XCTAssertEqual(window, 5822)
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

    /// What `exec` hands on. The profile of the run is added to a step that names a tab of its own.
    private func steps(_ words: [[String]], run flags: [String]) throws -> [[String]] {
        let steps = words.map { ScriptStep(cmd: $0[0], args: Array($0.dropFirst())) }
        return PreferredProfile.scoped(steps, to: try TargetOptions.parse(flags)).map { [$0.cmd] + $0.args }
    }

    // spectra-scenario: preferred-profile / A script keeps to one profile / the steps that name a tab
    func testAStepThatNamesATabGetsTheProfileOfTheRun() throws {
        let words = [["click", "#a"], ["click", "#a", "--url", "b"], ["fill", "#a", "--url=b", "--", "--profile"],
                     ["click", "#a", "--profile", "School"], ["click", "#a", "--url", "b", "--profile=School"], ["js --url b", "1"]]
        XCTAssertEqual(try steps(words, run: ["--profile", "Home"]), words, "without a setting a script is as it was")
        try PreferredProfile.$setting.withValue(Self.variable("Work")) {
            for (flags, profile) in [([], "Work"), (["--profile", "Home"], "Home")] {
                XCTAssertEqual(try steps(words, run: flags), [
                    words[0], words[1] + ["--profile", profile], ["fill", "#a", "--url=b", "--profile", profile, "--", "--profile"], words[3], words[4],
                    words[5] + ["--profile", profile]])
                XCTAssertEqual(ScriptInterpreter.encodeTargetArgs(try TargetOptions.parse(flags)), ["--profile", profile])
            }
        }
    }

    /// Both ways a script can run get the steps with the profile.
    func testExecSendsTheProfileOnBothPaths() async throws {
        final class Seen: StepDispatcher, @unchecked Sendable {
            var words: [[String]] = []
            func dispatch(cmd: String, args: [String], sharedTargetArgs: [String]) async throws -> String { words.append([cmd] + args); return "" }
        }
        let source = #"[{"cmd": "get url", "args": ["--url", "b"]}]"#
        try await PreferredProfile.$setting.withValue(Self.variable("Work")) {
            let seen = Seen()
            let command = try ExecCommand.parse([])
            try await command.execute(source: source, pacingEnabled: false, daemonOptedIn: false, viaDaemon: { _, _ in nil }, environment: [:], stepDispatcher: seen)
            XCTAssertEqual(seen.words, [["get url", "--url", "b", "--profile", "Work"]])
            var sent: [ScriptStep] = []
            try await command.execute(source: source, pacingEnabled: false, daemonOptedIn: true, viaDaemon: { sent = $1; return "[]" }, environment: [:], stepDispatcher: seen)
            XCTAssertEqual(sent.map(\.args), [["--url", "b", "--profile", "Work"]])
        }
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
