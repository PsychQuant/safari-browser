import Foundation
import JavaScriptCore

/// #286: a captured value in the code of a `js` step or in the condition of `wait --js`. A page decides what its title and its address say, so a value
/// goes into the code as a JSON string literal, and only where a value can stand.
///
/// The literal alone is not enough. Inside a string of the code its own quotes end that string, and the text of the
/// page is code again. So a reference in a string, a template, a regular expression or a comment is refused, and so
/// is one in code that does not parse, where nobody can tell. JavaScriptCore, the engine of Safari, answers both: the
/// code must parse with an ordinary value in the place of every reference, and must not parse with a character that
/// only a string, a template, a regular expression or a comment can hold. The code to send must parse too: an ordinary
/// value is an array, which after a value reads as an index (`'a' $x`), and a string there is an error. Nothing is run here.
struct ScriptCode {
    private enum Part {
        case text(String)
        case literal(name: String, value: String)
    }

    private static let ordinaryValue = "[0]"
    /// The lowest and the highest: in a regular expression one of them can stand at each end of a range.
    private static let notCode = ["\u{1}", "\u{FFFF}"]

    private var parts: [Part] = []

    /// The code of a step with its references. `$name` is a value; `${raw:name}` is the captured text as it is, for a
    /// script that builds code on purpose.
    init(_ source: String, value: (String) throws -> String) rethrows {
        let characters = Array(source)
        var text = "", index = 0
        while index < characters.count {
            if characters[index] == "\\", index + 1 < characters.count, characters[index + 1] == "$" {
                text.append("$")
                index += 2
            } else if let (name, end) = Self.rawReference(in: characters, at: index) {
                text += try value(name)
                index = end
            } else if let (name, end) = VariableStore.reference(in: characters, at: index) {
                parts += [.text(text), .literal(name: name, value: try value(name))]
                text = ""
                index = end
            } else {
                text.append(characters[index])
                index += 1
            }
        }
        parts.append(.text(text))
    }

    /// `${raw:name}`. It is not JavaScript, so no template of a page's own code reads as one.
    static func rawReference(in characters: [Character], at index: Int) -> (name: String, end: Int)? {
        let opening = Array("${raw:")
        guard index + opening.count < characters.count, characters[index] == "$",
              Array(characters[index..<(index + opening.count)]) == opening,
              // The name has the grammar of `$name`, whose scanner starts at a `$`.
              let (name, end) = VariableStore.reference(in: ["$"] + characters[(index + opening.count)...], at: 0) else { return nil }
        let close = index + opening.count + end - 1
        guard close < characters.count, characters[close] == "}" else { return nil }
        return (name, close + 1)
    }

    /// The code to send. The condition of `wait` is put into parentheses, so only an expression counts there.
    func rendered(expressionOnly: Bool = false) throws -> String {
        let names = parts.enumerated().compactMap { index, part -> (index: Int, name: String)? in
            if case .literal(let name, _) = part { return (index, name) }
            return nil
        }
        guard let first = names.first else { return text { _, _ in "" } }
        guard let context = JSGlobalContextCreate(nil) else { throw ScriptDispatchError.referenceIsNotAValue(first.name) }
        defer { JSGlobalContextRelease(context) }
        // The CLI sends the code as an expression when it is one, and as a function body otherwise; the daemon always
        // as a function body. A reference has to be a value in every form that parses.
        let ordinary = text { _, _ in Self.ordinaryValue }
        var forms = [("(function(){return (\n", "\n)})"), ("(function(){\n", "\n})")].prefix(expressionOnly ? 1 : 2).filter {
            Self.parses($0.0 + ordinary + $0.1, in: context)
        }
        // A `)` in the condition can close the parentheses around it (`$t); (1`). It cannot close a bracket.
        if expressionOnly, !Self.parses("(function(){return [\n" + ordinary + "\n]})", in: context) { forms = [] }
        for (index, name) in names {
            // The `]` of the ordinary value can close a class of a regular expression that a string leaves open.
            let probes = Self.notCode.flatMap { character in
                [Self.ordinaryValue, "\"\""].map { other in text { at, _ in at == index ? character : other } }
            }
            guard !forms.isEmpty, !forms.contains(where: { form in probes.contains { Self.parses(form.0 + $0 + form.1, in: context) } }) else {
                throw ScriptDispatchError.referenceIsNotAValue(name)
            }
        }
        let literals = try text { _, value in String(decoding: try JSONEncoder().encode(value), as: UTF8.self) }
        guard forms.contains(where: { Self.parses($0.0 + literals + $0.1, in: context) }) else {
            // The message names the reference that is at fault: the first whose value alone does not parse.
            let fault = names.first { reference in
                let one = text { at, _ in at == reference.index ? "\"\"" : Self.ordinaryValue }
                return !forms.contains { Self.parses($0.0 + one + $0.1, in: context) }
            }
            throw ScriptDispatchError.referenceIsNotAValue((fault ?? first).name)
        }
        return literals
    }

    private func text(_ literal: (Int, String) throws -> String) rethrows -> String {
        try parts.enumerated().map { index, part in
            switch part {
            case .text(let text): return text
            case .literal(_, let value): return try literal(index, value)
            }
        }.joined()
    }

    private static func parses(_ code: String, in context: JSGlobalContextRef) -> Bool {
        let units = Array(code.utf16)
        guard let script = JSStringCreateWithCharacters(units, units.count) else { return false }
        defer { JSStringRelease(script) }
        return JSCheckScriptSyntax(context, script, nil, 1, nil)
    }

    /// Which arguments of a step are code, with the number of characters in front of it (`--js=` of `wait`). A closed
    /// list: the code of `js`, and the value of `--js` of `wait`. `cmd` is cut as `CommandDispatch.invocation` cuts it,
    /// so `js --large` is `js`.
    static func positions(cmd: String, args: [String]) -> [Int: Int] {
        let words = cmd.split(separator: " ").map(String.init)
        guard let command = words.first else { return [:] }
        let options = Array(words.dropFirst()), all = options + args
        var found: [Int: Int] = [:]
        if command == "js" {
            for position in positions(in: all) { found[position - options.count] = 0 }
        } else if command == "wait" {
            for (position, argument) in all.enumerated() {
                if argument == "--js" { found[position + 1 - options.count] = 0 }
                if argument.hasPrefix("--js=") { found[position - options.count] = "--js=".count }
            }
        }
        return found.filter { args.indices.contains($0.key) }
    }

    /// The ones of `js` that are neither an option nor the value of one. The value of an option (`--url $u`,
    /// `--file $path`) is not code.
    private static func positions(in arguments: [String]) -> Set<Int> {
        let takesValue = TargetOptions.targetFlagNames.union(["--file", "--output"])
        var positions: Set<Int> = [], index = 0
        while index < arguments.count {
            if arguments[index] == "--" { return positions.union((index + 1)..<arguments.count) }
            if takesValue.contains(arguments[index]) { index += 2; continue }
            if !arguments[index].hasPrefix("-") { positions.insert(index) }
            index += 1
        }
        return positions
    }
}
