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

    /// What a run starts with. `secrets` are the values that came from the environment or belong to a secret parameter.
    struct Values: Equatable { var values: [String: String] = [:], secrets: [String] = [] }

    let description: String?
    let parameters: [Parameter]
    let steps: [ScriptStep]

    init(_ data: Data, maxSteps: Int = ScriptInterpreter.defaultMaxSteps) throws {
        guard let root = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) else { throw Problem("the script is not valid JSON") }
        let object = root as? [String: Any] ?? ["steps": root]
        if let unknown = object.keys.filter({ !["description", "params", "steps"].contains($0) }).min() {
            throw Problem("the script has a key it cannot have: '\(unknown)' (it has 'description', 'params' and 'steps')")
        }
        guard let list = object["steps"] else { throw Problem("the script has no 'steps'") }
        do {
            let source = try JSONSerialization.data(withJSONObject: list, options: [.fragmentsAllowed])
            steps = try ScriptInterpreter.parseScript(source: String(decoding: source, as: UTF8.self), maxSteps: maxSteps)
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
        if let pattern, (try? NSRegularExpression(pattern: pattern)) == nil {
            throw Problem("the pattern of the parameter '\(name)' is no regular expression")
        }
        return Parameter(name: name, description: try value("description", "text", String.self), required: try value("required", "true or false", Bool.self) ?? true,
                         secret: try value("secret", "true or false", Bool.self) ?? false, pattern: pattern)
    }

    /// A name that nothing gives a value to, code made of a parameter, and a secret in a step that needs a process of its
    /// own are mistakes of the script. They are found here, and not in the middle of a run.
    private func checkReferences() throws {
        let secret = Set(parameters.filter(\.secret).map(\.name))
        var known = Set(parameters.map(\.name))
        for (index, step) in steps.enumerated() {
            let checks = [step.before, step.after].compactMap { $0 }
            for text in step.args + checks.flatMap({ [$0.js, $0.equals] }) {
                let characters = Array(text)
                for position in characters.indices {
                    if let (name, _) = ScriptCode.rawReference(in: characters, at: position), parameters.contains(where: { $0.name == name }) {
                        throw Problem("step \(index): ${raw:\(name)} would make code of a parameter; a parameter is a value, so write $\(name)")
                    }
                }
                let names = VariableStore.references(in: text)
                if let unknown = names.first(where: { !known.contains($0) }) {
                    throw Problem("step \(index): $\(unknown) is neither a parameter nor captured by an earlier step")
                }
            }
            if !secret.isDisjoint(with: step.args.flatMap(VariableStore.references)), !SecretStepDispatcher.canRunHere(step) {
                throw Problem("step \(index): `\(step.cmd)` cannot take a secret, because it runs in a process of its own and its arguments are visible there")
            }
            if let name = step.varName {
                guard !parameters.contains(where: { $0.name == name }) else { throw Problem("step \(index) captures into '\(name)', which is a parameter") }
                known.insert(name)
            }
        }
    }

    /// The values of a run, all checked: nothing has touched a page yet. No message contains a value.
    func values(arguments: [String], fromEnvironment: [String], environment: [String: String]) throws -> Values {
        var result = Values()
        func take(_ text: String, option: String) throws -> (Parameter, String) {
            guard let equals = text.firstIndex(of: "=") else { throw Problem("\(option) takes name=value; there is no `=` after '\(text.prefix(40))'") }
            let name = String(text[..<equals])
            guard let parameter = parameters.first(where: { $0.name == name }) else {
                let names = parameters.map(\.name).joined(separator: ", ")
                throw Problem("the script has no parameter '\(name)'" + (names.isEmpty ? " (it has none)" : " (it has \(names))"))
            }
            guard result.values[name] == nil else { throw Problem("the parameter '\(name)' is given twice") }
            return (parameter, String(text[text.index(after: equals)...]))
        }
        for text in arguments {
            let (parameter, value) = try take(text, option: "--arg")
            guard !parameter.secret else {
                throw Problem("the parameter '\(parameter.name)' is a secret: put it into an environment variable and give --arg-env \(parameter.name)=NAME_OF_THE_VARIABLE")
            }
            result.values[parameter.name] = value
        }
        for text in fromEnvironment {
            let (parameter, variable) = try take(text, option: "--arg-env")
            guard let value = environment[variable] else { throw Problem("--arg-env \(parameter.name): there is no environment variable '\(variable)'") }
            result.values[parameter.name] = value
            if !value.isEmpty { result.secrets.append(value) }
        }
        for parameter in parameters {
            let value = result.values[parameter.name] ?? ""
            result.values[parameter.name] = value
            if value.isEmpty {
                if parameter.required { throw Problem("the parameter '\(parameter.name)' is missing" + (parameter.description.map { " (\($0))" } ?? "")) }
            } else if let pattern = parameter.pattern, value.range(of: "\\A(?:\(pattern))\\z", options: .regularExpression) == nil {
                throw Problem("the value of the parameter '\(parameter.name)' does not match \(pattern)")
            }
        }
        return result
    }
}
