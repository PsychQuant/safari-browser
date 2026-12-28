import ArgumentParser
import Foundation

/// `safari-browser config`: what is set for every command, and where (#554). It reads, and does not ask Safari.
struct ConfigCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "config",
        abstract: "Show the Safari profile that commands use without --profile, and where it is set",
        discussion: """
        --profile wins over the variable SAFARI_BROWSER_PROFILE, and that over the file ~/.config/safari-browser/config.json:
          {"profile": "Work"}
        An empty variable means no preferred profile, whatever the file says. When what is set cannot be used, the commands that need it stop, and so does this one.
        """
    )

    @Flag(name: .long, help: "Print JSON: profile, source (environment or file) and file") var json = false

    func run() throws {
        let file = PreferredProfile.home.map { PreferredProfile.file(in: $0).path }
        try PreferredProfile.requireUsable()
        print(try Self.text(PreferredProfile.current, file: file, json: json))
    }

    static func text(_ preferred: PreferredProfile?, file: String?, json: Bool) throws -> String {
        let source: String? = preferred.map {
            switch $0.source {
            case .environment: "environment"
            case .file: "file"
            case .run: "run"
            }
        }
        if json {
            let object: [String: Any] = ["profile": preferred?.name ?? NSNull(), "source": source ?? NSNull(), "file": file ?? NSNull()]
            return String(decoding: try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .withoutEscapingSlashes]), as: UTF8.self)
        }
        guard let preferred else {
            return "profile: none, so commands look at the windows of every profile" + (file.map { "\nfile: \($0)" } ?? "")
        }
        return "profile: \(TerminalText.escaped(preferred.name, limit: 1024)) (from \(TerminalText.escaped(preferred.origin, limit: 1024)))"
    }
}
