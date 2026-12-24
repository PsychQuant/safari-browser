import Foundation
import JavaScriptCore

/// #286: a captured value in the code of a `js` step. A page decides what its title and its address say, so a value
/// goes into the code as a JSON string literal, and only where a value can stand.
///
/// The literal alone is not enough. Inside a string of the code its own quotes end that string, and the text of the
/// page is code again. So a reference in a string, a template, a regular expression or a comment is refused, and so
/// is one in code that does not parse, where nobody can tell. JavaScriptCore, the engine of Safari, answers both: the
/// code must parse with an ordinary value in the place of every reference, and must not parse with a character that
/// only a string, a template, a regular expression or a comment can hold. Nothing is run here.
struct ScriptCode {
    private enum Part {
        case text(String)
        case literal(name: String, value: String)
    }

    private static let ordinaryValue = "[0]"
    private static let notCode = "\u{1}"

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

    /// The code to send.
    func rendered() throws -> String {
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
        let forms = [("(function(){return (\n", "\n)})"), ("(function(){\n", "\n})")].filter {
            Self.parses($0.0 + ordinary + $0.1, in: context)
        }
        for (index, name) in names {
            let probe = text { at, _ in at == index ? Self.notCode : Self.ordinaryValue }
            guard !forms.isEmpty, !forms.contains(where: { Self.parses($0.0 + probe + $0.1, in: context) }) else {
                throw ScriptDispatchError.referenceIsNotAValue(name)
            }
        }
        return try text { _, value in String(decoding: try JSONEncoder().encode(value), as: UTF8.self) }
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

    /// Which arguments of a `js` step are its code: the ones that are neither an option nor the value of one. The
    /// value of an option (`--url $u`, `--file $path`) is not code.
    static func positions(in arguments: [String]) -> Set<Int> {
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
