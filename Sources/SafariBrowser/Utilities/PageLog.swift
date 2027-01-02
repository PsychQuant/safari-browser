import Foundation

/// The messages of a page that `console` and `errors` print, one below the other (#667).
enum PageLog {
    /// JavaScript that answers the messages in a buffer. The lines of a message after its first one are indented here,
    /// before the messages are joined: afterwards a line end in a message looks like the one between two messages.
    static func script(reading buffer: String, tail: Int? = nil) -> String {
        let slice = tail.map { $0 == 0 ? ".slice(0,0)" : ".slice(-\($0))" } ?? ""
        return "(\(buffer) || [])\(slice).map(function(m){ return String(m).replace(/\\r\\n?|\\n/g, '\\n    '); }).join('\\n')"
    }

    /// The answer with its control characters as escapes. Line ends and tabs stay, since neither writes over what is above.
    static func text(_ answer: String) -> String { TerminalText.visible(answer, keeping: ["\n", "\t"]) }
}
