import Foundation

/// A script of the library (#493): the steps of `exec`, with a description and parameters in front of them. A plain array
/// of steps, the format of `exec --script`, is a script without either.
struct NamedScript {
    struct Parameter: Equatable {
        let name: String, description: String?
        let required: Bool, secret: Bool
        /// The whole value has to match it.
        let pattern: String?
    }

    struct Problem: LocalizedError, Equatable {
        let errorDescription: String?
        init(_ text: String) { errorDescription = text }
    }

    /// What a run starts with. `secrets` are the values that came from the environment, and `secretNames` their parameters.
    struct Values: Equatable { var values: [String: String] = [:], secrets: [String] = [], secretNames: Set<String> = [] }

    let description: String?
    let parameters: [Parameter]
    let steps: [ScriptStep]
    private(set) var conditions: [Int: ExpressionEvaluator.Condition] = [:]

    init(_ data: Data, maxSteps: Int = ScriptInterpreter.defaultMaxSteps) throws {
        guard let root = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) else { throw Problem("the script is not valid JSON") }
        let object = root as? [String: Any] ?? ["steps": root]
        if let unknown = object.keys.filter({ !["description", "params", "steps"].contains($0) }).min() {
            throw Problem("the script has a key it cannot have: '\(unknown)' (it has 'description', 'params' and 'steps')")
        }
        guard let list = object["steps"] else { throw Problem("the script has no 'steps'") }
        do {
            steps = try ScriptInterpreter.parseSteps(list, maxSteps: maxSteps)
        } catch let error as ScriptParseError { throw Problem(error.message) }
        if let text = object["description"], !(text is String) { throw Problem("'description' has to be text") }
        description = object["description"] as? String
        let declared = object["params"] ?? [String: Any]()
        guard let entries = declared as? [String: Any] else { throw Problem("'params' has to be an object") }
        parameters = try entries.sorted { $0.key < $1.key }.map(Self.parameter)
        try checkReferences()
    }

    private static func parameter(_ name: String, _ raw: Any) throws -> Parameter {
        guard name.range(of: "^[A-Za-z_][A-Za-z0-9_]*$", options: .regularExpression) != nil else {
            throw Problem("'\(name)' is no name of a parameter: it is letters, digits and _, and does not begin with a digit")
        }
        guard let object = raw as? [String: Any] else { throw Problem("the parameter '\(name)' has to be an object") }
        if let unknown = object.keys.filter({ !["description", "required", "secret", "pattern"].contains($0) }).min() {
            throw Problem("the parameter '\(name)' has a key it cannot have: '\(unknown)'")
        }
        func value<T>(_ key: String, _ kind: String, _ type: T.Type) throws -> T? {
            guard let any = object[key] else { return nil }
            // A number passes for a Bool in Foundation, and the other way round.
            guard let value = any as? T, !(T.self == Bool.self && CFGetTypeID(any as CFTypeRef) != CFBooleanGetTypeID()) else {
                throw Problem("'\(key)' of the parameter '\(name)' has to be \(kind)")
            }
            return value
        }
        let pattern = try value("pattern", "text", String.self)
        if let pattern {
            guard (try? NSRegularExpression(pattern: pattern)) != nil else { throw Problem("the pattern of the parameter '\(name)' is no regular expression") }
            guard (try? NSRegularExpression(pattern: ofAWholeValue(pattern))) != nil else {
                throw Problem("the pattern of the parameter '\(name)' cannot be compared with a whole value: a comment at its end needs a line break behind it")
            }
        }
        return Parameter(name: name, description: try value("description", "text", String.self), required: try value("required", "true or false", Bool.self) ?? true,
                         secret: try value("secret", "true or false", Bool.self) ?? false, pattern: pattern)
    }

    /// A name that nothing gives a value to, code made of a parameter, and a secret in a step that needs a process of its
    /// own are mistakes of the script. They are found here, and not in the middle of a run.
    private mutating func checkReferences() throws {
        let secret = Set(parameters.filter(\.secret).map(\.name))
        func usesSecret(_ texts: [String]) -> Bool { !secret.isDisjoint(with: texts.flatMap(VariableStore.references)) }
        var known = Set(parameters.map(\.name))
        func refuseCode(of texts: [String], _ index: Int) throws {
            guard let name = texts.flatMap(VariableStore.rawReferences).first(where: { name in parameters.contains { $0.name == name } }) else { return }
            throw Problem("step \(index): ${raw:\(name)} would make code of a parameter; a parameter is a value, so write $\(name)")
        }
        for (index, step) in steps.enumerated() {
            guard VariableStore.references(in: step.cmd).isEmpty else {
                throw Problem("step \(index): no value is put into 'cmd', so what begins with $ there would stay as it is; write it into 'args'")
            }
            guard CommandDispatch.isCommand(cmd: step.cmd, args: step.args) else {
                throw Problem("step \(index): '\(TerminalText.escaped(step.cmd, limit: 80))' is no command that a script can use")
            }
            if let condition = step.ifExpression {
                try refuseCode(of: [condition], index)
                do {
                    let parsed = try ExpressionEvaluator.parse(condition)
                    conditions[index] = parsed
                    let name = parsed.name
                    guard known.contains(name) else { throw Problem("step \(index): $\(name) in 'if' is neither a parameter nor captured by an earlier step") }
                } catch let error as ScriptDispatchError { throw Problem("step \(index): 'if': \(error.message)") }
            }
            func texts(_ check: StepCheck?) -> [String] { check.map { [$0.js, $0.equals] } ?? [] }
            // `after` is asked when the step has captured its value.
            let own = known.union(step.varName.map { [$0] } ?? [])
            for (text, known) in (step.args + texts(step.before) + (step.dialog?.texts ?? [])).map({ ($0, known) }) + texts(step.after).map({ ($0, own) }) {
                try refuseCode(of: [text], index)
                let names = VariableStore.references(in: text)
                if let unknown = names.first(where: { !known.contains($0) }) {
                    throw Problem("step \(index): $\(unknown) is neither a parameter nor captured by an earlier step")
                }
            }
            try Self.checkCode(index, step)
            if usesSecret(step.args), let why = SecretStepDispatcher.obstacle(cmd: step.cmd, args: step.args) { throw Problem("step \(index): \(why)") }
            for check in [step.before, step.after].compactMap({ $0 }) where usesSecret([check.js]) { try Self.checkTakesSecret(index, step) }
            if let name = step.varName {
                guard !parameters.contains(where: { $0.name == name }) else { throw Problem("step \(index) captures into '\(name)', which is a parameter") }
                known.insert(name)
            }
        }
    }

    /// In code a name has to stand where a value can (script-exec, "Variable capture and substitution"). For that it does
    /// not matter which value it is, so it is known before the run. What `${raw:name}` puts into code is not: that is looked
    /// at when the step runs.
    private static func checkCode(_ index: Int, _ step: ScriptStep) throws {
        let isCondition = step.cmd.split(separator: " ").first == "wait"
        let code = ScriptCode.positions(cmd: step.cmd, args: step.args).sorted { $0.key < $1.key }.map { (String(step.args[$0.key].dropFirst($0.value)), isCondition) }
            + [step.before, step.after].compactMap { $0 }.map { ($0.js, false) }
        for (text, expressionOnly) in code where VariableStore.rawReferences(in: text).isEmpty {
            do { _ = try ScriptCode(text) { _ in "x" }.rendered(expressionOnly: expressionOnly) } catch ScriptDispatchError.referenceIsNotAValue(let name) {
                throw Problem("step \(index): $\(name) stands where no value can: inside a string, a template, a regular expression or a comment, or in code that does not parse with it. "
                    + "It is a string there, quotes included, so write 'Title: ' + $\(name) instead of 'Title: $\(name)'"
                    + (expressionOnly ? "; and the condition of `wait` has to be an expression, not a statement such as `return …` or `…;`" : ""))
            }
        }
    }

    /// A check is a `js` step with the target flags of its step.
    private static func checkTakesSecret(_ index: Int, _ step: ScriptStep) throws {
        guard SecretStepDispatcher.obstacle(cmd: "js", args: ["x"] + CommandDispatch.targetWords(cmd: step.cmd, args: step.args)) == nil else {
            throw Problem("step \(index): with the target of this step, a check cannot take a secret; leave --first-match out, or give the step a target flag beside it")
        }
    }

    /// What only the values show: one that a step would read as an option, and a secret in a step or a check that needs a
    /// process of its own, also a parameter that became one by `--arg-env`. Both would end the run in its middle.
    @discardableResult
    func check(_ given: Values) async throws -> ScriptSecrets {
        let store = VariableStore(), secrets = ScriptSecrets(given), names = Set(parameters.map(\.name))
        func usesSecret(_ text: String) -> Bool { !given.secretNames.isDisjoint(with: VariableStore.references(in: text)) }
        /// Nil when a captured value is in the text: it is looked at when the step runs.
        func known(_ text: String, _ index: Int, _ substitute: () async throws -> String) async throws -> String? {
            guard names.isSuperset(of: VariableStore.references(in: text)) else { return nil }
            do { return try await substitute() } catch let error as ScriptDispatchError { throw refused(index, error.message) }
        }
        /// The words of the step are in some of these, and a secret can be in the words (#570).
        func refused(_ index: Int, _ why: String) -> Problem { Problem("step \(index): \(secrets.redacted(why))") }
        for (name, value) in given.values { await store.bind(name: name, value: value) }
        for (index, step) in steps.enumerated() {
            if let condition = conditions[index], names.contains(condition.name),
               await !ExpressionEvaluator.evaluate(condition, store: store) { continue }
            let code = ScriptCode.positions(cmd: step.cmd, args: step.args)
            // By the names as well: an argument can have a secret beside a captured value.
            var hasSecret = secrets.isIn(step.cmd) || step.args.contains(where: usesSecret)
            for (position, arg) in step.args.enumerated() {
                // What an argument begins with is known also when a captured value stands behind it. One `-` alone is not enough: the
                // whole argument can still be `-`.
                if code[position] == nil, ScriptInterpreter.readsAsOption(try await store.substitute(VariableStore.part(of: arg, before: names)), at: position, of: step) {
                    throw refused(index, ScriptDispatchError.valueReadAsOption(arg).message)
                }
                guard let value = try await known(arg, index, {
                    code[position] == nil ? try await store.substitute(arg) : try await store.substitute(
                        inCode: String(arg.dropFirst(code[position]!)), expressionOnly: step.cmd.split(separator: " ").first == "wait")
                }) else { continue }
                hasSecret = hasSecret || secrets.isIn(value)
            }
            if hasSecret, let why = SecretStepDispatcher.obstacle(cmd: step.cmd, args: step.args) {
                throw refused(index, why + secrets.whose([step.cmd] + step.args, in: "The words of the step"))
            }
            if let dialog = step.dialog {
                var texts: [String?] = []
                for text in dialog.texts { texts.append(try await known(text, index, { try await store.substitute(text) })) }
                if let problem = StepDialog.problem(from: texts[0], message: texts[1], button: texts[2]) { throw refused(index, "'dialog' \(problem)") }
            }
            for check in [step.before, step.after].compactMap({ $0 }) {
                let asked = try await known(check.js, index) { try await store.substitute(inCode: check.js) }
                if usesSecret(check.js) || secrets.isIn(asked ?? check.js) { try Self.checkTakesSecret(index, step) }
            }
        }
        return secrets
    }

    private static func ofAWholeValue(_ pattern: String) -> String { "\\A(?:\(pattern))\\z" }

    /// The values of a run. An empty one is none: a required parameter needs another, and one that can be left out is left
    /// out, whatever its pattern is. No message contains a value, nor what was given in the place of a name: a shell that put a
    /// password there would show it.
    func values(arguments: [String], fromEnvironment: [String], environment: [String: String]) throws -> Values {
        var result = Values()
        func take(_ index: Int, _ text: String, option: String, form: String) throws -> (Parameter, String) {
            guard let equals = text.firstIndex(of: "=") else { throw Problem("\(option) takes \(form); number \(index + 1) of them has no `=`") }
            let name = String(text[..<equals])
            guard let parameter = parameters.first(where: { $0.name == name }) else {
                let names = parameters.map(\.name).joined(separator: ", ")
                throw Problem("number \(index + 1) of \(option) is for a parameter that the script does not have" + (names.isEmpty ? " (it has none)" : " (it has \(names))"))
            }
            guard result.values[name] == nil else { throw Problem("the parameter '\(name)' is given twice") }
            return (parameter, String(text[text.index(after: equals)...]))
        }
        for (index, text) in arguments.enumerated() {
            let (parameter, value) = try take(index, text, option: "--arg", form: "name=value")
            guard !parameter.secret else {
                throw Problem("the parameter '\(parameter.name)' is a secret: put it into an environment variable and give --arg-env \(parameter.name)=NAME_OF_THE_VARIABLE")
            }
            result.values[parameter.name] = value
        }
        for (index, text) in fromEnvironment.enumerated() {
            let (parameter, variable) = try take(index, text, option: "--arg-env", form: "name=VARIABLE")
            guard let value = environment[variable] else {
                throw Problem("--arg-env \(parameter.name): there is no such environment variable. It takes the name of the variable without a `$`, not its value")
            }
            result.values[parameter.name] = value
            if !value.isEmpty {
                result.secrets.append(value)
                result.secretNames.insert(parameter.name)
            }
        }
        for parameter in parameters {
            let value = result.values[parameter.name] ?? ""
            result.values[parameter.name] = value
            if value.isEmpty {
                if parameter.required { throw Problem("the parameter '\(parameter.name)' is missing" + (parameter.description.map { " (\($0))" } ?? "")) }
            } else if let pattern = parameter.pattern, value.range(of: Self.ofAWholeValue(pattern), options: .regularExpression) == nil {
                throw Problem("the value of the parameter '\(parameter.name)' does not match \(pattern)")
            }
        }
        return result
    }
}
