import Foundation

/// Output discipline shared by the four local-data-query commands (#109).
///
/// The rule it enforces is the one `documents` established in #46: explanatory
/// text goes to stderr, parseable rows go to stdout. That is what makes
/// `safari-browser history 2>/dev/null` yield only data rows, with no banner
/// to strip first. Fields are separated by two spaces, not tabs, so `cut -f`
/// does not apply — `--json` is the path for programmatic consumption.
enum LocalDataOutput {

    /// Keep every external value inside its own single-line text field.
    static func sanitizeTextField(_ raw: String) -> String {
        TerminalText.escaped(raw, localField: true)
    }

    static func writeStderr(_ text: String) {
        FileHandle.standardError.write(Data(text.utf8))
    }

    /// Emits either the JSON array or the text rows, with the legend on stderr.
    ///
    /// Defer both representations. Row formatting can include dates and field escaping.
    static func emit(
        json: Bool,
        jsonData: () throws -> Data,
        textRows: @autoclosure () -> [String],
        legend: String
    ) throws {
        if json {
            try writeJSON(jsonData())
        } else {
            writeText(textRows(), legend: legend)
        }
    }

    static func writeJSON(_ data: Data) {
        print(String(data: data, encoding: .utf8) ?? "[]")
    }

    static func writeText(_ textRows: [String], legend: String) {
        // Legend first and only when there is something to label — a legend
        // above zero rows is noise, and on stderr it cannot be filtered by
        // the usual stdout pipeline.
        if !textRows.isEmpty {
            writeStderr(legend + "\n")
        }
        for row in textRows {
            print(row)
        }
    }

    /// A data file that simply is not there.
    ///
    /// Exits the command successfully: `CloudTabs.db` is absent on every Mac
    /// that never turned on iCloud tab syncing, which is a configuration
    /// state and not a failure. Treating it as an error would make a normal
    /// setup look broken.
    static func reportAbsentSource(_ file: SafariDataFile, json: Bool) {
        writeStderr(
            """
            No \(file.describedSource) on this Mac — \(file.filename) does not exist.
            This is normal when the corresponding Safari feature has never been used.

            """)
        if json {
            print("[]")
        }
    }
}
