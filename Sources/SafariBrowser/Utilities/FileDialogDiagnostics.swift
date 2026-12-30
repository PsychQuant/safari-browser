import Foundation

/// AppleScript `log` writes stderr even when a file operation succeeds.
/// Render one bounded line so filenames and error text cannot inject controls.
enum FileDialogDiagnostics {
    static let renderedLimit = 4096

    /// What the script logs before it puts the path of the file into the clipboard, and when what was there is back.
    static let clipboardTaken = "the clipboard gets the path", clipboardBack = "the clipboard is back"

    /// Says that the clipboard has the path, for a script that was stopped before it could put back what was there (#549).
    /// The script says it itself, so nobody reads the clipboard or counts its changes, which another program makes too.
    static func lostClipboard(_ raw: String) -> String? {
        let lines = raw.split(whereSeparator: \.isNewline)
        guard let taken = lines.lastIndex(where: { $0 == clipboardTaken }), !lines[taken...].contains(where: { $0 == clipboardBack }) else { return nil }
        return "The script that used the file dialog was stopped while the path of the file was in the clipboard. What was in the clipboard before is lost.\n"
    }

    /// The two lines about the clipboard are for this program, not for the person.
    static func withoutMarks(_ raw: String) -> String {
        raw.split(separator: "\n", omittingEmptySubsequences: false).filter { $0 != clipboardTaken && $0 != clipboardBack }.joined(separator: "\n")
    }

    static func trace(_ all: String) -> String? {
        let raw = withoutMarks(all)
        guard !raw.isEmpty else { return nil }
        let prefix = "file dialog trace: "
        return prefix + TerminalText.escaped(raw, limit: renderedLimit - prefix.unicodeScalars.count - 1) + "\n"
    }

    static func writer(_ custom: (@Sendable (String) -> Void)?) -> @Sendable (String) -> Void {
        if let custom { return custom }
        if let context = DaemonRequestContext.current {
            return { context.emit($0) }
        }
        return { say($0) }
    }

    /// `FileHandle.write(_:)` ends the process when nobody reads any more, and the clipboard has to go back first.
    static func say(_ text: String, on handle: FileHandle = .standardError) {
        try? handle.write(contentsOf: Data(text.utf8))
    }
}
