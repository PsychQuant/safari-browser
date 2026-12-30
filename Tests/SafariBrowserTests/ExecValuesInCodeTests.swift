import JavaScriptCore
import XCTest
@testable import SafariBrowser

/// #286: what a page says about itself (its title, its address) is a value in the code of a `js` step, never code.
final class ExecValuesInCodeTests: XCTestCase {
    /// Texts that end a string, a template, a comment or an expression and go on as code.
    private static let hostile = [
        "Dashboard", "", "-1", "x' + (ran = 1) + '", "x\" + (ran = 1) + \"", "`${ran = 1}`", "*/ ran = 1 /*", "\nran = 1\n//",
        "\\", "\\\" + (ran = 1) + \"", "\u{2028}ran = 1", "</script>", "$other ${raw:other}", "😀\u{0}7", "); ran = 1; (",
    ]

    private func store(_ values: [String: String]) async -> VariableStore {
        let store = VariableStore()
        for (name, value) in values { await store.bind(name: name, value: value) }
        return store
    }

    /// Runs code as `do JavaScript` does, as the body of a function, and says whether a value ran as code.
    private func run(_ code: String) throws -> (value: String?, ran: Bool) {
        let context = try XCTUnwrap(JSContext())
        context.exceptionHandler = { _, _ in }
        context.evaluateScript("var ran = 0;")
        let value = context.evaluateScript("(function(){\n\(code)\n})()")
        return (value?.isString == true ? value?.toString() : nil, context.evaluateScript("ran")?.toInt32() != 0)
    }

    // spectra-scenario: script-exec / a value in the code of a js step / a title that ends the string
    // spectra-scenario: script-exec / capture and reuse / a title with a quote
    func testAValueIsAStringWhateverItSays() async throws {
        for text in Self.hostile {
            let store = await store(["title": text])
            for (code, expected) in [("return $title", text), ("return 'Title: ' + $title", "Title: " + text),
                                     ("return `Title: ${$title}`", "Title: " + text), ("var o = {$title: 1}; return Object.keys(o)[0]", text)] {
                let sent = try await store.substitute(inCode: code)
                let outcome = try run(sent)
                XCTAssertEqual(outcome.value, expected, sent.debugDescription)
                XCTAssertFalse(outcome.ran, sent.debugDescription)
            }
        }
    }

    // spectra-scenario: script-exec / a reference where no value can stand / a reference inside a string
    func testAReferenceInAStringATemplateARegularExpressionOrACommentIsRefused() async throws {
        for code in ["return 'Page $title'", "return \"Page $title\"", "return `Page $title`", "return /$title/.test('x')", "return 1 // $title",
                     "/* $title */ return 1", "return \"Page $title", "return document.$title", "return /\"/.test(\"$title\")", "return $title + '$title'",
                     "'$title :: ' + $title", "return /[ -$title]/.source", "return /[$title-z]/.source",
                     // The value of one reference could close the class for the other.
                     "return /[$title/ + $title + /]/.source",
                     // An array after a value is an index, a string there is an error: a `+` is missing.
                     "return 'a' $title", "return $title $title", "return a $title", "return a?.$title", "return /a/$title"] {
            for text in Self.hostile {
                do {
                    let sent = try await store(["title": text]).substitute(inCode: code)
                    XCTFail("\(code.debugDescription) was sent as \(sent.debugDescription)")
                } catch let error as ScriptDispatchError {
                    XCTAssertEqual(error, .referenceIsNotAValue("title"))
                    XCTAssertTrue(error.message.contains("'Title: ' + $title"), error.message)
                    XCTAssertTrue(text.isEmpty || text.count < 5 || !error.message.contains(text), "the text of the page is not in the message")
                }
            }
        }
    }

    func testTheMessageNamesTheReferenceAtFault() async throws {
        for code in ["return $a + 'x' $c", "return 'x' $c + $a"] {
            do {
                _ = try await store(["a": "1", "c": "2"]).substitute(inCode: code)
                XCTFail(code)
            } catch let error as ScriptDispatchError { XCTAssertEqual(error, .referenceIsNotAValue("c"), code) }
        }
    }

    // spectra-scenario: script-exec / text inserted into the code as it is / a script that builds an expression
    func testTheRawFormInsertsTheTextAsItIs() async throws {
        let store = await store(["op": "+", "n": "2", "名字": "3"])
        let code = [("return 1 ${raw:op} ${raw:n}", "return 1 + 2"), ("return '${raw:n}' + $n", "return '2' + \"2\""), ("return ${raw:名字}", "return 3"),
                    ("return `${raw} ${n} ${raw:}`", "return `${raw} ${n} ${raw:}`"), ("return '\\${raw:n} \\$n'", "return '${raw:n} $n'"),
                    ("return 1", "return 1")]
        for (written, sent) in code {
            let actual = try await store.substitute(inCode: written)
            XCTAssertEqual(actual, sent)
        }
        do {
            _ = try await store.substitute(inCode: "return ${raw:unset}")
            XCTFail("the name is not bound")
        } catch let error as ScriptDispatchError { XCTAssertEqual(error, .undefinedVariable("unset")) }
    }

    /// An expression that is no function body (`{a: 1}.b`) and a body that is no expression are both code of a step.
    func testCodeIsReadAsAnExpressionAndAsABody() async throws {
        let store = await store(["a": "x"])
        for (code, sent) in [("{k: $a}.k", "{k: \"x\"}.k"), ("var b = $a; return b", "var b = \"x\"; return b"), ("$a.length", "\"x\".length"), ("f($a)\n", "f(\"x\")\n"),
                             ("return $a // a note", "return \"x\" // a note"), ("$a + 1 // a note", "\"x\" + 1 // a note")] {
            let actual = try await store.substitute(inCode: code)
            XCTAssertEqual(actual, sent)
        }
    }

    // spectra-scenario: script-exec / a value in the code of a js step / js written with an option, and wait
    func testWhichArgumentsAreCode() async throws {
        for (command, arguments, code) in [("js --large", ["$c"], [0: 0]), ("js ", ["$c"], [0: 0]), (" js", ["--url", "$u", "$c"], [2: 0]), ("js --url", ["$u", "$c"], [1: 0]),
                                           ("wait", ["--js", "$c"], [1: 0]), ("wait", ["--js=$c", "--url", "$u"], [0: 5]), ("wait --js", ["$c"], [0: 0]),
                                           ("wait", ["--for-url", "$u"], [:]), ("wait", ["--js"], [:]), ("upload", ["--js", "$path"], [:]), ("jsx", ["$c"], [:]), ("", ["$c"], [:])]
            as [(String, [String], [Int: Int])] {
            XCTAssertEqual(ScriptCode.positions(cmd: command, args: arguments), code, "\(command) \(arguments)")
        }
        let title = "x' + (ran = 1) + '", literal = #""x' + (ran = 1) + '""#, recorder = Recorder(title: title)
        let source = #"[{"cmd":"get title","var":"t"},{"cmd":"js --large","args":["return $t"]},{"cmd":"js ","args":["return $t"]},{"cmd":"wait","args":["--js=document.title !== $t","--url","$t"]},{"cmd":"wait","args":["--js","document.title !== '$t'"]}]"#
        let results = try await ScriptInterpreter(dispatcher: recorder).run(source: source, target: try TargetOptions.parse([]))
        XCTAssertEqual(recorder.sent, [[], ["return " + literal], ["return " + literal], ["--js=document.title !== " + literal, "--url", title]])
        XCTAssertTrue(StepResult.encodeArray(results).contains("referenceIsNotAValue"))
    }

    func testOnlyTheCodeOfAJSStepIsCode() {
        for (arguments, code) in [(["1"], [0]), (["--url", "$u", "$c"], [2]), (["$c", "--window", "$w"], [0]), (["--file", "$path"], []),
                                  (["--output", "$path", "--large", "$c"], [3]), (["--url=$u", "$c", "--first-match"], [1]), (["--", "-$n"], [1]), ([], [])] as [([String], [Int])] {
            XCTAssertEqual(ScriptCode.positions(cmd: "js", args: arguments).keys.sorted(), code, "\(arguments)")
        }
    }

    /// Records what each step is given.
    private final class Recorder: StepDispatcher, @unchecked Sendable {
        private let lock = NSLock(); private var _sent: [[String]] = []
        let title: String
        init(title: String) { self.title = title }
        var sent: [[String]] { lock.withLock { _sent } }
        func dispatch(cmd: String, args: [String], sharedTargetArgs: [String]) async throws -> String {
            lock.withLock { _sent.append(args) }
            return cmd == "get title" ? title : ""
        }
    }

    // spectra-scenario: script-exec / a value in the code of a js step / the other arguments get the text
    func testAScriptGivesTheCodeAStringAndEveryOtherArgumentTheText() async throws {
        let title = "x' + (ran = 1) + '", recorder = Recorder(title: title)
        let source = #"[{"cmd":"get title","var":"t"},{"cmd":"js","args":["--url","$t","return $t"]},{"cmd":"fill","args":["input","$t"]},{"cmd":"js","args":["'$t'"]},{"cmd":"js","args":["1"]}]"#
        let results = try await ScriptInterpreter(dispatcher: recorder).run(source: source, target: try TargetOptions.parse([]))
        XCTAssertEqual(recorder.sent, [[], ["--url", title, #"return "x' + (ran = 1) + '""#], ["input", title]])
        XCTAssertEqual(results.count, 4, "the step with the reference in a string ends the run")
        XCTAssertTrue(StepResult.encodeArray(results).contains("referenceIsNotAValue"))
    }

    func testTheRequestSaysWhetherItPutsAValueIntoCode() throws {
        func steps(_ json: String) throws -> [ScriptStep] { try ScriptInterpreter.parseScript(source: json, maxSteps: 10) }
        for (json, needs) in [(#"[{"cmd":"js","args":["return 'a' + $t"]}]"#, true), (#"[{"cmd":"js","args":["1 ${raw:t}"]}]"#, true), (#"[{"cmd":"js","args":["1"]}]"#, false),
                              (#"[{"cmd":"js","args":["1","--url","a$t"]}]"#, false), (#"[{"cmd":"fill","args":["a","b$t"]}]"#, false), (#"[{"cmd":"js","args":["'\\$t'"]}]"#, false)] {
            XCTAssertEqual(ExecCommand.hasReferenceInCode(try steps(json)), needs, json)
        }
        XCTAssertFalse(ExecCommand.allStepsRunInProcess(try steps(#"[{"cmd":"js","args":["${raw:t}"]}]"#)), "the text can begin with `-`")
        XCTAssertTrue(ExecCommand.allStepsRunInProcess(try steps(#"[{"cmd":"js","args":["1 ${raw:t}"]}]"#)))
        XCTAssertTrue(DaemonProtocol.serverCapabilities.contains(DaemonProtocol.Capability.valuesInCode.rawValue))
    }

    /// `wait --js` puts its condition into parentheses, so a statement there never becomes true.
    // spectra-scenario: script-exec / a reference where no value can stand / a condition that is not an expression
    func testAConditionOfWaitThatIsNoExpressionIsRefused() async throws {
        for condition in ["document.title\\n$t", "return document.title !== $t", "document.title === $t;", "var a = $t", "$t); (1", "$t) || (1", "$t]; [1"] {
            let recorder = Recorder(title: "x")
            let source = #"[{"cmd":"get title","var":"t"},{"cmd":"wait","args":["--js","\#(condition)"],"onError":"continue"},{"cmd":"wait","args":["--js=\#(condition)"]}]"#
            let results = StepResult.encodeArray(try await ScriptInterpreter(dispatcher: recorder).run(source: source, target: try TargetOptions.parse([])))
            XCTAssertEqual(recorder.sent, [[]], condition)
            XCTAssertEqual(results.components(separatedBy: "referenceIsNotAValue").count, 3, results)
            // The option in `cmd` is the same option.
            let inCommand = Recorder(title: "x")
            let stopped = try await ScriptInterpreter(dispatcher: inCommand).run(
                source: #"[{"cmd":"get title","var":"t"},{"cmd":"wait --js","args":["\#(condition)"]}]"#, target: try TargetOptions.parse([]))
            XCTAssertEqual(inCommand.sent, [[]], condition)
            XCTAssertEqual(stopped.last?.errorCode, "referenceIsNotAValue", condition)
            XCTAssertTrue(results.contains("a parenthesis that has no other half"), results)
        }
        // What is no statement of its own and what has no value in it goes on as it is written.
        for condition in ["[$t, 1].length", "({a: $t}).a", "f(...[$t])", "return true", "1); (1", "return ${raw:t}"] {
            let recorder = Recorder(title: "x")
            _ = try await ScriptInterpreter(dispatcher: recorder).run(
                source: #"[{"cmd":"get title","var":"t"},{"cmd":"wait","args":["--js","\#(condition)"]}]"#, target: try TargetOptions.parse([]))
            XCTAssertEqual(recorder.sent.last?.last, condition.replacingOccurrences(of: "${raw:t}", with: "x").replacingOccurrences(of: "$t", with: "\"x\""))
        }
        let recorder = Recorder(title: "x")
        let source = #"[{"cmd":"get title","var":"t"},{"cmd":"wait","args":["--js","document.title !== $t // changed"]},{"cmd":"js","args":["return $t;"]}]"#
        _ = try await ScriptInterpreter(dispatcher: recorder).run(source: source, target: try TargetOptions.parse([]))
        XCTAssertEqual(recorder.sent, [[], ["--js", "document.title !== \"x\" // changed"], ["return \"x\";"]])
    }

    /// #492: a step runs as a command, which reads an argument that begins with `-` as an option.
    // spectra-scenario: script-exec / a captured value that begins with a minus sign / a page that names an option
    func testACapturedValueIsNeverAnOption() async throws {
        for value in ["--js=ran = 1", "--url=https://other.example/", "-7531", "--", "-\u{301}x"] {
            for (cmd, args, written) in [("wait", #""$v""#, "$v"), ("fill", ##""#field","$v""##, "$v"), ("get text", #""--url","$v""#, "$v"), ("wait", #""$v","--""#, "$v"),
                                         ("js", #""${raw:v}""#, "${raw:v}"), ("wait", #""--js","${raw:v}""#, "${raw:v}"), ("click", #""$none$v""#, "$none$v")] {
                let recorder = Recorder(title: value)
                let source = #"[{"cmd":"get title","var":"v"},{"cmd":"get source","var":"none"},{"cmd":"\#(cmd)","args":[\#(args)]}]"#
                let results = try await ScriptInterpreter(dispatcher: recorder).run(source: source, target: try TargetOptions.parse([]))
                XCTAssertEqual(recorder.sent.count, 2, "\(cmd) \(value): \(recorder.sent)")
                XCTAssertEqual(results.last?.errorCode, "valueReadAsOption", "\(cmd) \(value)")
                // The whole message: it names the argument as it was written, and nothing of what was captured.
                XCTAssertEqual(results.last?.errorMessage, ScriptDispatchError.valueReadAsOption(written).message)
                XCTAssertTrue(results.last?.errorMessage?.hasPrefix("the argument \(written) begins with `-`") == true, "\(results)")
                let message = ScriptDispatchError.valueReadAsOption(written).message
                XCTAssertTrue(message.contains("\"--\" in front") && message.contains("--url=$v"), "how to write a value, and that of an option: \(message)")
            }
        }
    }

    // spectra-scenario: script-exec / a captured value that begins with a minus sign / after two dashes, and where it is no option
    func testAValueThatCannotBeAnOptionGoesOn() async throws {
        for (cmd, args, sent) in [("fill", ##""--","#field","$v""##, ["--", "#field", "-5"]), ("fill", ##""#field"," $v""##, ["#field", " -5"]), ("js", #""$v * 2""#, [#""-5" * 2"#]),
                                  ("fill --", ##""#field","$v""##, ["#field", "-5"]),
                                  ("js", #""--","${raw:v} * 2""#, ["--", "-5 * 2"]), ("get text", #""--url=$v""#, ["--url=-5"]), ("fill", ##""#field","-$v""##, ["#field", "--5"])] {
            let recorder = Recorder(title: "-5")
            let source = #"[{"cmd":"get title","var":"v"},{"cmd":"\#(cmd)","args":[\#(args)]}]"#
            _ = try await ScriptInterpreter(dispatcher: recorder).run(source: source, target: try TargetOptions.parse([]))
            XCTAssertEqual(recorder.sent.last, sent)
        }
        let dash = Recorder(title: "-")
        _ = try await ScriptInterpreter(dispatcher: dash).run(source: ##"[{"cmd":"get title","var":"v"},{"cmd":"fill","args":["#field","$v"]}]"##, target: try TargetOptions.parse([]))
        XCTAssertEqual(dash.sent.last, ["#field", "-"], "one dash alone is a value")
    }

    /// The target of the script goes in front of the two dashes: after them it would be text.
    // spectra-scenario: script-exec / a captured value that begins with a minus sign / two dashes with a target of the script
    func testTheTargetOfTheScriptStaysInFrontOfTheTwoDashes() throws {
        XCTAssertEqual(CommandDispatch.invocation(cmd: "fill", args: ["--", "#field", "-5"], sharedTargetArgs: ["--window-id", "7"]),
                       ["fill", "--window-id", "7", "--", "#field", "-5"])
        XCTAssertEqual(CommandDispatch.invocation(cmd: "fill", args: ["#field", "5"], sharedTargetArgs: ["--window-id", "7"]), ["fill", "#field", "5", "--window-id", "7"])
        let command = try XCTUnwrap(try SafariBrowser.parseAsRoot(["fill", "--window-id", "7", "--", "#field", "-5"]) as? FillCommand)
        XCTAssertEqual([command.selector, command.text, String(command.target.windowID ?? 0)], ["#field", "-5", "7"])
    }

    /// After the two dashes nothing is a flag, a text that is spelled like one included: the step keeps the script's target.
    // spectra-scenario: script-exec / a captured value that begins with a minus sign / a text that is spelled like a target flag
    func testATextThatIsSpelledLikeATargetFlagDoesNotReplaceTheTarget() throws {
        for flag in TargetOptions.targetFlagNames.sorted() {
            for (cmd, front) in [("fill", ["--"]), ("fill --", [])] as [(String, [String])] {
                let step = CommandDispatch.invocation(cmd: cmd, args: front + ["#field", flag], sharedTargetArgs: ["--url", "plaud"])
                XCTAssertEqual(step, ["fill", "--url", "plaud", "--", "#field", flag], cmd)
                let command = try XCTUnwrap(try SafariBrowser.parseAsRoot(step) as? FillCommand)
                XCTAssertEqual([command.target.url, command.text], ["plaud", flag])
                let steps = try ScriptInterpreter.parseScript(source: String(decoding: try JSONSerialization.data(withJSONObject: [["cmd": cmd, "args": front + ["#field", flag]]]), as: UTF8.self), maxSteps: 9)
                XCTAssertTrue(ExecCommand.usesExecLevelTarget(steps, marked: false), "\(cmd) \(flag)")
            }
        }
        // In front of them a flag is one, in each way to write it.
        for (cmd, args) in [("fill", ["--url", "a", "--", "#field", "x"]), ("fill", ["--url=a", "#field", "x"]), ("fill --url a", ["#field", "x"])] {
            let step = CommandDispatch.invocation(cmd: cmd, args: args, sharedTargetArgs: ["--url", "plaud"])
            XCTAssertFalse(step.contains("plaud"), "\(step)")
        }
    }
}
