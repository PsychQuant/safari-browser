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
        func dispatch(cmd: String, args: [String], sharedTargetArgs: [String]) async throws -> String {
            calls.append((cmd, args, sharedTargetArgs))
            return answers.isEmpty ? "ok" : answers.removeFirst()
        }
    }

    // MARK: Where scripts are

    // spectra-scenario: script-library / where a script comes from / where a name is looked for
    func testANameIsLookedForInTheProjectAndThenInThePersonalFolder() throws {
        try write("both", "[]", to: project)
        try write("both", "[ ]", to: personal)
        try write("mine", "[]", to: personal)
        let both = try library().find("both")
        XCTAssertEqual(both.location, .project)
        XCTAssertEqual(both.url.resolvingSymlinksInPath().path, project.appendingPathComponent("both.json").resolvingSymlinksInPath().path)
        XCTAssertEqual(both.alsoAt, [.personal])
        XCTAssertEqual(try library().find("mine").location, .personal)
        // Outside of a repository there is no project.
        XCTAssertEqual(try library(in: "home").find("both").location, .personal)
        // A folder that was named is the only one.
        let named = library(directory: project.path)
        XCTAssertEqual(try named.find("both").location, .directory)
        XCTAssertThrowsError(try named.find("mine")) { XCTAssertTrue("\($0)".contains("mine"), "\($0)") }
        XCTAssertThrowsError(try library().find("neither"))
        for name in ["../both", "a/b", "", ".hidden", "-x", "a b"] { XCTAssertThrowsError(try library().find(name), name) }
    }

    // spectra-scenario: script-library / Saving a script / what is saved
    func testAScriptIsCheckedBeforeItIsSavedAndNothingIsReplacedUnasked() throws {
        let source = Data(Self.form.utf8), library = library()
        let saved = try library.save(source, as: "form", to: .project, force: false)
        XCTAssertEqual(try Data(contentsOf: saved), source)
        XCTAssertThrowsError(try library.save(Data("[]".utf8), as: "form", to: .project, force: false)) {
            XCTAssertTrue("\($0)".contains("--force"), "\($0)")
        }
        XCTAssertEqual(try Data(contentsOf: saved), source)
        XCTAssertThrowsError(try library.save(Data("{}".utf8), as: "form", to: .project, force: true), "it is no script")
        XCTAssertEqual(try Data(contentsOf: saved), source)
        _ = try library.save(Data("[]".utf8), as: "form", to: .project, force: true)
        XCTAssertEqual(try Data(contentsOf: saved), Data("[]".utf8))
        _ = try library.save(source, as: "form", to: .personal, force: false)
        XCTAssertEqual(try library.find("form").alsoAt, [.personal])
        XCTAssertThrowsError(try self.library(in: "home").save(source, as: "form", to: .project, force: false), "no project here")
    }

    // spectra-scenario: script-library / Listing scripts / a script of each place
    func testTheListNamesThePlaceTheDescriptionAndTheParameters() throws {
        try write("form", Self.form, to: project)
        try write("plain", #"[{"cmd": "get url"}]"#, to: personal)
        try write("broken", "{", to: personal)
        try Data().write(to: personal.appendingPathComponent("notes.txt"))
        let list = library().list()
        XCTAssertEqual(list.map(\.name), ["form", "broken", "plain"])
        XCTAssertEqual(list.map(\.location), [.project, .personal, .personal])
        XCTAssertEqual(list[0].script?.description, "Changes the date of a form")
        XCTAssertEqual(list[0].line, "form\tproject\tChanges the date of a form\tid, [note]")
        XCTAssertNotNil(list[1].problem)
        XCTAssertEqual(list[2].line, "plain\tglobal\t\t")
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(ScriptLibrary.json(list).utf8)) as? [[String: Any]])
        XCTAssertEqual((json[0]["params"] as? [[String: Any]])?.compactMap { $0["name"] as? String }, ["id", "note"])
        XCTAssertEqual((json[0]["params"] as? [[String: Any]])?.compactMap { $0["required"] as? Bool }, [true, false])
    }

    // MARK: Parameters

    // spectra-scenario: script-library / Parameters / what stops a run before the page is touched
    func testAMissingOrWrongParameterStopsTheRunBeforeItsFirstStep() throws {
        let script = try NamedScript(Data(Self.form.utf8))
        let given: ([String], [String], [String: String]) throws -> [String: String] = {
            try script.values(arguments: $0, fromEnvironment: $1, environment: $2).values
        }
        XCTAssertEqual(try given(["id=123456"], [], [:]), ["id": "123456", "note": ""])
        XCTAssertEqual(try given(["id=123456", "note=a=b"], [], [:]), ["id": "123456", "note": "a=b"])
        XCTAssertEqual(try given([], ["id=FORM"], ["FORM": "654321"]), ["id": "654321", "note": ""])
        for (arguments, environment, word) in [
            ([], [], "id"), (["id="], [], "id"), (["id=12345"], [], "[0-9]{6}"), (["id=1234567"], [], "[0-9]{6}"), (["id=123456\n"], [], "[0-9]{6}"),
            (["id=123456", "other=1"], [], "other"), (["id=123456", "id=123457"], [], "id"), (["id"], [], "id"), ([], ["id=UNSET"], "UNSET"),
            (["id=123456"], ["id=FORM"], "id"),
        ] as [([String], [String], String)] {
            XCTAssertThrowsError(try given(arguments, environment, ["FORM": "123456"]), "\(arguments)") {
                XCTAssertTrue("\(($0 as? LocalizedError)?.errorDescription ?? "\($0)")".contains(word), "\($0)")
            }
        }
    }

    // spectra-scenario: script-library / Parameters / a script that is refused
    func testAScriptWhoseParametersCannotWorkIsRefused() throws {
        for (text, word) in [
            (#"{"steps": [], "stepz": 1}"#, "stepz"), (#"{"description": "x"}"#, "steps"), (#"{"params": {"1a": {}}, "steps": []}"#, "1a"),
            (#"{"params": {"a": {"pattern": "("}}, "steps": []}"#, "pattern"), (#"{"params": {"a": {"patern": "x"}}, "steps": []}"#, "patern"),
            (#"{"params": {"a": {}}, "steps": [{"cmd": "js", "args": ["${raw:a}"]}]}"#, "raw"),
            (#"{"params": {"a": {}}, "steps": [{"cmd": "get url", "var": "a"}]}"#, "a"),
            (#"{"params": {"a": {}}, "steps": [{"cmd": "js", "args": ["$b"]}]}"#, "b"),
            (#"{"params": {"a": {"required": "no"}}, "steps": []}"#, "required"),
        ] {
            XCTAssertThrowsError(try NamedScript(Data(text.utf8)), text) {
                XCTAssertTrue("\(($0 as? LocalizedError)?.errorDescription ?? "\($0)")".contains(word), "\(text): \($0)")
            }
        }
        // A name that an earlier step captures is known, and so is a price.
        XCTAssertNoThrow(try NamedScript(Data(#"{"steps": [{"cmd": "get url", "var": "b"}, {"cmd": "js", "args": ["$b + '$5'"]}]}"#.utf8)))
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

    private func run(_ step: String, answers: [String]) async throws -> (results: [StepResult], calls: [String]) {
        let steps = Steps()
        steps.answers = answers
        let script = try NamedScript(Data(#"{"params": {"n": {"required": false}}, "steps": [\#(step), {"cmd": "get url"}]}"#.utf8))
        let results = try await ScriptInterpreter(dispatcher: steps, values: ["n": "7"]).runSteps(script.steps, target: TargetOptions.parse(["--url", "x"]))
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
        // The check looks at the page that the step is about.
        let own = try await run(##"{"cmd": "click", "args": ["#save", "--url", "y"], "before": {"js": "1", "equals": "1"}}"##, answers: ["1"])
        XCTAssertEqual(Array(own.calls.prefix(2)), ["js 1 --url y", "click #save --url y --url x"])
    }

    // spectra-scenario: script-exec / unknown key is rejected / a check with a key that it does not have
    func testACheckThatCannotWorkIsRefusedAndAScriptWithOneRunsStepByStep() throws {
        for (check, word) in [(#""before": {"js": "1"}"#, "equals"), (#""before": {"js": "1", "equals": "1", "within": 5}"#, "within"),
                              (#""after": {"js": "1", "equals": "1", "within": -1}"#, "within"), (#""after": {"js": "1", "equals": 1}"#, "equals"),
                              (#""after": "x""#, "after"), (#""after": {"js": "1", "equals": "1", "x": 1}"#, "x")] {
            XCTAssertThrowsError(try ScriptInterpreter.parseScript(source: #"[{"cmd": "get url", \#(check)}]"#, maxSteps: 5), check) {
                XCTAssertTrue(($0 as? ScriptParseError)?.message.contains(word) == true, "\($0)")
            }
        }
        let source = #"[{"cmd": "get url", "after": {"js": "1", "equals": "1"}}]"#
        XCTAssertEqual(ExecCommand.route(source: source, maxSteps: 5, pacingEnabled: false, daemonOptedIn: true), .subprocess)
        let step = try ScriptInterpreter.parseScript(source: source, maxSteps: 5)[0]
        XCTAssertEqual((step.toDictionary()["after"] as? [String: Any])?["equals"] as? String, "1", "no reader may miss it")
    }

    // MARK: Secrets

    // spectra-scenario: script-library / Secrets / where the value goes
    func testASecretIsInNoArgumentOfAProcessAndInNoOutput() async throws {
        let secret = #"p"a/ss$w"#, page = Scripts()
        let script = try NamedScript(Data(##"{"params": {"pw": {"secret": true}, "user": {}}, "steps": [{"cmd": "fill", "args": ["#u", "$user"]}, {"cmd": "fill", "args": ["#p", "$pw"]}, {"cmd": "js", "args": ["$pw"]}, {"cmd": "get url"}]}"##.utf8))
        XCTAssertThrowsError(try script.values(arguments: ["pw=x", "user=me"], fromEnvironment: [], environment: [:])) {
            XCTAssertTrue("\($0)".contains("--arg-env"), "\($0)")
        }
        let values = try script.values(arguments: ["user=me"], fromEnvironment: ["pw=PASSWORD"], environment: ["PASSWORD": secret])
        XCTAssertEqual(values.secrets, [secret])
        let others = Steps()
        others.answers = ["", "https://x.example/?p=" + secret]
        let dispatcher = SecretStepDispatcher(secrets: ScriptSecrets(values.secrets), others: others) { script, _ in page.answer(script) }
        let results = try await ScriptInterpreter(dispatcher: dispatcher, values: values.values).runSteps(script.steps, target: TargetOptions.parse(["--window-id", "5"]))
        XCTAssertEqual(others.calls.map(\.cmd), ["fill", "get url"], "only the steps without the secret get a process of their own")
        XCTAssertFalse(page.scripts.isEmpty)
        let printed = StepResult.encodeArray(ScriptSecrets(values.secrets).redacted(results))
        XCTAssertFalse(printed.contains("ss$w"), printed)
        XCTAssertTrue(printed.contains("x.example\\/?p=(secret)"), printed)
        let written = Scripts()
        _ = try await CommandDispatch.runSubprocess(executable: "/bin/sh", arguments: ["-c", "echo 'title p\"a/ss$w here' >&2"],
                                                    stderrWriter: ScriptSecrets(values.secrets).writer { _ = written.answer($0) })
        XCTAssertEqual(written.scripts, ["title (secret) here\n"])
        // A step that has to have a process of its own cannot take one, and the script says so before anything runs.
        XCTAssertThrowsError(try NamedScript(Data(#"{"params": {"pw": {"secret": true}}, "steps": [{"cmd": "wait", "args": ["--js", "$pw"]}]}"#.utf8))) {
            XCTAssertTrue("\($0)".contains("wait"), "\($0)")
        }
        do {
            _ = try await dispatcher.dispatch(cmd: "wait", args: ["--js", "'" + secret + "'"], sharedTargetArgs: [])
            XCTFail("a secret went to a process of its own")
        } catch let error as ScriptDispatchError { XCTAssertFalse(error.message.contains("ss$w"), error.message) }
    }

    private final class Scripts: @unchecked Sendable {
        private(set) var scripts: [String] = []
        func answer(_ script: String) -> String { scripts.append(script); return "" }
    }

    // spectra-scenario: script-library / Secrets / the command line of osascript
    func testAScriptWithASecretReachesOsascriptOnItsStandardInput() async throws {
        let answer = try await SafariBridge.runOnStandardInput(#"return "a" & "ü""#, sourceForm: false)
        XCTAssertEqual(answer, "aü")
        let form = try await SafariBridge.runOnStandardInput(#"return {"x", 1}"#, sourceForm: true)
        XCTAssertEqual(form, #"{"x", 1}"#)
        do {
            _ = try await SafariBridge.runOnStandardInput("delay 5 -- hidden", sourceForm: false, timeout: 0.3)
            XCTFail("it has to end")
        } catch let error as SafariBrowserError {
            XCTAssertFalse((error.errorDescription ?? "").contains("hidden"), error.errorDescription ?? "")
        }
    }

    // MARK: The commands

    // spectra-scenario: script-library / Running a script / how a run ends
    func testARunThatStoppedEndsWithAnError() throws {
        let steps = try ScriptInterpreter.parseScript(source: #"[{"cmd": "get url", "onError": "continue"}, {"cmd": "get url"}]"#, maxSteps: 5)
        let ok = StepResult.ok(step: 1, value: "", varName: nil), error: (Int, String) -> StepResult = { .error(step: $0, code: $1, message: "") }
        XCTAssertFalse(ScriptCommand.Run.stopped(steps, [error(0, "timeout"), ok]))
        XCTAssertTrue(ScriptCommand.Run.stopped(steps, [error(0, "checkFailed")]))
        XCTAssertTrue(ScriptCommand.Run.stopped(steps, [ok, error(1, "timeout")]))
        XCTAssertFalse(ScriptCommand.Run.stopped(steps, [ok, ok]))
        XCTAssertFalse(ScriptCommand.Run.stopped([steps[0]], [error(0, "timeout")]))
    }

    func testTheCommandLine() throws {
        let run = try XCTUnwrap(try SafariBrowser.parseAsRoot(["script", "run", "form", "--arg", "id=1", "--arg", "note=x y", "--arg-env", "pw=P", "--url", "z"]) as? ScriptCommand.Run)
        XCTAssertEqual(run.arg, ["id=1", "note=x y"])
        XCTAssertEqual(run.argEnv, ["pw=P"])
        XCTAssertEqual(run.target.url, "z")
        XCTAssertThrowsError(try SafariBrowser.parseAsRoot(["script", "run", "form", "--mark-tab"]))
        let save = try XCTUnwrap(try SafariBrowser.parseAsRoot(["script", "save", "form", "--script", "a.json", "--to", "global"]) as? ScriptCommand.Save)
        XCTAssertEqual(save.to, .personal)
        XCTAssertThrowsError(try SafariBrowser.parseAsRoot(["script", "save", "form", "--script", "a.json", "--to", "plugin"]))
    }
}
