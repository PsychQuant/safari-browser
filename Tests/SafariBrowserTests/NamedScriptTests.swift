import ArgumentParser
import JavaScriptCore
import XCTest
@testable import SafariBrowser

/// #493: scripts with a name, a place and parameters.
final class NamedScriptTests: XCTestCase {
    private var root: URL!
    private var project: URL { root.appendingPathComponent("project/.safari-browser/scripts") }
    private var personal: URL { root.appendingPathComponent("home/.config/safari-browser/scripts") }

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("named-scripts-\(UUID().uuidString)")
        for folder in ["project/.git", "project/deep/er", "home"] {
            try FileManager.default.createDirectory(at: root.appendingPathComponent(folder), withIntermediateDirectories: true)
        }
    }

    override func tearDownWithError() throws { try FileManager.default.removeItem(at: root) }

    private func library(in folder: String = "project/deep/er", directory: String? = nil) -> ScriptLibrary {
        ScriptLibrary(workingDirectory: root.appendingPathComponent(folder), home: root.appendingPathComponent("home"), directory: directory)
    }

    private func write(_ name: String, _ text: String, to folder: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data(text.utf8).write(to: folder.appendingPathComponent(name + ".json"))
    }

    private static let form = #"""
        {"description": "Changes the date of a form", "params": {"id": {"pattern": "[0-9]{6}", "description": "number of the form"}, "note": {"required": false}},
         "steps": [{"cmd": "js", "args": ["$id + $note"]}]}
        """#

    /// What a script gives a step and answers for it.
    private final class Steps: StepDispatcher, @unchecked Sendable {
        private(set) var calls: [(cmd: String, args: [String], target: [String])] = []
        var answers: [String] = []
        /// The commands whose steps fail.
        var fails: Set<String> = []
        func dispatch(cmd: String, args: [String], sharedTargetArgs: [String]) async throws -> String {
            calls.append((cmd, args, sharedTargetArgs))
            if fails.contains(cmd) { throw SafariBrowserError.elementNotFound("#save") }
            return answers.isEmpty ? "ok" : answers.removeFirst()
        }
    }

    /// Runs a script of the library as `script run` does. Every process it would start is recorded, and nothing starts.
    private final class Machine: @unchecked Sendable {
        var safari = PinFakeSafari()
        /// A page with one field, which every selector finds: a page that throws at a step is an error (#569).
        let page: FakePage = {
            let page = FakePage()
            _ = page.evaluate("""
                function Event() {}
                var field = { value: '', focus: function() {}, dispatchEvent: function() { return true; } };
                var document = { querySelector: function() { return field; }, activeElement: field };
                var localStorage = { setItem: function() {}, getItem: function() { return null; } };
                """)
            return page
        }()
        private(set) var steps: [[String]] = [], osascript: [(arguments: [String], input: String)] = [], notes: [String] = []
        /// Whether the process of each step keeps away from the daemon.
        private(set) var avoided: [Bool] = []
        /// The profile that the process of each step is handed (#554).
        private(set) var profiles: [String] = []
        /// How long each script for `osascript` may take, as its caller said.
        private(set) var limits: [TimeInterval?] = []
        var answer: ([String]) -> String = { _ in "" }
        /// The steps whose process ends with an error.
        var fails: ([String]) -> Bool = { _ in false }
        /// What the process of each step writes to stderr.
        var stderr = ""

        func run(_ name: String, _ options: [String], in library: ScriptLibrary, environment: [String: String] = [:]) async throws -> (output: String, stopped: Bool) {
            let processes = ScriptProcesses(
                step: { [self] _, arguments, note in
                    steps.append(arguments); avoided.append(CommandDispatch.avoidsDaemon); profiles.append(PreferredProfile.variables[PreferredProfile.key] ?? "?")
                    if !stderr.isEmpty { note(stderr) }
                    if fails(arguments) { throw SafariBrowserError.appleScriptFailed("it failed") }
                    return answer(arguments).trimmingCharacters(in: .newlines)   // as `CommandDispatch.runSubprocess` does
                },
                osascript: { [self] arguments, input in
                    osascript.append((arguments, input))
                    limits.append(SafariBridge.scriptTimeLimit)
                    return FakePage.javaScript(in: input) == nil ? try safari.respond(input) : try page.respond(input)
                })
            let command = try XCTUnwrap(try SafariBrowser.parseAsRoot(["script", "run", name] + options) as? ScriptCommand.Run)
            return try await safari.drive {
                try await command.execute(library: library, environment: environment.merging([BlockingDialogGate.optOutVariable: "1"]) { $1 }, processes: processes) { self.notes.append($0) }
            }
        }

        /// What the command prints for such a run, and its exit code.
        func end(_ name: String, in library: ScriptLibrary) async throws -> (printed: [String], code: Int32) {
            let command = try XCTUnwrap(try SafariBrowser.parseAsRoot(["script", "run", name]) as? ScriptCommand.Run)
            var printed: [String] = []
            do { try await command.finish(output: { printed.append($0) }) { try await run(name, [], in: library) } } catch let code as ExitCode { return (printed, code.rawValue) }
            return (printed, 0)
        }

        var touched: Bool { !steps.isEmpty || !osascript.isEmpty || !safari.scripts.isEmpty }
    }

    private func message(_ error: any Error) -> String { (error as? LocalizedError)?.errorDescription ?? "\(error)" }

    // spectra-scenario: preferred-profile / A script keeps to one profile / the steps that name a tab
    func testAStepKeepsToThePreferredProfile() async throws {
        try write("two", ##"[{"cmd": "click", "args": ["#a", "--url", "b"]}, {"cmd": "click", "args": ["#c", "--url", "d", "--profile", "Home"]}]"##, to: project)
        let machine = Machine()
        _ = try await PreferredProfile.$setting.withValue(.named(.init(name: "Work", source: .environment))) { try await machine.run("two", [], in: library()) }
        XCTAssertEqual(machine.steps, [["click", "#a", "--url", "b"], ["click", "#c", "--url", "d", "--profile", "Home"]])
        XCTAssertEqual(machine.profiles, ["Work", "Work"])
        let given = Machine()
        _ = try await PreferredProfile.$setting.withValue(.named(.init(name: "Work", source: .environment))) { try await given.run("two", ["--profile", "Home"], in: library()) }
        XCTAssertEqual(given.profiles, ["Home", "Home"], "the profile of the run")
        // A step with a secret runs in this process, and keeps to it as well.
        try write("key", ##"{"params": {"p": {"secret": true}}, "steps": [{"cmd": "fill", "args": ["#a", "$p", "--window", "1"]}]}"##, to: project)
        for (options, window) in [([], "window id 5822"), (["--profile", "Home"], "window id 4711")] {
            let machine = Machine()
            _ = try await PreferredProfile.$setting.withValue(.named(.init(name: "Work", source: .environment))) {
                try await machine.run("key", ["--arg-env", "p=KEY"] + options, in: library(), environment: ["KEY": "hunter22"])
            }
            XCTAssertTrue(machine.osascript.contains { $0.input.contains(window) }, "\(options) \(machine.osascript.map(\.input))")
        }
    }

    // MARK: Where scripts are

    // spectra-scenario: script-library / where a script comes from / where a name is looked for
    func testANameIsLookedForInTheProjectAndThenInThePersonalFolder() async throws {
        try write("both", "[]", to: project)
        try write("both", "[ ]", to: personal)
        try write("mine", "[]", to: personal)
        let both = try library().find("both")
        XCTAssertEqual(both.location, .project)
        XCTAssertEqual(both.file.resolvingSymlinksInPath().path, project.appendingPathComponent("both.json").resolvingSymlinksInPath().path)
        XCTAssertEqual(both.alsoAt, [.personal])
        XCTAssertEqual(try library().find("mine").location, .personal)
        // Outside of a repository there is no project.
        XCTAssertEqual(try library(in: "home").find("both").location, .personal)
        // A folder that was named is the only one.
        let named = library(directory: project.path)
        XCTAssertEqual(try named.find("both").location, .directory)
        XCTAssertThrowsError(try named.find("mine")) { XCTAssertTrue("\($0)".contains("mine"), "\($0)") }
        XCTAssertThrowsError(try library().find("neither")) {
            for place in ["project/.safari-browser/scripts", "home/.config/safari-browser/scripts"] { XCTAssertTrue(message($0).contains(place), message($0)) }
        }
        let machine = Machine()
        _ = try await machine.run("both", [], in: library())
        XCTAssertEqual(machine.notes.count, 1)
        XCTAssertTrue(machine.notes[0].contains(".safari-browser/scripts/both.json") && machine.notes[0].contains("in: global"), "\(machine.notes)")
        _ = try await machine.run("mine", [], in: library())
        XCTAssertEqual(machine.notes.count, 1, "a name that is in one place needs no note")
        // A link that leads nowhere is there: the script of the other place does not run in its stead.
        try FileManager.default.createSymbolicLink(at: project.appendingPathComponent("mine.json"), withDestinationURL: root.appendingPathComponent("gone.json"))
        for find in [{ _ = try self.library().find("mine") }, { _ = try self.library(directory: self.project.path).find("mine") }] {
            XCTAssertThrowsError(try find()) { XCTAssertTrue(message($0).contains("mine.json") && message($0).contains("leads nowhere"), message($0)) }
        }
        for name in ["../both", "a/b", "", ".hidden", "-x", "a b"] { XCTAssertThrowsError(try library().find(name), name) }
    }

    /// Whether the project has the script cannot be told, so the personal one of the same name does not run.
    // spectra-scenario: script-library / where a script comes from / a place that cannot be looked into
    func testAPlaceThatCannotBeLookedIntoIsAnError() throws {
        let files = FileManager.default, settings = project.deletingLastPathComponent()
        try write("mine", "[]", to: personal)
        XCTAssertEqual(try library().find("mine").location, .personal, "the project has no such folder")
        try files.createDirectory(at: settings, withIntermediateDirectories: true)
        XCTAssertEqual(try library().find("mine").location, .personal, "nor this one")
        func refuses(_ path: String, _ what: String) {
            XCTAssertThrowsError(try library().find("mine"), what) { XCTAssertTrue(message($0).contains(path), "\(what): \(message($0))") }
            XCTAssertThrowsError(try library().list(), what) { XCTAssertTrue(message($0).contains(path), "\(what): \(message($0))") }
        }
        try Data().write(to: project)
        refuses(".safari-browser/scripts", "a file in the place of the folder")
        try files.removeItem(at: project)
        try write("mine", "[]", to: project)
        try files.setAttributes([.posixPermissions: 0], ofItemAtPath: project.path)
        refuses(".safari-browser/scripts", "a folder that may not be read")
        try files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: project.path)
        XCTAssertEqual(try library().find("mine").location, .project)
        try files.removeItem(at: settings)
        try files.createSymbolicLink(at: settings, withDestinationURL: root.appendingPathComponent("gone"))
        refuses(".safari-browser is a link that leads nowhere", "a link on the way")
        // An empty folder would be the working directory.
        for command in [["run", "mine"], ["list"], ["show", "mine"]] {
            XCTAssertThrowsError(try SafariBrowser.parseAsRoot(["script"] + command + ["--dir", ""]), "\(command)")
            XCTAssertNoThrow(try SafariBrowser.parseAsRoot(["script"] + command + ["--dir", "x"]), "\(command)")
        }
    }

    // spectra-scenario: script-library / Saving a script / what is saved
    func testAScriptIsCheckedBeforeItIsSavedAndNothingIsReplacedUnasked() async throws {
        let source = Data(Self.form.utf8), library = library()
        let saved = try library.save(source, as: "form", to: .project, force: false)
        XCTAssertEqual(try Data(contentsOf: saved), source)
        XCTAssertThrowsError(try library.save(Data("[]".utf8), as: "form", to: .project, force: false)) {
            XCTAssertTrue("\($0)".contains("--force"), "\($0)")
        }
        XCTAssertEqual(try Data(contentsOf: saved), source)
        XCTAssertThrowsError(try library.save(Data("{}".utf8), as: "form", to: .project, force: true), "it is no script")
        for text in [##"[{"cmd": "clik", "args": ["#a"]}]"##, #"[{"cmd": "screenshot"}]"#, #"[{"cmd": "storage local", "args": ["fetch", "k"]}]"#, #"[{"cmd": "get url", "if": "$a and $b"}]"#] {
            XCTAssertThrowsError(try library.save(Data(text.utf8), as: "form", to: .project, force: true), "it cannot run: \(text)")
        }
        XCTAssertEqual(try Data(contentsOf: saved), source)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: project.path), ["form.json"], "nothing is left behind")
        _ = try library.save(Data("[]".utf8), as: "form", to: .project, force: true)
        XCTAssertEqual(try Data(contentsOf: saved), Data("[]".utf8))
        _ = try library.save(source, as: "form", to: .personal, force: false)
        XCTAssertEqual(try library.find("form").alsoAt, [.personal])
        XCTAssertThrowsError(try self.library(in: "home").save(source, as: "form", to: .project, force: false), "no project here")
        // As the command: `~` in the path of the file is not looked at here, its answer is the path.
        let file = root.appendingPathComponent("steps.json")
        try source.write(to: file)
        let command = try XCTUnwrap(try SafariBrowser.parseAsRoot(["script", "save", "second", "--script", file.path, "--to", "project"]) as? ScriptCommand.Save)
        let printed = try await output { try command.save(in: library) }
        XCTAssertEqual(printed.stdout, try library.find("second").file.path + "\n")
        XCTAssertEqual(printed.stderr, "")
        // More steps than `exec` takes unasked.
        let long = "[" + Array(repeating: #"{"cmd": "get url"}"#, count: 1001).joined(separator: ",") + "]"
        XCTAssertThrowsError(try library.save(Data(long.utf8), as: "long", to: .project, force: false)) { XCTAssertTrue(message($0).contains("1000"), message($0)) }
        try write("long", long, to: project)
        XCTAssertTrue(try library.list().first { $0.name == "long" }?.problem?.contains("1000") == true)
        // It runs for one who asks for that many.
        let machine = Machine()
        do { _ = try await machine.run("long", [], in: library); XCTFail("1001 steps") } catch { XCTAssertTrue(message(error).contains("1000"), message(error)) }
        XCTAssertEqual(machine.steps.count, 0)
        _ = try await machine.run("long", ["--max-steps", "1001"], in: library)
        XCTAssertEqual(machine.steps.count, 1001)
    }

    // spectra-scenario: script-library / Showing a script
    func testShowPrintsTheFileAndSaysWhereItIs() async throws {
        try write("form", Self.form + "\n", to: project)
        let command = try XCTUnwrap(try SafariBrowser.parseAsRoot(["script", "show", "form"]) as? ScriptCommand.Show)
        let printed = try await output { try command.show(in: library()) }
        XCTAssertEqual(printed.stdout, Self.form + "\n")
        XCTAssertEqual(printed.stderr, "project: \(try library().find("form").file.path)\n")
        // The bytes as they are, whatever the encoding, with the line ends that the file has.
        let bytes = Data([0xFF, 0xFE]) + (#"[{"cmd": "js", "args": ["ü"]}]"# + "\n\n").data(using: .utf16LittleEndian)!
        try bytes.write(to: project.appendingPathComponent("wide.json"))
        let wide = try XCTUnwrap(try SafariBrowser.parseAsRoot(["script", "show", "wide"]) as? ScriptCommand.Show)
        var written = Data(); _ = try await output { try wide.show(in: library()) { written += $0 } }
        XCTAssertEqual(written, bytes)
    }

    /// What a command really writes, and where. None of those asked here sends anything to Safari.
    private func output(of run: () async throws -> Void) async throws -> (stdout: String, stderr: String) {
        let out = JSCommandRoundTripTests.FDCapture(STDOUT_FILENO), err = JSCommandRoundTripTests.FDCapture(STDERR_FILENO)
        var failure: (any Error)?
        out.start(); err.start()
        do {
            try await DaemonRequestContext.$appleScriptRunner.withValue({ _ in throw SafariBrowserError.appleScriptFailed("Safari was asked") }, operation: run)
        } catch { failure = error }
        let texts = (out.stop(), err.stop())
        if let failure { throw failure }
        return texts
    }

    /// The commands as they are, with a folder that was named: what they write needs no Safari when there is no step.
    // spectra-scenario: script-library / Running a script / what is written where
    func testTheCommandsWriteToTheRightPlace() async throws {
        try write("none", "[]", to: root.appendingPathComponent("named"))
        for (words, stdout, stderr) in [(["run", "none"], "[]\n", ""), (["show", "none"], "[]", "directory: "), (["list"], "none\tdirectory\t\t\n", ""), (["list", "--json"], nil, "")] as [([String], String?, String)] {
            let command = try XCTUnwrap(try SafariBrowser.parseAsRoot(["script"] + words + ["--dir", root.appendingPathComponent("named").path]) as? any AsyncParsableCommand)
            let written = try await output { var command = command; try await command.run() }
            if let stdout { XCTAssertEqual(written.stdout, stdout, "\(words)") } else { XCTAssertNoThrow(try JSONSerialization.jsonObject(with: Data(written.stdout.utf8)), written.stdout) }
            XCTAssertTrue(stderr.isEmpty ? written.stderr.isEmpty : written.stderr.hasPrefix(stderr) && written.stderr.hasSuffix("none.json\n"), "\(words): \(written.stderr)")
        }
        let save = try XCTUnwrap(try SafariBrowser.parseAsRoot(["script", "save", "kept", "--script", root.appendingPathComponent("named/none.json").path, "--to", "global"]) as? ScriptCommand.Save)
        let saved = try await output { try save.save(in: library()) }
        XCTAssertEqual(saved.stdout, personal.appendingPathComponent("kept.json").path + "\n"); XCTAssertEqual(saved.stderr, "")
        // A run that has something to say, and a step whose process writes to stderr.
        try write("one", #"[{"cmd": "get url"}]"#, to: root.appendingPathComponent("named"))
        let run = try XCTUnwrap(try SafariBrowser.parseAsRoot(["script", "run", "one"]) as? ScriptCommand.Run)
        let processes = ScriptProcesses(step: { _, _, note in note("from the step\n"); return "https://a.example/" })
        let written = try await output {
            try await run.finish {
                try await run.execute(library: library(directory: root.appendingPathComponent("named").path),
                                      environment: ["SAFARI_BROWSER_MARK_TAB": "1", BlockingDialogGate.optOutVariable: "1"], processes: processes)
            }
        }
        XCTAssertEqual(written.stdout, StepResult.encodeArray([.ok(step: 0, value: "https://a.example/", varName: nil)]) + "\n")
        XCTAssertTrue(written.stderr.contains("SAFARI_BROWSER_MARK_TAB") && written.stderr.hasSuffix("from the step\n"), written.stderr)
    }

    /// The built program, started as a shell starts it: its first argument is the name that was typed. `wait` asks nothing
    /// of Safari.
    // spectra-scenario: script-library / Running a script / the program is started by its name
    func testAStepIsRunByTheProgramThatRunsAndNotByWhatItsNameLeadsTo() async throws {
        let products = Bundle(for: Self.self).bundleURL.deletingLastPathComponent(), folder = root.appendingPathComponent("named")
        try write("pause", #"[{"cmd": "wait", "args": ["1"]}]"#, to: folder)
        let other = root.appendingPathComponent("home/safari-browser")
        try Data("#!/bin/sh\necho the other one\n".utf8).write(to: other)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: other.path)
        for command in ["script run pause --dir '\(folder.path)'", "exec --script '\(folder.path)/pause.json'"] {
            let printed = try await SafariBridge.runShell("/bin/sh", ["-c", "cd '\(other.deletingLastPathComponent().path)' && PATH='\(products.path)':/usr/bin:/bin && export PATH && exec safari-browser \(command)"])
            XCTAssertTrue(printed.contains("\"ok\"") && !printed.contains("the other one"), "\(command): \(printed)")
        }
    }

    // spectra-scenario: script-library / Listing scripts / a script of each place
    func testTheListNamesThePlaceTheDescriptionAndTheParameters() async throws {
        try write("form", Self.form, to: project)
        try write("plain", #"[{"cmd": "get url"}]"#, to: personal)
        try write("broken", "{", to: personal)
        try Data().write(to: personal.appendingPathComponent("notes.txt"))
        let list = try library().list()
        XCTAssertEqual(list.map(\.name), ["form", "broken", "plain"])
        XCTAssertEqual(list.map(\.location), [.project, .personal, .personal])
        XCTAssertEqual(list[0].script?.description, "Changes the date of a form")
        XCTAssertEqual(list[0].line, "form\tproject\tChanges the date of a form\tid, [note]")
        XCTAssertNotNil(list[1].problem)
        XCTAssertEqual(list[2].line, "plain\tglobal\t\t")
        func command(_ words: [String]) throws -> ScriptCommand.List { try XCTUnwrap(try SafariBrowser.parseAsRoot(["script", "list"] + words) as? ScriptCommand.List) }
        let lines = try await output { try command([]).list(library()) }
        XCTAssertEqual(lines.stderr, "")
        XCTAssertEqual(lines.stdout, list.map { $0.line + "\n" }.joined())
        XCTAssertTrue(list[1].line.hasPrefix("broken\tglobal\tcannot be read: "), list[1].line)
        let printed = try await output { try command(["--json"]).list(library()) }
        XCTAssertEqual(printed.stderr, "")
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(printed.stdout.utf8)) as? [[String: Any]])
        XCTAssertEqual(json[0]["path"] as? String, list[0].file.path)
        XCTAssertEqual((json[0]["params"] as? [[String: Any]])?.compactMap { $0["name"] as? String }, ["id", "note"])
        XCTAssertEqual((json[0]["params"] as? [[String: Any]])?.compactMap { $0["required"] as? Bool }, [true, false])
        XCTAssertEqual((json[0]["params"] as? [[String: Any]])?.compactMap { $0["pattern"] as? String }, ["[0-9]{6}"])
        XCTAssertEqual((json[0]["params"] as? [[String: Any]])?.compactMap { $0["secret"] as? Bool }, [false, false])
        XCTAssertNotNil(json[1]["problem"])
    }

    // spectra-scenario: script-library / Listing scripts / a folder that is a link, is not there or cannot be read
    func testTheListFollowsALinkAndSaysWhenAFolderCannotBeRead() throws {
        XCTAssertEqual(try library().list().count, 0, "no folder has no scripts")
        let real = root.appendingPathComponent("elsewhere")
        try write("form", Self.form, to: real)
        try FileManager.default.createDirectory(at: personal.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: personal, withDestinationURL: real)
        XCTAssertEqual(try library().list().map(\.name), ["form"])
        XCTAssertNoThrow(try library().find("form"))
        // A link to a folder that is gone: neither an empty list nor the script of another place.
        try FileManager.default.createDirectory(at: root.appendingPathComponent("other/.git"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: root.appendingPathComponent("other/.safari-browser"), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("other/.safari-browser/scripts"), withDestinationURL: root.appendingPathComponent("gone"))
        XCTAssertThrowsError(try library(in: "other").list())
        XCTAssertThrowsError(try library(in: "other").find("form")) { XCTAssertTrue(message($0).contains("leads nowhere"), message($0)) }
        // The folder is inside of such a link.
        try FileManager.default.createDirectory(at: root.appendingPathComponent("third/.git"), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("third/.safari-browser"), withDestinationURL: root.appendingPathComponent("gone"))
        XCTAssertThrowsError(try library(in: "third").list())
        XCTAssertThrowsError(try library(in: "third").find("form")) { XCTAssertTrue(message($0).contains("leads nowhere"), message($0)) }
        try FileManager.default.createDirectory(at: project.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data().write(to: project)
        XCTAssertThrowsError(try library().list()) { XCTAssertTrue(message($0).contains(".safari-browser/scripts"), message($0)) }
    }

    // MARK: Parameters

    // spectra-scenario: script-library / Parameters / what stops a run before the page is touched
    func testAMissingOrWrongParameterStopsTheRunBeforeItsFirstStep() async throws {
        let script = try NamedScript(Data(Self.form.utf8))
        let given: ([String], [String], [String: String]) throws -> [String: String] = {
            try script.values(arguments: $0, fromEnvironment: $1, environment: $2).values
        }
        XCTAssertEqual(try given(["id=123456"], [], [:]), ["id": "123456", "note": ""])
        XCTAssertEqual(try given(["id=123456", "note=a=b"], [], [:]), ["id": "123456", "note": "a=b"])
        XCTAssertEqual(try given([], ["id=FORM"], ["FORM": "654321"]), ["id": "654321", "note": ""])
        for (arguments, environment, word) in [
            ([], [], "'id' is missing (number of the form)"), (["id="], [], "'id' is missing"), (["id=12345"], [], "[0-9]{6}"), (["id=1234567"], [], "[0-9]{6}"), (["id=123456\n"], [], "[0-9]{6}"),
            (["id=123456", "other=1"], [], "number 2 of --arg"), (["id=123456", "other=1"], [], "(it has id, note)"), (["id=123456", "id=123457"], [], "'id' is given twice"), (["id"], [], "number 1"),
            ([], ["id=UNSET"], "id: there is no such environment variable"), (["id=123456"], ["id=FORM"], "'id' is given twice"),
        ] as [([String], [String], String)] {
            XCTAssertThrowsError(try given(arguments, environment, ["FORM": "123456"]), "\(arguments)") {
                XCTAssertTrue("\(($0 as? LocalizedError)?.errorDescription ?? "\($0)")".contains(word), "\($0)")
            }
        }
        // An empty value is none, also where a pattern would not take it.
        let digits = try NamedScript(Data(#"{"params": {"n": {"required": false, "pattern": "[0-9]+"}}, "steps": []}"#.utf8))
        XCTAssertEqual(try digits.values(arguments: ["n="], fromEnvironment: [], environment: [:]).values, ["n": ""])
        XCTAssertThrowsError(try digits.values(arguments: ["n=x"], fromEnvironment: [], environment: [:]))
        // The same as commands: the window that `--window` counts is not asked for before the parameters are right.
        try write("form", Self.form, to: project)
        let good = Machine()
        _ = try await good.run("form", ["--window", "2", "--arg", "id=123456"], in: library())
        XCTAssertEqual(good.steps, [["js", #""123456" + """#, "--window-id", "5822", "--pinned-from-window", "2"]])
        for options in [[], ["--arg", "id=1234567"], ["--arg", "id=123456", "--arg", "other=1"], ["--arg-env", "id=UNSET"]] {
            let machine = Machine()
            do {
                _ = try await machine.run("form", ["--window", "2"] + options, in: library())
                XCTFail("it ran with \(options)")
            } catch { XCTAssertFalse(machine.touched, "\(options): \(error)") }
        }
    }

    // spectra-scenario: script-library / Parameters / what only the values show
    func testAValueThatCannotWorkStopsTheRunBeforeItsFirstStep() async throws {
        let steps = ##"{"cmd": "click", "args": ["#go"]}"##
        try write("fill", ##"{"params": {"v": {}, "o": {"required": false}}, "steps": [\##(steps), {"cmd": "fill", "args": ["#f", "$v"]}, {"cmd": "fill", "args": ["#f", "$o"], "if": "$o exists"}]}"##, to: project)
        try write("wait", ##"{"params": {"v": {}}, "steps": [\##(steps), {"cmd": "wait", "args": ["--js", "$v"]}]}"##, to: project)
        try write("text", ##"{"params": {"v": {}}, "steps": [\##(steps), {"cmd": "fill --", "args": ["#f", "$v"]}]}"##, to: project)
        try write("beside", ##"{"params": {"v": {}}, "steps": [{"cmd": "get url", "var": "u"}, {"cmd": "fill", "args": ["#f", "$v$u"]}]}"##, to: project)
        // A secret beside a captured value, and one in a check that would need a process of its own.
        try write("mixed", ##"{"params": {"v": {}}, "steps": [{"cmd": "js", "args": ["1"], "var": "u"}, {"cmd": "wait", "args": ["--js", "$v === $u"]}]}"##, to: project)
        try write("check", ##"{"params": {"v": {}}, "steps": [\##(steps), {"cmd": "click", "args": ["#save", "--first-match"], "after": {"js": "f($v)", "equals": "1"}}]}"##, to: project)
        for (name, options, word) in [("fill", ["--arg", "v=-100"], "\"--\""), ("beside", ["--arg", "v=-100"], "\"--\""), ("wait", ["--arg-env", "v=TOKEN"], "`wait` cannot take a secret"),
                                      ("mixed", ["--arg-env", "v=TOKEN"], "`wait` cannot take a secret"), ("check", ["--url", "x", "--arg-env", "v=TOKEN"], "a check cannot take a secret")] {
            let machine = Machine()
            do {
                _ = try await machine.run(name, options, in: library(), environment: ["TOKEN": "tok-9f3"])
                XCTFail("\(name) ran")
            } catch {
                XCTAssertTrue(message(error).contains("step 1") && message(error).contains(word), message(error))
                XCTAssertFalse(message(error).contains("tok-9f3") || message(error).contains("-100"), message(error))
                XCTAssertFalse(machine.touched)
            }
        }
        let text = Machine()
        _ = try await text.run("text", ["--arg", "v=-100"], in: library())
        XCTAssertEqual(text.steps.last, ["fill", "--", "#f", "-100"])
        // One `-` alone is a value; with something behind it it is none, and what that is only the step knows.
        for (captured, last, code) in [("", ["fill", "#f", "-"], nil), ("x", ["get", "url"], "valueReadAsOption")] as [(String, [String], String?)] {
            let machine = Machine()
            machine.answer = { $0.first == "get" ? captured : "" }
            let run = try await machine.run("beside", ["--arg", "v=-"], in: library())
            XCTAssertEqual(machine.steps.last, last)
            XCTAssertEqual(run.output.contains("valueReadAsOption"), code != nil, run.output)
        }
    }

    func testNoMessageAboutTheArgumentsShowsWhatWasGiven() throws {
        let script = try NamedScript(Data(#"{"params": {"pw": {"secret": true}}, "steps": []}"#.utf8))
        for (arguments, environment) in [(["hunter2"], []), (["hunter2=x"], []), (["pw=hunter2"], []), ([], ["hunter2"]), ([], ["hunter2=x"]), ([], ["pw=hunter2"])] as [([String], [String])] {
            XCTAssertThrowsError(try script.values(arguments: arguments, fromEnvironment: environment, environment: [:])) {
                XCTAssertFalse(message($0).contains("hunter2"), message($0))
            }
        }
    }

    // spectra-scenario: script-library / Parameters / a script that is refused
    func testAScriptWhoseParametersCannotWorkIsRefused() throws {
        for (text, word) in [
            (#"{"steps": [], "stepz": 1}"#, "stepz"), (#"{"description": "x"}"#, "steps"), (#"{"params": {"1a": {}}, "steps": []}"#, "1a"),
            (#"{"params": {"a": {"pattern": "("}}, "steps": []}"#, "pattern"), (#"{"params": {"a": {"patern": "x"}}, "steps": []}"#, "patern"),
            (#"{"params": {"a": {"pattern": "(?x) [0-9]+ # the id"}}, "steps": []}"#, "line break"),
            // What a step captures is there for `after`, and not for `before`, also when both ask the same.
            (#"{"steps": [{"cmd": "get url", "var": "u", "before": {"js": "x", "equals": "$u"}, "after": {"js": "x", "equals": "$u", "within": 0}}]}"#, "$u is neither"),
            (#"{"params": {"a": {}}, "steps": [{"cmd": "js", "args": ["${raw:a}"]}]}"#, "raw"),
            (#"{"params": {"a": {}}, "steps": [{"cmd": "get url", "after": {"js": "${raw:a}", "equals": "x"}}]}"#, "raw"),
            (#"{"params": {"a": {}}, "steps": [{"cmd": "get url", "var": "u"}, {"cmd": "get url", "if": "$u equals \"${raw:a}\""}]}"#, "raw"),
            (#"{"params": {"a": {}}, "steps": [{"cmd": "get url", "var": "a"}]}"#, "'a', which is a parameter"),
            (#"{"params": {"a": {}}, "steps": [{"cmd": "js", "args": ["$b"]}]}"#, "$b is neither"),
            (#"{"params": {"a": {"required": "no"}}, "steps": []}"#, "required"),
            (#"{"params": {"mode": {}}, "steps": [{"cmd": "get url", "if": "$mdoe exists"}]}"#, "mdoe"),
            (#"{"params": {"a": {}}, "steps": [{"cmd": "clik"}]}"#, "clik"),
            (##"{"params": {"id": {}}, "steps": [{"cmd": "fill #f $id"}]}"##, "'args'"), (#"{"params": {"what": {}}, "steps": [{"cmd": "get $what"}]}"#, "'args'"),
            (##"{"params": {"v": {}}, "steps": [{"cmd": "fill #f ${raw:v}"}]}"##, "'args'"),
            // In code, where no value can stand: known before any value is, and so before the first step.
            (#"{"params": {"n": {}}, "steps": [{"cmd": "js", "args": ["'T: $n'"], "onError": "continue"}]}"#, "step 0: $n stands"),
            (#"{"steps": [{"cmd": "get url", "var": "u"}, {"cmd": "js --large", "args": ["f('$u')"]}]}"#, "step 1: $u stands"),
            (#"{"params": {"n": {}}, "steps": [{"cmd": "wait", "args": ["--js", "return document.title === $n"]}]}"#, "has to be an expression"),
            (#"{"params": {"n": {}}, "steps": [{"cmd": "wait", "args": ["--js=document.title === $n;"]}]}"#, "has to be an expression"),
            (#"{"params": {"n": {}}, "steps": [{"cmd": "get url", "before": {"js": "title === 'Form $n'", "equals": "true"}}]}"#, "step 0: $n stands"),
            (#"{"params": {"n": {}}, "steps": [{"cmd": "get url", "after": {"js": "'a' $n", "equals": "true"}}]}"#, "step 0: $n stands"),
        ] {
            XCTAssertThrowsError(try NamedScript(Data(text.utf8)), text) {
                XCTAssertTrue("\(($0 as? LocalizedError)?.errorDescription ?? "\($0)")".contains(word), "\(text): \($0)")
            }
        }
        for code in ["return document.title === $n", "if ($n) { f(); }", "document.title === `T: ${$n}`", "$n"] {
            XCTAssertNoThrow(try NamedScript(Data(#"{"params": {"n": {}}, "steps": [{"cmd": "js", "args": ["\#(code)"]}]}"#.utf8)), code)
        }
        // What captured text makes of code is not known before the run.
        XCTAssertNoThrow(try NamedScript(Data(#"[{"cmd": "get text", "var": "c"}, {"cmd": "js", "args": ["(${raw:c}) + $c"]}, {"cmd": "js", "args": ["'${raw:c} $c"]}]"#.utf8)))
        // A name that an earlier step captures is known, and so is a price.
        XCTAssertNoThrow(try NamedScript(Data(#"{"steps": [{"cmd": "get url", "var": "b"}, {"cmd": "js", "args": ["$b + '$5'"], "if": "$b exists"}]}"#.utf8)))
        XCTAssertNoThrow(try NamedScript(Data(##"{"params": {"a": {}}, "steps": [{"cmd": "fill", "args": ["#f", "\\${raw:a}"]}]}"##.utf8)), "a price in braces is text")
        XCTAssertNoThrow(try NamedScript(Data(#"[{"cmd": "get", "args": ["url"], "var": "u", "after": {"js": "location.href", "equals": "$u"}}]"#.utf8)))
    }

    // spectra-scenario: script-library / Parameters / a value with quotes and dollars
    func testAValueReachesThePageAsItWasGivenAndNeverAsCode() async throws {
        let script = try NamedScript(Data(##"{"params": {"v": {}}, "steps": [{"cmd": "js", "args": ["$v"]}, {"cmd": "fill", "args": ["#f", "$v"]}]}"##.utf8))
        for value in [#"a"b'c\d$v ${raw:v} `${x}`"#, "'); alert(1); ('", "\\$v", "行\n二"] {
            let steps = Steps(), values = try script.values(arguments: ["v=" + value], fromEnvironment: [], environment: [:])
            _ = try await ScriptInterpreter(dispatcher: steps, values: values.values).runSteps(script.steps, target: TargetOptions.parse([]))
            XCTAssertEqual(try JSONDecoder().decode(String.self, from: Data(steps.calls[0].args[0].utf8)), value)
            XCTAssertEqual(steps.calls[1].args, ["#f", value])
        }
    }

    // MARK: Checks

    /// One condition at two steps, and a name that is captured twice: each step takes the value of its moment, in `exec`
    /// and in a script with a name, whose conditions are read once when it is loaded (#703).
    // spectra-scenario: script-exec / a value that changes during the run / one condition at two steps
    func testAConditionIsAnsweredAnewAtEachStep() async throws {
        let steps = ##"[{"cmd":"get url","var":"v"},{"cmd":"get title","if":"$v equals \"one\""},{"cmd":"get url","var":"v"},{"cmd":"get title","if":"$v equals \"one\""},{"cmd":"js","args":["$v"]}]"##
        let words = [["get url"], ["get title"], ["get url"], ["js", #""two""#]], statuses = ["ok", "ok", "ok", "skipped", "ok"]
        let dispatcher = Steps()
        dispatcher.answers = ["one", "T", "two", "two"]
        let results = try await ScriptInterpreter(dispatcher: dispatcher).run(source: steps, target: TargetOptions.parse([]))
        XCTAssertEqual(dispatcher.calls.map { [$0.cmd] + $0.args }, words)
        XCTAssertEqual(results.map(\.status.rawValue), statuses)

        try write("changes", #"{"steps": \#(steps)}"#, to: project)
        let machine = Machine()
        var urls = ["one", "two"]
        machine.answer = { $0.contains("url") ? urls.removeFirst() : "T" }
        let output = try await machine.run("changes", [], in: library()).output
        XCTAssertEqual(machine.steps.map { $0.joined(separator: " ") }, words.map { $0.joined(separator: " ") })
        XCTAssertEqual((try JSONSerialization.jsonObject(with: Data(output.utf8)) as? [[String: Any]])?.map { $0["status"] as? String ?? "" }, statuses)
    }

    private func run(_ step: String, answers: [String], secrets: ScriptSecrets = ScriptSecrets([])) async throws -> (results: [StepResult], calls: [String]) {
        let steps = Steps()
        steps.answers = answers
        let script = try NamedScript(Data(#"{"params": {"n": {"required": false}}, "steps": [\#(step), {"cmd": "get url"}]}"#.utf8))
        let results = try await ScriptInterpreter(dispatcher: steps, values: ["n": "7"], redact: secrets.redacted).runSteps(script.steps, target: TargetOptions.parse(["--url", "x"]))
        return (results, steps.calls.map { ([$0.cmd] + $0.args + $0.target).joined(separator: " ") })
    }

    // spectra-scenario: script-exec / A step with a check / what runs
    func testAStepRunsOnlyAfterItsCheckAndTheNextOnlyAfterTheReadBack() async throws {
        let click = ##"{"cmd": "click", "args": ["#save"], "onError": "continue", "before": {"js": "title($n)", "equals": "Form $n"}, "after": {"js": "saved", "equals": "yes", "within": 1000}}"##
        let good = try await run(click, answers: ["Form 7", "", "no", "yes", "u"])
        XCTAssertEqual(good.calls, [#"js title("7") --url x"#, "click #save --url x", "js saved --url x", "js saved --url x", "get url --url x"])
        XCTAssertEqual(good.results.map(\.status), [.ok, .ok])
        // `continue` is about an error of the step. A check that fails ends the run.
        let wrong = try await run(click, answers: ["Form 8"])
        XCTAssertEqual(wrong.calls, [#"js title("7") --url x"#])
        XCTAssertEqual(wrong.results.map(\.errorCode), ["checkFailed"])
        XCTAssertTrue(wrong.results[0].errorMessage?.contains("Form 8") == true && wrong.results[0].errorMessage?.contains("was not run") == true, "\(wrong.results)")
        let never = try await run(click.replacingOccurrences(of: "1000", with: "0"), answers: ["Form 7", "", "no"])
        XCTAssertEqual(never.calls.count, 3)
        XCTAssertEqual(never.results.map(\.errorCode), ["readBackFailed"])
        XCTAssertTrue(never.results[0].errorMessage?.contains("ran") == true, "\(never.results)")
        // It is asked again until the time is over, and that is said.
        let late = try await run(click.replacingOccurrences(of: "1000", with: "300"), answers: ["Form 7", ""] + Array(repeating: "no", count: 9))
        XCTAssertGreaterThan(late.calls.count, 3, "\(late.calls)")
        XCTAssertEqual(late.results.map(\.errorCode), ["readBackFailed"])
        XCTAssertTrue(late.results[0].errorMessage?.contains("after 300 ms") == true, "\(late.results)")
        let usual = try ScriptInterpreter.parseScript(source: #"[{"cmd": "get url", "after": {"js": "1", "equals": "1"}}]"#, maxSteps: 5)
        XCTAssertEqual(usual[0].after?.within, 5000)
        // The check looks at the page that the step is about.
        let own = try await run(##"{"cmd": "click", "args": ["#save", "--url", "y"], "before": {"js": "1", "equals": "1"}}"##, answers: ["1"])
        XCTAssertEqual(Array(own.calls.prefix(2)), ["js 1 --url y --url x", "click #save --url y --url x"])
    }

    // spectra-scenario: script-exec / A step with a check / a step that fails
    func testAfterAStepThatFailedTheNextOneRunsOnlyWhenTheChangeIsThere() async throws {
        for (step, onError, answers, calls, code, words) in [
            ("#save", "continue", ["yes"], ["click #save", "js saved", "get url"], "elementNotFound", []),
            ("#save", "continue", ["no"], ["click #save", "js saved"], "readBackFailed", ["the step failed", "#save", "\"no\""]),
            ("$gone", "continue", ["no"], ["js saved"], "readBackFailed", ["the step failed", "gone", "\"no\""]),
            ("$gone", "continue", ["yes"], ["js saved", "get url"], "undefinedVariable", []),
            ("#save", "abort", [], ["click #save"], "elementNotFound", []),
        ] as [(String, String, [String], [String], String, [String])] {
            let steps = Steps(), what = "\(step), \(onError), \(answers)"
            steps.answers = answers; steps.fails = ["click"]
            let source = ##"[{"cmd": "click", "args": ["\##(step)"], "onError": "\##(onError)", "after": {"js": "saved", "equals": "yes", "within": 0}}, {"cmd": "get url"}]"##
            let list = try ScriptInterpreter.parseScript(source: source, maxSteps: 5)
            let results = try await ScriptInterpreter(dispatcher: steps).runSteps(list, target: TargetOptions.parse([]))
            XCTAssertEqual(steps.calls.map { ([$0.cmd] + $0.args).joined(separator: " ") }, calls, what)
            XCTAssertEqual(results.first?.errorCode, code, "\(what): \(results)")
            XCTAssertEqual(results.count, calls.last == "get url" ? 2 : 1, what)
            XCTAssertEqual(ScriptCommand.Run.stopped(list, results), calls.last != "get url", what)
            for word in words { XCTAssertTrue(results.first?.errorMessage?.contains(word) == true, "\(what): \(results)") }
        }
    }

    // spectra-scenario: script-exec / A step with a check / a step that fails before its words have their values
    func testAfterAStepThatFailedForWantOfAValueTheTabOfTheStepIsAsked() async throws {
        for (words, condition, calls, code) in [
            (##""--url", "$u", "#f", "$gone""##, "", [["js", "saved", "--url", "y"], ["get", "url"]], "undefinedVariable"),
            (##""--url=$u", "#f", "$gone""##, "", [["js", "saved", "--url", "y"], ["get", "url"]], "undefinedVariable"),
            (##""--url", "$gone", "#f", "x""##, "", [], "readBackFailed"),
        ] as [(String, String, [[String]], String)] {
            let steps = Steps()
            steps.answers = ["yes"]
            let source = ##"[{"cmd": "fill", "args": [\##(words)], "onError": "continue", "after": {"js": "saved", "equals": "yes", "within": 0}}, {"cmd": "get", "args": ["url"]}]"##
            let list = try ScriptInterpreter.parseScript(source: source, maxSteps: 5)
            let results = try await ScriptInterpreter(dispatcher: steps, values: ["u": "y"]).runSteps(list, target: TargetOptions.parse([]))
            XCTAssertEqual(steps.calls.map { [$0.cmd] + $0.args }, calls, words)
            XCTAssertEqual(results.first?.errorCode, code, "\(words): \(results)")
        }
    }

    /// The exit status of `exec` is not part of this (#558).
    // spectra-scenario: script-exec / continue on failure / what the result array has
    func testAStepThatFailsEndsTheRunOrIsFollowedByTheNext() async throws {
        for (onError, statuses) in [("", [StepResult.Status.ok, .ok, .error]), (#", "onError": "continue""#, [.ok, .ok, .error, .ok, .ok])] {
            let steps = Steps()
            steps.fails = ["click"]
            let get = #"{"cmd": "get url"}"#, click = ##"{"cmd": "click", "args": ["#save"]\##(onError)}"##
            let list = try ScriptInterpreter.parseScript(source: "[\([get, get, click, get, get].joined(separator: ","))]", maxSteps: 5)
            let results = try await ScriptInterpreter(dispatcher: steps).runSteps(list, target: TargetOptions.parse([]))
            XCTAssertEqual(results.map(\.status), statuses, onError)
            XCTAssertEqual(results.map(\.step), Array(statuses.indices), onError)
            XCTAssertEqual(steps.calls.count, statuses.count, "what the array has was run, and nothing else: \(onError)")
        }
    }

    // spectra-scenario: script-exec / A step with a check / the tab of the step
    func testACheckAsksInTheTabOfItsStep() async throws {
        func tabs(_ step: String, target: [String] = ["--url", "x"]) async throws -> [[String]] {
            let steps = Steps()
            steps.answers = ["1"]
            let list = try ScriptInterpreter.parseScript(source: "[" + step + "]", maxSteps: 5)
            _ = try await ScriptInterpreter(dispatcher: steps).runSteps(list, target: TargetOptions.parse(target))
            return steps.calls.map { CommandDispatch.invocation(cmd: $0.cmd, args: $0.args, sharedTargetArgs: $0.target) }
        }
        let check = #""before": {"js": "1", "equals": "1"}"#
        var calls = try await tabs(##"{"cmd": "click", "args": ["#save", "--first-match"], \##(check)}"##)
        XCTAssertEqual(calls, [["js", "1", "--first-match", "--url", "x"], ["click", "#save", "--first-match", "--url", "x"]])
        calls = try await tabs(##"{"cmd": "click", "args": ["#save", "--url=y"], \##(check)}"##)
        XCTAssertEqual(calls, [["js", "1", "--url", "y"], ["click", "#save", "--url=y"]])
        calls = try await tabs(##"{"cmd": "click --window-id 7", "args": ["#save"], \##(check)}"##)
        XCTAssertEqual(calls, [["js", "1", "--window-id", "7"], ["click", "--window-id", "7", "#save"]])
        calls = try await tabs(##"{"cmd": "fill", "args": ["--", "#f", "--url"], "before": {"js": "-n", "equals": "1"}}"##)
        XCTAssertEqual(calls, [["js", "--url", "x", "--", "-n"], ["fill", "--url", "x", "--", "#f", "--url"]])
        calls = try await tabs(#"{"cmd": "documents", "args": ["--profile", "Work"], \#(check)}"#)
        XCTAssertEqual(calls, [["js", "1", "--profile", "Work"], ["documents", "--profile", "Work", "--json"]])
        // A list of all tabs has no tab, but its check has one: `--window N` is read once for it as well.
        let list = try ScriptInterpreter.parseScript(source: #"[{"cmd": "documents", \#(check)}]"#, maxSteps: 5)
        XCTAssertTrue(ExecCommand.usesExecLevelTarget(list, marked: false))
        XCTAssertFalse(ExecCommand.usesExecLevelTarget(try ScriptInterpreter.parseScript(source: #"[{"cmd": "documents"}]"#, maxSteps: 5), marked: false))
        try write("tabs", #"[{"cmd": "documents", \#(check)}]"#, to: project)
        let machine = Machine()
        machine.answer = { _ in "1" }
        _ = try await machine.run("tabs", ["--window", "2"], in: library())
        let pinned = ["--window-id", "5822", "--pinned-from-window", "2"]
        XCTAssertEqual(machine.steps, [["js", "1"] + pinned, ["documents", "--json"] + pinned])
    }

    // spectra-scenario: script-exec / A step with a check / a check that cannot be asked
    func testACheckThatCannotBeAskedEndsTheRunToo() async throws {
        for (check, calls, code) in [(#""before": {"js": "title === 'Form $n'", "equals": "true"}"#, 0, "checkFailed"), (#""before": {"js": "1", "equals": "$gone"}"#, 0, "checkFailed"),
                                     (#""after": {"js": "1", "equals": "$gone"}"#, 1, "readBackFailed")] {
            let source = ##"[{"cmd": "click", "args": ["#a"], "onError": "continue", \##(check)}, {"cmd": "click", "args": ["#delete"]}]"##, steps = Steps()
            let results = try await ScriptInterpreter(dispatcher: steps, values: ["n": "7"]).run(source: source, target: TargetOptions.parse([]))
            XCTAssertEqual(steps.calls.count, calls, check)
            XCTAssertEqual(results.map(\.errorCode), [code], check)
            XCTAssertTrue(results[0].errorMessage?.contains(calls == 0 ? "was not run" : "the step ran") == true, "\(results)")
        }
    }

    // spectra-scenario: script-exec / A step with a check / what is compared
    func testACheckComparesTheTextByteForByte() async throws {
        let composed = "caf\u{E9}", decomposed = "cafe\u{301}"
        let step = #"{"cmd": "click", "args": ["a"], "before": {"js": "t", "equals": "\#(composed)"}}"#
        let other = try await run(step, answers: [decomposed]), same = try await run(step, answers: [composed])
        XCTAssertEqual(other.results.map(\.errorCode), ["checkFailed"])
        XCTAssertEqual(same.results.map(\.status), [.ok, .ok])
        // The value of a step has no line breaks at its ends, so those of a check are not compared either. Spaces are.
        for (expected, answer, code) in [(#"a\n"#, "a", nil), ("a", "a\n", nil), (#"\na\nb\n"#, "a\nb", nil), (#"a\nb"#, "ab", "checkFailed"), ("a ", "a", "checkFailed")] as [(String, String, String?)] {
            let run = try await run(#"{"cmd": "click", "args": ["a"], "before": {"js": "t", "equals": "\#(expected)"}}"#, answers: [answer])
            XCTAssertEqual(run.results.first?.errorCode, code, "\(expected) and \(answer)")
        }
        // Nothing is also what `js` prints when another page came while the code ran. So it has to be the answer twice.
        for key in ["before", "after"] {
            let empty = #"{"cmd": "click", "args": ["a"], "\#(key)": {"js": "t", "equals": ""\#(key == "after" ? #", "within": 0"# : "")}}"#, first = key == "after" ? [""] : []
            let twice = try await run(empty, answers: first + ["", "", ""]), other = try await run(empty, answers: first + ["", "the new page"])
            XCTAssertEqual(twice.results.map(\.status), [.ok, .ok], key); XCTAssertEqual(twice.calls.filter { $0.hasPrefix("js t") }.count, 2, key)
            XCTAssertNotNil(other.results.first?.errorCode, key); XCTAssertEqual(other.calls.filter { $0.hasPrefix("js t") }.count, 2, key)
        }
    }

    // spectra-scenario: script-library / Secrets / a check that quotes a secret
    func testAMessageOfACheckQuotesNoSecret() async throws {
        for secret in [#"p"a/ss$w\#n"#, String(repeating: "k3y-", count: 80)] {
            let secrets = ScriptSecrets([secret])
            let equals = String(decoding: try JSONEncoder().encode(secret.replacingOccurrences(of: "$", with: "\\$")), as: UTF8.self)
            for (check, answer) in [(#"{"js": "v", "equals": \#(equals)}"#, "empty"), (#"{"js": "v", "equals": "x"}"#, secret)] {
                let wrong = try await run(#"{"cmd": "click", "args": ["a"], "before": \#(check)}"#, answers: [answer], secrets: secrets)
                let text = StepResult.encodeArray(secrets.redacted(wrong.results))
                XCTAssertTrue(text.contains("(secret)"), text)
                XCTAssertFalse(text.contains("k3y-") || text.contains("ss$w"), text)
            }
        }
        // The same through `script run`, where the page shows the secret and the script asks for something else.
        try write("ask", #"{"params": {"pw": {"secret": true}}, "steps": [{"cmd": "click", "args": ["a"], "before": {"js": "v", "equals": "x"}}]}"#, to: project)
        let machine = Machine(), secret = String(repeating: "k3y-", count: 80)
        machine.answer = { _ in secret }
        let run = try await machine.run("ask", ["--arg-env", "pw=PASSWORD"], in: library(), environment: ["PASSWORD": secret])
        XCTAssertTrue(run.stopped && run.output.contains("(secret)"), run.output)
        XCTAssertFalse(run.output.contains("k3y-"), run.output)
    }

    // spectra-scenario: script-library / Secrets / a secret with line breaks
    func testASecretWithLineBreaksIsFoundAsAStepOrAPageGivesItBack() async throws {
        try write("read", ##"{"params": {"pw": {"secret": true}}, "steps": [{"cmd": "fill", "args": ["#p", "$pw"]}, {"cmd": "js", "args": ["1"]}, {"cmd": "js", "args": ["$pw"]}]}"##, to: project)
        for (secret, given) in [("hunter2\n", "hunter2\n"), ("hunter2\r", "hunter2\r"), ("hunter2\r\n", "hunter2"), (" hunter2 \n", "hunter2"), ("hun\r\nter2", "hun\nter2"), ("hun\r\nter2", "hunter2"), ("hun\nter2\n", "hunter2"),
                                // As the text of a dialog has it, on one line and with one space for several (#570).
                                ("hun  ter2", "hun ter2"), ("hun \n\n ter2 ", "hun ter2")] {
            let machine = Machine()
            machine.answer = { $0.prefix(2) == ["js", "1"] ? "[" + given : "" }
            let run = try await machine.run("read", ["--arg-env", "pw=PASSWORD", "--window-id", "4711"], in: library(), environment: ["PASSWORD": secret])
            let results = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(run.output.utf8)) as? [[String: Any]])
            XCTAssertEqual(results.dropFirst().map { $0["value"] as? String }, ["[(secret)", "(secret)"], "\(secret.debugDescription): \(run.output)")
        }
        // `find` quotes what it searched for, for a shell.
        for (secret, searched) in [("it's  not 'here'\n", "it's  not 'here'"), (#"a\b'c"#, #"a\\b'c"#), ("\u{0301}it's", "\u{0301}it's"), ("caf\u{E9}'s", "caf\u{E9}'s"), ("cafe\u{301}'s", "cafe\u{301}'s")] {
            let said = ScriptSecrets(["caf\u{E9}'s", "cafe\u{301}'s", secret]).redacted("find text \(searched.singleQuotedForShell): no element has it")
            XCTAssertEqual(Array(said.unicodeScalars), Array("find text '(secret)': no element has it".unicodeScalars), "\(secret.debugDescription): \(said)")
        }
    }

    /// A page can answer with the JSON of a text that has JSON in it (#570).
    // spectra-scenario: script-library / Secrets / JSON inside of JSON
    func testASecretInsideOfJSONInsideOfJSONIsTakenOut() throws {
        for secret in [#"p"a/ss$w"#, "two\nlines", #"back\slash"#, "ümlaut\t"] {
            let secrets = ScriptSecrets([secret])
            for options in [JSONSerialization.WritingOptions.fragmentsAllowed, [.fragmentsAllowed, .withoutEscapingSlashes]] {
                func json(_ value: Any) throws -> String { String(decoding: try JSONSerialization.data(withJSONObject: value, options: options), as: UTF8.self) }
                let once = try json(["p": secret]), twice = try json(["inner": once])
                XCTAssertEqual(secrets.redacted(once), #"{"p":"(secret)"}"#, secret.debugDescription)
                XCTAssertEqual(secrets.redacted(twice), #"{"inner":"{\"p\":\"(secret)\"}"}"#, secret.debugDescription)
            }
        }
    }

    /// What a page threw, and the text of a dialog, are shown with escapes in the place of control characters (#581).
    // spectra-scenario: script-library / Secrets / a secret with a control character in an error
    func testASecretIsFoundWhereItsControlCharactersAreEscaped() throws {
        for secret in ["a\u{1B}b\"c", "tab\there\\n", "two\n\"lines\"", "sep\u{2028}\"x", "turn\u{202E}'s", "a'b\u{1B}\"c", "\u{301}a\u{1B}b\"", "\u{9B}1m\\", "a\\\u{1B}b"] {
            let secrets = ScriptSecrets([secret])
            func json(_ text: String) throws -> String { String(decoding: try JSONSerialization.data(withJSONObject: text, options: .fragmentsAllowed), as: UTF8.self) }
            for show in [TerminalText.visible, { TerminalText.escaped($0) }, UploadFrame.oneLine] as [(String) -> String] {
                for (text, wanted) in [("[" + secret + "]", "[(secret)]"), (try json(secret), "\"(secret)\""), (try json(json(secret)), #""\"(secret)\"""#), (secret.singleQuotedForShell, "'(secret)'")] {
                    XCTAssertEqual(secrets.redacted(show(text)), show(wanted), "\(secret.debugDescription): \(show(text))")
                }
            }
        }
        // The dialog has one space for several, also in the JSON of the secret.
        let folded = ScriptSecrets(["alpha  beta\n\"gamma"]).redacted(TerminalText.escaped(#""alpha beta\n\"gamma""#))
        XCTAssertEqual(folded, #"\"(secret)\""#)
        // The message of a step has no spaces at its ends, and lost them after the escapes were written.
        for secret in ["key\t ", "\talpha ", "vault\u{C} ", "end\u{2028} "] {
            let message = TerminalText.visible("JavaScript error: " + secret).trimmingCharacters(in: .whitespacesAndNewlines)
            XCTAssertEqual(ScriptSecrets([secret]).redacted(message), "JavaScript error: (secret)", message)
        }
        // Only what is shown has these forms: a word of a step that looks like one is not the secret.
        XCTAssertFalse(ScriptSecrets(["a\u{1B}b"]).isIn(#"a\u{1B}b"#))
    }

    /// `snapshot` shows the control characters of a label as escapes, and a script can capture what it prints (#664).
    // spectra-scenario: script-library / Secrets / a captured listing that shows the secret with escapes
    func testASecretThatACapturedListingShowsWithEscapesStartsNoProcess() async {
        for secret in ["a\u{1B}b", "a\u{202E}b", "a\tb", "a\nb"] {
            final class Started: @unchecked Sendable { var arguments: [[String]] = [] }
            let started = Started()
            var processes = ScriptProcesses()
            processes.step = { _, arguments, _ in started.arguments.append(arguments); return "" }
            let dispatcher = SecretStepDispatcher(secrets: ScriptSecrets([secret], named: ["key": secret]), processes: processes, note: { _ in }, environment: [:])
            let captured = #"@e1  button  aria-label=""# + TerminalText.visible(secret) + "\""
            do {
                _ = try await dispatcher.dispatch(cmd: "wait", args: ["--for-url", captured], sharedTargetArgs: [])
                XCTFail("ran with \(captured)")
            } catch { XCTAssertTrue("\(error)".contains("cannot take a secret") && "\(error)".contains("`key`"), "\(error)") }
            XCTAssertEqual(started.arguments, [], captured)
        }
    }

    /// `snapshot` folds the text of a heading, a link or a button as JavaScript does, with a tab and a no-break space too (#669).
    // spectra-scenario: script-library / Secrets / a secret that a listing folds
    func testASecretIsFoundWhereAListingFoldsItsWhitespace() throws {
        let context = try XCTUnwrap(JSContext())
        func folded(_ text: String) throws -> String {
            try XCTUnwrap(context.objectForKeyedSubscript("fold").call(withArguments: [text])?.toString())
        }
        context.evaluateScript(#"function fold(s) { return s.trim().replace(/\s+/g, ' '); }"#)
        for secret in ["alpha\tbeta", "alpha\u{A0}\u{A0}beta", "\talpha \t beta\u{3000}", "a\t\u{1B}b\"c", "two\n\tlines", "a\u{FEFF}b"] {
            let secrets = ScriptSecrets([secret]), line = "@e1  button  \"Key: " + (try folded("\n " + secret + "\n")) + "\""
            XCTAssertEqual(secrets.redacted(TerminalText.visible(line)), "@e1  button  \"Key: (secret)\"", line.debugDescription)
            let json = String(decoding: try JSONSerialization.data(withJSONObject: ["text": try folded(secret)]), as: UTF8.self)
            XCTAssertEqual(secrets.redacted(json), #"{"text":"(secret)"}"#)
            // A word of a step that looks like the folded one is not the secret, and a space alone is none.
            XCTAssertFalse(secrets.isShownIn(try folded(secret)))
        }
        XCTAssertEqual(ScriptSecrets(["\t"]).redacted("a b"), "a b")
        // An input took the line break out before, and an element can show the JSON of the value.
        for secret in ["alpha\nbeta\tgamma", "al\tpha\r\nbeta", "al\u{A0}pha\n beta"] {
            let given = secret.replacingOccurrences(of: "\r\n", with: "").replacingOccurrences(of: "\n", with: "")
            XCTAssertEqual(ScriptSecrets([secret]).redacted("[" + (try folded(given)) + "]"), "[(secret)]", secret.debugDescription)
        }
        for secret in ["al\tpha\u{A0}beta", "al\npha\u{A0}beta"] {
            let json = String(decoding: try JSONEncoder().encode(["k": secret]), as: UTF8.self)
            XCTAssertEqual(ScriptSecrets([secret]).redacted(TerminalText.visible(try folded(json))), #"{"k":"(secret)"}"#, secret.debugDescription)
        }
        // Every character, as JavaScript folds it.
        for value in UInt32(0)...0xFFFF {
            guard let scalar = UnicodeScalar(value) else { continue }
            let text = "x\(scalar)\(scalar)y"
            XCTAssertEqual(ScriptSecrets.folded(text), try folded(text), String(value, radix: 16))
        }
    }

    /// What one form takes is still there for the others.
    // spectra-scenario: script-library / Secrets / forms that overlap
    func testFormsThatOverlapLeaveNoPartOfASecret() {
        for (secrets, text, wanted) in [(["\u{1B}alpha\\"], TerminalText.visible("\u{1B}alpha\\\u{1B}alpha\\"), "(secret)"),
                                        (["a\tTOKENa"], #"a\tTOKENa\u{9}TOKENa"#, "(secret)"), (["x\tvaultx\\t"], TerminalText.visible("x\\tvaultx\tvaultx\\t"), "(secret)"),
                                        (["x\u{1B}p", "p4ssw0d"], #"[x\u{1B}p4ssw0d]"#, "[(secret)]"), (["abab"], "xababab-abab", "x(secret)-(secret)"), (["ab"], "ababc", "(secret)(secret)c"), (["ab", "b"], "ab b", "(secret) (secret)")] {
            XCTAssertEqual(ScriptSecrets(secrets).redacted(text), wanted, "\(secrets) \(text)")
        }
        // As from a process of its own, and from a page that gives a long row back.
        final class Sink: @unchecked Sendable { var all: [String] = []; func add(_ text: String) { all.append(text) } }
        let sink = Sink()
        ScriptSecrets(["a\u{1B}b"]).writer { sink.add($0) }(#"JavaScript error: a\u{1B}b"#)
        XCTAssertEqual(sink.all, ["JavaScript error: (secret)"])
        let many = ScriptSecrets((16..<48).map { String(repeating: "a", count: $0) })
        XCTAssertEqual(many.redacted("b" + String(repeating: "a", count: 300_000) + "b"), "b(secret)b")
        XCTAssertEqual(ScriptSecrets(["ab", "ba"]).redacted(String(repeating: "ab", count: 200_000) + "c"), "(secret)c")
        XCTAssertEqual(ScriptSecrets(["ab"]).redacted("éab"), "é(secret)")
        XCTAssertEqual(ScriptSecrets(["pa?s", "s#x"]).redactedInAddress("https://a.example/pa?s#x/y"), "https://a.example/(secret)?/y")
    }

    // spectra-scenario: script-exec / unknown key is rejected / a check with a key that it does not have
    func testACheckThatCannotWorkIsRefusedAndAScriptWithOneRunsStepByStep() throws {
        for (check, word) in [(#""before": {"js": "1"}"#, "equals"), (#""before": {"js": "1", "equals": "1", "within": 5}"#, "within"),
                              (#""after": {"js": "1", "equals": "1", "within": -1}"#, "within"), (#""after": {"js": "1", "equals": "1", "within": 600001}"#, "within"),
                              (#""after": {"js": "1", "equals": "1", "within": 0.5}"#, "within"), (#""after": {"js": "1", "equals": 1}"#, "equals"),
                              (#""after": "x""#, "after"), (#""after": {"js": "1", "equals": "1", "x": 1}"#, "x")] {
            XCTAssertThrowsError(try ScriptInterpreter.parseScript(source: #"[{"cmd": "get url", \#(check)}]"#, maxSteps: 5), check) {
                XCTAssertTrue(($0 as? ScriptParseError)?.message.contains(word) == true, "\($0)")
            }
        }
        XCTAssertNoThrow(try ScriptInterpreter.parseScript(source: #"[{"cmd": "get url", "after": {"js": "1", "equals": "1", "within": 600000}}]"#, maxSteps: 5))
    }

    // spectra-scenario: script-exec / a step with a check / one check is enough
    func testAScriptWithACheckIsNotSentToTheDaemon() async throws {
        func route(_ source: String) -> ExecCommand.Route { ExecCommand.route(source: source, maxSteps: 5, pacingEnabled: false, daemonOptedIn: true) }
        guard case .daemon = route(#"[{"cmd": "get url"}]"#) else { return XCTFail("without a check it is sent") }
        for key in ["before", "after"] {
            let source = #"[{"cmd": "get url", "\#(key)": {"js": "1", "equals": "1"}}]"#
            XCTAssertEqual(route(source), .subprocess, key)
            let step = try ScriptInterpreter.parseScript(source: source, maxSteps: 5)[0]
            XCTAssertEqual((step.toDictionary()[key] as? [String: Any])?["equals"] as? String, "1", "no reader may miss it: \(key)")
        }
    }

    // MARK: Secrets

    // spectra-scenario: script-library / Secrets / where the value goes
    func testASecretIsInNoArgumentOfAProcessAndInNoOutput() async throws {
        let secret = #"p"a/ss$w"#, machine = Machine()
        try write("login", ##"{"params": {"pw": {"secret": true}, "user": {}}, "steps": [{"cmd": "fill", "args": ["#u", "$user"]}, {"cmd": "fill", "args": ["#p", "$pw"]}, {"cmd": "js", "args": ["$pw"]}, {"cmd": "get url"}, {"cmd": "js", "args": ["1"]}]}"##, to: project)
        machine.answer = { ["get url": "https://x.example/?p=" + secret, "js 1": #"{"p":"p\"a/ss$w"}"#][$0.prefix(2).joined(separator: " ")] ?? "" }
        machine.stderr = "title \(secret) here\n"
        let given = ["--arg", "user=me", "--arg-env", "pw=PASSWORD", "--window-id", "4711"]
        let run = try await machine.run("login", given, in: library(), environment: ["PASSWORD": secret])
        XCTAssertFalse(run.stopped, run.output)
        // Only the steps without the secret get a process of their own, and AppleScript with it is on the standard input.
        XCTAssertEqual(machine.steps.map { $0.prefix(3).joined(separator: " ") }, ["fill #u me", "get url --window-id", "js 1 --window-id"])
        XCTAssertFalse(machine.osascript.isEmpty)
        XCTAssertTrue(machine.osascript.allSatisfy { [["-"], ["-s", "s", "-"]].contains($0.arguments) }, "\(machine.osascript.map(\.arguments))")
        XCTAssertTrue(machine.osascript.contains { $0.input.contains("ss$w") }, "the page gets it")
        for text in [run.output] + machine.notes { XCTAssertFalse(text.contains("ss$w"), text) }
        XCTAssertTrue(run.output.contains("x.example\\/?p=(secret)"), run.output)
        XCTAssertTrue(machine.notes.contains("title (secret) here\n"), "\(machine.notes)")
        XCTAssertEqual(machine.avoided, [true, true, true], "the daemon writes the answer of a page to its log")
        try write("open", #"[{"cmd": "get url"}]"#, to: project)
        let without = Machine(); _ = try await without.run("open", ["--window-id", "4711"], in: library())
        XCTAssertEqual(without.avoided, [false], "a run without a secret")
        let results = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(run.output.utf8)) as? [[String: Any]])
        XCTAssertEqual(results.map { $0["value"] as? String }, ["", "", "(secret)", "https://x.example/?p=(secret)", #"{"p":"(secret)"}"#])
        do {
            _ = try await machine.run("login", ["--arg", "user=me", "--arg", "pw=x"], in: library())
            XCTFail("a secret on the command line")
        } catch { XCTAssertTrue(message(error).contains("--arg-env"), message(error)) }
        // A step that has to have a process of its own cannot take one, and the script says so before anything runs.
        XCTAssertThrowsError(try NamedScript(Data(#"{"params": {"pw": {"secret": true}}, "steps": [{"cmd": "wait", "args": ["--js", "$pw"]}]}"#.utf8))) {
            XCTAssertTrue("\($0)".contains("wait"), "\($0)")
        }
        do {
            _ = try await SecretStepDispatcher(secrets: ScriptSecrets([secret])).dispatch(cmd: "wait", args: ["--js", "'" + secret + "'"], sharedTargetArgs: [])
            XCTFail("a secret went to a process of its own")
        } catch let error as ScriptDispatchError { XCTAssertFalse(error.message.contains("ss$w"), error.message) }
    }

    /// The process of a step as it is started: what it writes to stderr goes where the run says, and it is told to keep away
    /// from the daemon.
    func testTheProcessOfAStepKeepsAwayFromTheDaemon() async throws {
        for avoids in [true, false] {
            let notes = ExecSubprocessOutputTests.Output()
            let said = try await CommandDispatch.$avoidsDaemon.withValue(avoids) {
                try await ScriptProcesses().step("/bin/sh", ["-c", "echo note >&2; env"]) { notes.append($0) }
            }
            XCTAssertEqual(notes.text, "note\n")
            let environment = Dictionary(said.split(separator: "\n").compactMap { line -> (String, String)? in
                let pair = line.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false); return pair.count == 2 ? (String(pair[0]), String(pair[1])) : nil
            }) { $1 }
            XCTAssertEqual(SafariBridge.shouldUseDaemon(flag: false, env: environment, socketExists: { _ in true }), !avoids)
            XCTAssertEqual(environment["PATH"], ProcessInfo.processInfo.environment["PATH"], "the rest is as it was")
        }
    }

    // spectra-scenario: script-library / Secrets / a step with a secret does what the command does
    // spectra-scenario: script-library / Secrets / a value that a step has in its own words
    func testAStepWithASecretDoesWhatItsCommandDoes() async throws {
        let environment = ["PASSWORD": "hunter2"], given = ["--arg-env", "pw=PASSWORD"]
        /// The tabs that a script with the secret is sent to.
        func tabs(_ machine: Machine) -> Set<String> {
            Set(machine.osascript.filter { $0.input.contains("hunter2") }.map {
                $0.input.range(of: "tab [0-9]+ of window id [0-9]+", options: .regularExpression).map { [text = $0.input] in String(text[$0]) } ?? "none"
            })
        }
        // Code that throws, or that is none, is an error, and the next step does not run.
        for code in ["missing.value = $pw", "return $pw +"] {
            try write("broken", #"{"params": {"pw": {"secret": true}}, "steps": [{"cmd": "js", "args": ["\#(code)"]}, {"cmd": "click", "args": ["a"]}]}"#, to: project)
            let machine = Machine()
            do {
                let run = try await machine.run("broken", given + ["--window-id", "4711"], in: library(), environment: environment)
                XCTAssertTrue(run.stopped && run.output.contains("\"error\""), run.output)
            } catch { XCTAssertTrue(message(error).contains("step 0"), message(error)) }
            XCTAssertTrue(machine.steps.isEmpty, code)
        }
        // Two tabs match: the first is used, and the person is told.
        for step in [##"{"cmd": "fill", "args": ["#p", "$pw"]}"##, #"{"cmd": "js", "args": ["return $pw"]}"#] {
            try write("first", #"{"params": {"pw": {"secret": true}}, "steps": [\#(step)]}"#, to: project)
            let machine = Machine()
            _ = try await machine.run("first", given + ["--url", "work.example", "--first-match"], in: library(), environment: environment)
            XCTAssertEqual(machine.notes.filter { $0.contains("--first-match") }.count, 1, "\(step): \(machine.notes)")
            XCTAssertEqual(tabs(machine), ["tab 1 of window id 5822"], step)
            // Each step says it, as each has a process of its own without a secret.
            try write("both", #"{"params": {"pw": {"secret": true}}, "steps": [\#(step), \#(step)]}"#, to: project)
            let two = Machine()
            _ = try await two.run("both", given + ["--url", "work.example", "--first-match"], in: library(), environment: environment)
            XCTAssertEqual(two.notes.filter { $0.contains("--first-match") }.count, 2, "\(step): \(two.notes)")
            XCTAssertTrue(two.limits.count > 2 && !two.limits.contains(nil), "each script ends when its caller wants it to: \(two.limits)")
        }
        // The words of a step mean the same in `cmd` and in `args`, and `--url=x` the same as `--url x`.
        for step in [##"{"cmd": "fill", "args": ["--url=work.example/a2", "#p", "$pw"]}"##, ##"{"cmd": "fill --url work.example/a2", "args": ["#p", "$pw"]}"##,
                     #"{"cmd": "storage local", "args": ["set", "k", "$pw", "--url", "work.example/a2"]}"#, #"{"cmd": "storage", "args": ["local", "set", "--url=work.example/a2", "k", "$pw"]}"#] {
            try write("words", #"{"params": {"pw": {"secret": true}}, "steps": [\#(step)]}"#, to: project)
            let machine = Machine()
            _ = try await machine.run("words", given + ["--url", "nowhere"], in: library(), environment: environment)
            XCTAssertTrue(machine.steps.isEmpty, step)
            XCTAssertEqual(tabs(machine), ["tab 2 of window id 5822"], "\(step): \(machine.osascript)")
        }
        XCTAssertThrowsError(try NamedScript(Data(##"{"params": {"pw": {"secret": true}}, "steps": [{"cmd": "fill", "args": ["#p", "$pw", "--first-match"]}]}"##.utf8))) {
            XCTAssertTrue(message($0).contains("leave --first-match out"), message($0))
        }
        // The same reason when a captured value brings the secret in, which only the run shows.
        try write("captured", ##"{"params": {"pw": {"secret": true}}, "steps": [{"cmd": "js", "args": ["return $pw"], "var": "u"}, {"cmd": "fill", "args": ["#p", "$u", "--first-match"]}]}"##, to: project)
        let captured = Machine()
        let run = try await captured.run("captured", given + ["--window-id", "4711"], in: library(), environment: environment)
        XCTAssertTrue(run.stopped && run.output.contains("secretInAnArgument") && run.output.contains("leave --first-match out"), run.output)
        XCTAssertTrue(captured.steps.isEmpty, "\(captured.steps)")
        // The value is in the words of the step itself: the error says whose it is, and not the value (#570).
        try write("words", #"{"params": {"pw": {"secret": true}, "other": {"secret": true}}, "steps": [{"cmd": "wait", "args": ["1000"]}]}"#, to: project)
        let own = Machine()
        do {
            _ = try await own.run("words", ["--arg-env", "pw=PASSWORD", "--arg-env", "other=OTHER", "--window-id", "4711"], in: library(), environment: ["PASSWORD": "1000", "OTHER": "2000"])
            XCTFail("the process of the step would show the value")
        } catch {
            XCTAssertTrue(message(error).hasSuffix("The words of the step contain the value of `pw`"), message(error)); XCTAssertFalse(message(error).contains("1000"), message(error))
        }
        XCTAssertTrue(own.steps.isEmpty, "\(own.steps)")
        XCTAssertTrue(run.output.contains("The words of the step, with the captured values put in, contain the value of `pw`"), run.output)
        // Nor does the name of the parameter when only the run shows it.
        try write("captured", ##"{"params": {"hunter2pw": {"secret": true}}, "steps": [{"cmd": "js", "args": ["return $hunter2pw"], "var": "u"}, {"cmd": "fill", "args": ["#p", "$u", "--first-match"]}]}"##, to: project)
        let named = try await Machine().run("captured", ["--arg-env", "hunter2pw=PASSWORD", "--window-id", "4711"], in: library(), environment: environment)
        XCTAssertTrue(named.output.contains("contain the value of `(secret)pw`"), named.output); XCTAssertFalse(named.output.contains("hunter2"), named.output)
        // Neither the command that is quoted nor the name of the parameter shows it, and a text that is not quite the secret is none.
        for (name, secret, step) in [("pw", "1000", #"{"cmd": "wait 1000"}"#), ("pin1000", "1000", #"{"cmd": "wait", "args": ["1000"]}"#), ("cauchy", "cauchy", #"{"cmd": "wait", "args": ["1000", "--jitter", "cauchy"]}"#)] {
            try write("shown", #"{"params": {"\#(name)": {"secret": true}}, "steps": [\#(step)]}"#, to: project)
            let machine = Machine()
            do {
                _ = try await machine.run("shown", ["--arg-env", "\(name)=PASSWORD", "--window-id", "4711"], in: library(), environment: ["PASSWORD": secret])
                XCTFail("\(step): the process of the step would show the value")
            } catch { XCTAssertTrue(message(error).contains("(secret)"), message(error)); XCTAssertFalse(message(error).contains(secret), message(error)) }
            XCTAssertTrue(machine.steps.isEmpty, "\(machine.steps)")
        }
        try write("near", #"{"params": {"pw": {"secret": true}}, "steps": [{"cmd": "wait", "args": ["--js", "'hun ter2'"]}]}"#, to: project)
        let near = Machine()
        _ = try await near.run("near", ["--arg-env", "pw=PASSWORD", "--window-id", "4711"], in: library(), environment: ["PASSWORD": "hun  ter2"])
        XCTAssertEqual(near.steps.count, 1, "one space is not two: \(near.steps)")
        // Behind `--` a password can begin with a minus sign.
        for step in [##"{"cmd": "fill", "args": ["--", "#p", "$pw"]}"##, ##"{"cmd": "fill --", "args": ["#p", "$pw"]}"##] {
            try write("minus", #"{"params": {"pw": {"secret": true}}, "steps": [\#(step)]}"#, to: project)
            let machine = Machine()
            let run = try await machine.run("minus", given + ["--window-id", "4711"], in: library(), environment: ["PASSWORD": "-7up"])
            XCTAssertFalse(run.stopped, run.output)
            XCTAssertTrue(machine.steps.isEmpty && machine.osascript.contains { $0.input.contains("-7up") }, step)
        }
    }

    /// With pacing on, a step with a secret waits as a step that has a process of its own does. A machine under load only
    /// makes this longer.
    func testAStepWithASecretWaitsWhenPacingIsOn() async throws {
        try write("login", ##"{"params": {"pw": {"secret": true}}, "steps": [{"cmd": "fill", "args": ["#p", "$pw"]}, {"cmd": "fill", "args": ["#q", "$pw"]}]}"##, to: project)
        let pacing = ["SAFARI_BROWSER_PACING": "cauchy", "SAFARI_BROWSER_PACING_MIN_MS": "300", "SAFARI_BROWSER_PACING_MAX_MS": "400", "SAFARI_BROWSER_PACING_MEDIAN_MS": "350"]
        let machine = Machine(), began = ContinuousClock.now
        let run = try await machine.run("login", ["--arg-env", "pw=PASSWORD", "--window-id", "4711"], in: library(), environment: pacing.merging(["PASSWORD": "x-9f3"]) { a, _ in a })
        XCTAssertFalse(run.stopped, run.output)
        XCTAssertGreaterThanOrEqual(ContinuousClock.now - began, .milliseconds(600), "each of the two waits")
    }

    /// #493: the flags are usage errors, and the variable is said to have no effect on the run.
    func testTheMarkerOfTheEnvironmentIsNotAppliedAndThatIsSaid() async throws {
        try write("one", #"[{"cmd": "get url"}]"#, to: project)
        for (value, count) in [("1", 1), ("persist", 1), ("0", 0)] {
            let machine = Machine()
            _ = try await machine.run("one", [], in: library(), environment: ["SAFARI_BROWSER_MARK_TAB": value])
            XCTAssertEqual(machine.notes.filter { $0.contains("SAFARI_BROWSER_MARK_TAB") }.count, count, value)
        }
    }

    /// An address is cut at its first `?` or `#` also when that is in the secret, or what stands behind it would be shown.
    // spectra-scenario: script-library / Secrets / an address that ends inside of a secret
    func testAnAddressEndsWhereItEndsAlsoInsideOfASecret() {
        for (secret, path, shown) in [("pa#ss", "u/pa#ss&token=XYZ", "u/(secret)#…"), ("a?b#c", "u/a?b#c/XYZ", "u/(secret)?…"), ("pass", "u/pass?token=XYZ", "u/(secret)?…"), ("XYZ", "u/a#XYZ", "u/a#…")] {
            XCTAssertEqual(URLText.$secretsOut.withValue(ScriptSecrets([secret]).redactedInAddress) { URLText.redactURL("https://a.example/" + path) }, "https://a.example/" + shown)
        }
    }

    // spectra-scenario: script-library / Secrets / a long value in the address of a page
    func testAnAddressIsShortenedAfterTheSecretIsTakenOut() async throws {
        let token = String(repeating: "Ab3-", count: 75), address = "https://a.example/verify/" + token
        XCTAssertTrue(JSCommand.navigationNote(for: address).contains("Ab3-"), "premise: it is longer than what is shown")
        let note = URLText.$secretsOut.withValue(ScriptSecrets([token]).redactedInAddress) { JSCommand.navigationNote(for: address) }
        XCTAssertTrue(note.contains("https://a.example/verify/(secret))") && !note.contains("Ab3-"), note)
        // The step itself: its code goes there, so no answer comes back, and the tab has the new address.
        try write("go", ##"{"params": {"t": {"secret": true}}, "steps": [{"cmd": "js", "args": ["location = '/verify/' + $t"]}, {"cmd": "get url"}]}"##, to: project)
        let machine = Machine()
        machine.page.url = "https://a.example/login"
        machine.page.forced = { $0.contains(token) ? "" : nil }
        machine.safari = PinFakeSafari(windows: [(id: 4711, profile: "Home", tabs: [address])])
        // In the step after it, whatever shortens the address in this process.
        machine.answer = { _ in URLText.redactURL(address) }
        let run = try await machine.run("go", ["--arg-env", "t=TOKEN", "--window-id", "4711"], in: library(), environment: ["TOKEN": token])
        XCTAssertFalse(run.stopped, run.output)
        XCTAssertEqual(machine.notes, [note])
        XCTAssertTrue(run.output.contains("(secret)") && !run.output.contains("Ab3-"), run.output)
    }

    // spectra-scenario: script-library / Secrets / the command line of osascript
    func testAScriptWithASecretReachesOsascriptOnItsStandardInput() async throws {
        // Through what a run uses when nothing takes its place. The script says what the arguments of its process are.
        for options in [["-"], ["-s", "s", "-"]] {
            let shown = try await ScriptProcesses().osascript(options, #"do shell script "/bin/ps -ww -o args= -p $PPID" -- hunter2"#)
            XCTAssertTrue(shown.contains("osascript " + options.joined(separator: " ")), shown)
            XCTAssertFalse(shown.contains("hunter2"), shown)
        }
        let answer = try await SafariBridge.osascript(["-"], input: #"return "a" & "ü""#)
        XCTAssertEqual(answer, "aü")
        let form = try await SafariBridge.osascript(["-s", "s", "-"], input: #"return {"x", 1}"#)
        XCTAssertEqual(form, #"{"x", 1}"#)
        do {
            _ = try await SafariBridge.osascript(["-"], input: "delay 5 -- hidden", timeout: 0.3)
            XCTFail("it has to end")
        } catch let error as SafariBrowserError {
            XCTAssertFalse((error.errorDescription ?? "").contains("hidden"), error.errorDescription ?? "")
        }
        // The same limit, set by whoever asked for the script.
        do {
            _ = try await SafariBridge.$scriptTimeLimit.withValue(0.3) { try await SafariBridge.osascript(["-"], input: "delay 5") }
            XCTFail("it has to end")
        } catch is SafariBrowserError {}
        // A program that ends without reading all of it (more than a pipe holds) does not end this one with a signal.
        let before = signal(SIGPIPE, SIG_DFL)
        defer { signal(SIGPIPE, before) }
        _ = try await SafariBridge.runProcessWithTimeout("/usr/bin/true", [], timeout: 30, input: Data(count: 200_000))
        try await Task.sleep(nanoseconds: 300_000_000)   // the writer is on a thread of its own
    }

    // MARK: The commands

    // spectra-scenario: script-library / Running a script / how a run ends
    func testTheExitCodeSaysWhetherAStepEndedTheRun() async throws {
        // `get source` gives an error here, and `get title` something else than its check wants.
        for (step, code, results) in [
            (#"{"cmd": "get url"}"#, 0, 2), (#"{"cmd": "get source", "onError": "continue"}"#, 0, 2), (#"{"cmd": "get source"}"#, 1, 1),
            (#"{"cmd": "get title", "onError": "continue", "before": {"js": "1", "equals": "2"}}"#, 1, 1),
        ] {
            try write("run", #"[\#(step), {"cmd": "get url"}]"#, to: project)
            let machine = Machine()
            machine.fails = { $0.prefix(2) == ["get", "source"] }
            machine.answer = { _ in "1" }
            let end = try await machine.end("run", in: library())
            XCTAssertEqual(end.code, Int32(code), step)
            XCTAssertEqual(end.printed.count, 1, "the results are printed however the run ends")
            let printed = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(end.printed[0].utf8)) as? [Any])
            XCTAssertEqual(printed.count, results, step)
        }
        // An error of the last step with `continue` did not end the run.
        let steps = try ScriptInterpreter.parseScript(source: #"[{"cmd": "get url", "onError": "continue"}]"#, maxSteps: 5)
        XCTAssertFalse(ScriptCommand.Run.stopped(steps, [.error(step: 0, code: "timeout", message: "")]))
    }

    func testTheCommandLine() throws {
        let run = try XCTUnwrap(try SafariBrowser.parseAsRoot(["script", "run", "form", "--arg", "id=1", "--arg", "note=x y", "--arg-env", "pw=P", "--url", "z"]) as? ScriptCommand.Run)
        XCTAssertEqual(run.arg, ["id=1", "note=x y"])
        XCTAssertEqual(run.argEnv, ["pw=P"])
        XCTAssertEqual(run.target.url, "z")
        for flag in ["--mark-tab", "--mark-tab-persist"] { XCTAssertThrowsError(try SafariBrowser.parseAsRoot(["script", "run", "form", flag]), flag) }
        let save = try XCTUnwrap(try SafariBrowser.parseAsRoot(["script", "save", "form", "--script", "a.json", "--to", "global"]) as? ScriptCommand.Save)
        XCTAssertEqual(save.to, .personal)
        XCTAssertThrowsError(try SafariBrowser.parseAsRoot(["script", "save", "form", "--script", "a.json", "--to", "plugin"]))
    }
}
