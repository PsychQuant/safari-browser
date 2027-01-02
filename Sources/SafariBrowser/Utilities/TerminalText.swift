import Foundation

/// Escaping belongs at the text boundary, never in stored values or matching.
/// Limits count rendered Unicode scalars: even a single grapheme with thousands
/// of combining marks cannot make a diagnostic exceed its budget.
enum TerminalText {
    static let truncationMarker = "…[truncated]"
    static let dialogFieldLimit = 256

    /// A text of a page for an error (#581): each control character, line breaks included, as an escape, and all else as it
    /// is. A backslash stays one, so a text that is shown twice, as one that crosses the daemon can be, is escaped once.
    static func visible(_ raw: String) -> String { visible(raw, keeping: []) }

    /// The same, and the characters in `kept` stay as they are.
    static func visible(_ raw: String, keeping kept: Set<UnicodeScalar>) -> String {
        let scalars = raw.unicodeScalars
        guard let first = scalars.firstIndex(where: { escape(for: $0) != nil && !kept.contains($0) }) else { return raw }
        var text = String.UnicodeScalarView(scalars[..<first])
        for scalar in scalars[first...] {
            if !kept.contains(scalar), let escape = escape(for: scalar) { text.append(contentsOf: escape.unicodeScalars) }
            else { text.append(scalar) }
        }
        return String(text)
    }

    /// How a character that acts on the terminal is shown, or nil for one that does not.
    private static func escape(for scalar: UnicodeScalar) -> String? {
        switch scalar.value {
        case 0x09: "\\t"
        case 0x0A: "\\n"
        case 0x0D: "\\r"
        case 0...0x1F, 0x7F...0x9F, 0x2028, 0x2029, 0x061C, 0x200E, 0x200F, 0x202A...0x202E, 0x2066...0x2069:
            "\\u{\(String(scalar.value, radix: 16).uppercased())}"
        default: nil
        }
    }

    static func escaped(_ raw: String, limit: Int? = nil, localField: Bool = false, foldDialogWhitespace: Bool = false,
                        keepsBackslashes: Bool = false) -> String {
        var rendered = ""
        if limit == nil { rendered.reserveCapacity(raw.utf8.count) }
        var tokens: [String] = []
        var size = 0
        var previousSpace = false
        let input = foldDialogWhitespace ? raw.trimmingCharacters(in: .whitespacesAndNewlines) : raw
        for original in input.unicodeScalars {
            let scalar: UnicodeScalar
            if foldDialogWhitespace && [0x0A, 0x0B, 0x0C, 0x0D, 0x85, 0x2028, 0x2029].contains(original.value) {
                scalar = " "
            } else {
                scalar = original
            }
            let value = scalar.value
            if foldDialogWhitespace && value == 0x20 && previousSpace { continue }
            let token: String?
            switch value {
            case 0x22: token = "\\\""
            case 0x5C: token = keepsBackslashes ? "\\" : "\\\\"
            case 0x2014 where localField, 0x2190 where localField:
                token = "\\u{\(String(value, radix: 16).uppercased())}"
            case 0x20 where localField && previousSpace:
                token = "\\u{20}"
            default: token = escape(for: scalar)
            }
            previousSpace = value == 0x20
            guard let limit else {
                // Unbounded fields never need to roll back a partial escape.
                if let token { rendered += token }
                else { rendered.unicodeScalars.append(scalar) }
                continue
            }
            let piece = token ?? String(scalar)
            let count = piece.unicodeScalars.count
            if size + count > limit {
                let marker = truncationMarker
                while size + marker.unicodeScalars.count > limit, let removed = tokens.popLast() {
                    size -= removed.unicodeScalars.count
                }
                return tokens.joined() + marker
            }
            tokens.append(piece)
            size += count
        }
        return limit == nil ? rendered : tokens.joined()
    }

    static func quotedDialogField(_ raw: String, limit: Int = dialogFieldLimit) -> String {
        "\"" + escaped(raw, limit: limit - 2, foldDialogWhitespace: true) + "\""
    }
}
