import Foundation

/// Per-invocation variable store backing `var:` capture and `$name`
/// substitution per Requirement: Variable capture and substitution.
///
/// Scope is one `exec` invocation only — the store is created on entry to
/// `ExecCommand.run()` and discarded on exit. Nothing persists across CLI
/// calls, preserving the stateless-CLI contract.
///
/// Actor-isolated to make concurrent reads from the daemon path safe; the
/// step loop itself runs serially (steps must observe each other in
/// document order) but the actor barrier costs nothing in the serial case.
actor VariableStore {
    private var values: [String: String] = [:]

    func bind(name: String, value: String) {
        values[name] = value
    }

    func lookup(name: String) -> String? {
        values[name]
    }

    func contains(name: String) -> Bool {
        if let v = values[name] { return !v.isEmpty }
        return false
    }

    /// Resolves `$name` references in a string. A `$` followed by a letter or `_`, then letters,
    /// digits or `_` (letters and digits as `Character.isLetter` and `isNumber` define them, so
    /// not only ASCII), is a substitution; `\\$` is a literal `$`. Anything else (e.g., `$1`, `$%`)
    /// is left untouched so legitimate dollar usage in shell-like contexts isn't mangled. The
    /// grammar lives in `reference(in:at:)`, which this and the exec pre-flight both use.
    ///
    /// Throws `ScriptDispatchError.undefinedVariable` when a reference is
    /// well-formed but the name is not bound.
    func substitute(_ input: String) throws -> String {
        guard input.utf8.contains(36) else { return input }
        var result = ""
        result.reserveCapacity(input.utf8.count)

        let chars = Array(input)
        var i = 0
        while i < chars.count {
            let ch = chars[i]
            if ch == "\\", i + 1 < chars.count, chars[i + 1] == "$" {
                result.append("$")
                i += 2
                continue
            }
            if let (name, end) = Self.reference(in: chars, at: i) {
                guard let value = values[name] else {
                    throw ScriptDispatchError.undefinedVariable(name)
                }
                result.append(value)
                i = end
                continue
            }
            result.append(ch)
            i += 1
        }
        return result
    }

    /// The code of a step, with every captured value as a string of JavaScript (`ScriptCode`, #286).
    func substitute(inCode code: String, expressionOnly: Bool = false) throws -> String {
        try ScriptCode(code) { name in
            guard let value = values[name] else { throw ScriptDispatchError.undefinedVariable(name) }
            return value
        }.rendered(expressionOnly: expressionOnly)
    }

    /// The `$name` reference that starts at `index`, if there is one: its name and the index
    /// after it. The scanner `substitute` and the exec pre-flight share. (The expression
    /// evaluator of an `if:` condition has a scanner of its own for the name it reads.)
    static func reference(in chars: [Character], at index: Int) -> (name: String, end: Int)? {
        guard index < chars.count, chars[index] == "$" else { return nil }
        return identifier(in: chars, at: index + 1)
    }

    static func identifier(in chars: [Character], at start: Int) -> (name: String, end: Int)? {
        guard chars.indices.contains(start), isIdentStart(chars[start]) else { return nil }
        var end = start + 1
        while end < chars.count, isIdentContinue(chars[end]) { end += 1 }
        return (String(chars[start..<end]), end)
    }

    /// Whether an argument begins with a `$name` reference (#220). Substitution can turn such an
    /// argument into anything — `-1`, a flag name — so a step that has one has no shape until it
    /// runs, and a refusal then comes after earlier steps have run and cannot fall back: the step
    /// is not sent to the daemon. An argument that begins with anything else keeps its first
    /// character whatever a later reference is replaced by, so the shape rules (a `-` prefix, a
    /// flag's value) cannot change under it. A leading `\\$` is a literal, not a reference.
    static func beginsWithReference(_ input: String) -> Bool {
        input.utf8.first == 36 && reference(in: Array(input), at: 0) != nil
    }

    /// Whether an argument has a `$name` reference anywhere (a `\\$` is a literal and does not count). Only
    /// a step whose shape depends on every character of an argument needs this: a `press` key made only of
    /// `+` has no name, and `+$k` becomes one when `$k` is empty (#219).
    static func containsReference(_ input: String) -> Bool {
        guard input.utf8.contains(36) else { return false }
        let chars = Array(input)
        var i = 0
        while i < chars.count {
            if chars[i] == "\\", i + 1 < chars.count, chars[i + 1] == "$" { i += 2; continue }
            if reference(in: chars, at: i) != nil { return true }
            i += 1
        }
        return false
    }

    /// What stands in front of the first `$name` whose name is not one of `names`; the whole text when there is none (#493).
    static func part(of input: String, before names: Set<String>) -> String {
        guard input.utf8.contains(36) else { return input }
        let chars = Array(input)
        var i = 0
        while i < chars.count {
            if chars[i] == "\\", i + 1 < chars.count, chars[i + 1] == "$" { i += 2; continue }
            guard let (name, end) = reference(in: chars, at: i) else { i += 1; continue }
            if !names.contains(name) { return String(chars[..<i]) }
            i = end
        }
        return input
    }

    /// The names of the `$name` and `${raw:name}` references of a text (#493).
    static func references(in input: String) -> [String] { scan(input).map(\.name) }

    /// The names of the `${raw:name}` references alone.
    static func rawReferences(in input: String) -> [String] { scan(input).filter(\.isRaw).map(\.name) }

    private static func scan(_ input: String) -> [(name: String, isRaw: Bool)] {
        guard input.utf8.contains(36) else { return [] }
        let chars = Array(input)
        var names: [(name: String, isRaw: Bool)] = [], i = 0
        while i < chars.count {
            if chars[i] == "\\", i + 1 < chars.count, chars[i + 1] == "$" { i += 2; continue }
            let plain = reference(in: chars, at: i)
            guard let (name, end) = plain ?? ScriptCode.rawReference(in: chars, at: i) else { i += 1; continue }
            names.append((name, plain == nil))
            i = end
        }
        return names
    }

    private static func isIdentStart(_ c: Character) -> Bool {
        c.isLetter || c == "_"
    }

    private static func isIdentContinue(_ c: Character) -> Bool {
        c.isLetter || c.isNumber || c == "_"
    }
}

/// Runtime errors emitted during script dispatch. Distinct from parse-time
/// errors so the result-array writer can format them with the right code.
enum ScriptDispatchError: Error, Equatable {
    case undefinedVariable(String)
    case invalidCondition(String)
    case unsupportedInExec(String)
    /// #220: the command is supported in-process, but the step's arguments are not a shape the
    /// in-process dispatcher runs exactly as the CLI command would.
    case unsupportedArguments(String)
    /// #286: a `$name` in the code of a `js` step that stands where no value can stand.
    case referenceIsNotAValue(String)
    /// #493: a secret in a step that has to run in a process of its own, and why it has to.
    case secretInAnArgument(String)
    /// #492: a captured value that begins with `-`, where the step's command would read it as an option.
    case valueReadAsOption(String)

    var code: String {
        switch self {
        case .undefinedVariable: return "undefinedVariable"
        case .invalidCondition: return "invalidCondition"
        case .unsupportedInExec: return "unsupportedInExec"
        case .unsupportedArguments: return "unsupportedArguments"
        case .referenceIsNotAValue: return "referenceIsNotAValue"
        case .secretInAnArgument: return "secretInAnArgument"
        case .valueReadAsOption: return "valueReadAsOption"
        }
    }

    var message: String {
        switch self {
        case .undefinedVariable(let name): return "$\(name) is not bound"
        case .invalidCondition(let msg): return msg
        case .unsupportedInExec(let cmd):
            return "command '\(cmd)' is not yet available in exec scripts"
        case .unsupportedArguments(let cmd):
            return "step '\(cmd)' is not one the in-process dispatcher runs exactly as the CLI command would (its arguments are not a shape it honours); "
                + "run the script without the daemon (the same script then runs each step as its own command)"
        case .secretInAnArgument(let why):
            return "there is a secret in the arguments, so this was not run: \(why)"
        case .referenceIsNotAValue(let name):
            return "$\(name) is a string in code (a `js` step, `wait --js`), quotes included, and here it is inside a string, a template, a regular expression or a comment, "
                + "or the code does not parse. Write 'Title: ' + $\(name) instead of 'Title: $\(name)'. ${raw:\(name)} inserts the text as it is; "
                + "text that comes from a page then runs as code. The condition of `wait` has to be an expression, not a statement such as `return …` or `…;`, and not one with a parenthesis that has no other half"
        case .valueReadAsOption(let argument):
            return "the argument \(argument) begins with `-` once its value is in it, so the command would read it as an option; the step was not run. "
                + "If it may begin with `-`, put \"--\" in front of the arguments that are no options, and options in front of that: "
                + "{\"cmd\":\"fill\",\"args\":[\"--\",\"#field\",\"$v\"]}. For the value of an option write it in one piece: --url=$v"
        }
    }
}
