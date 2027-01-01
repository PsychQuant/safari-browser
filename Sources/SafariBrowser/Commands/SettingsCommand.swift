import ArgumentParser
import Foundation

/// The settings of Safari that change what automation gets (#303, #388). They are read and never written: most of the
/// stored ones are synchronised to the other devices of the person.
struct SettingsCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "settings",
        abstract: "Read settings of Safari",
        subcommands: [SettingsShow.self]
    )
}

/// Where a download goes, as Safari stores it: in the preferences of its sandbox broker, for all profiles (#388).
enum DownloadLocation: Equatable {
    case folder(path: String)
    case ask
    case unknown(reason: String)

    static let domain = "com.apple.Safari.SandboxBroker"
    static let askKey = "AlwaysPromptForDownloadFolder"
    static let folderKey = "DownloadLocation"

    /// `preference` gives the value of a key, or nil without one. Nothing stands in for a key that is missing.
    static func read(_ preference: (String) -> Any?) -> DownloadLocation {
        guard let stored = preference(askKey) else { return .unknown(reason: "\(askKey) is not stored") }
        guard CFGetTypeID(stored as CFTypeRef) == CFBooleanGetTypeID(), let asks = stored as? Bool else {
            return .unknown(reason: "\(askKey) is not a Boolean")
        }
        if asks { return .ask }
        guard let bookmark = preference(folderKey) as? Data else { return .unknown(reason: "\(folderKey) is not stored as a bookmark") }
        // The path that the bookmark was made with. When no folder is there any more, the bookmark is followed to where the
        // folder went, as Safari does. It is not followed first: macOS writes a line to stderr then, about a right of Safari.
        guard let path = URL.resourceValues(forKeys: [.pathKey], fromBookmarkData: bookmark)?.path, !path.isEmpty else {
            return .unknown(reason: "\(folderKey) has no path that can be read")
        }
        if isFolder(path) { return .folder(path: path) }
        var isStale = false
        guard let moved = try? URL(resolvingBookmarkData: bookmark, options: [.withoutUI, .withoutMounting], bookmarkDataIsStale: &isStale),
              isFolder(moved.path) else { return .unknown(reason: "the folder that was chosen is not there") }
        return .folder(path: moved.path)
    }

    private static func isFolder(_ path: String) -> Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) && isDirectory.boolValue
    }

    static func current() -> DownloadLocation {
        read { CFPreferencesCopyAppValue($0 as CFString, domain as CFString) }
    }
}

/// One setting of Safari for one site, as `PerSitePreferences.db` has it (#303).
struct SiteSetting: Equatable {
    enum Value: Equatable { case number(Int), decimal(Double), text(String), null }

    /// The name in the database, without `PerSitePreferences` in front.
    let key: String
    /// Nil when nothing is stored for the site.
    let value: Value?

    static let prefix = "PerSitePreferences"
    /// The settings that were seen in the database, in the order they are shown. Others that are stored for a site follow.
    static let known: [(key: String, name: String)] = [
        ("Downloads", "downloads"), ("PopUpWindow", "pop-up windows"), ("Geolocation", "location"),
        ("ContentBlockers", "content blockers"), ("UseReader", "reader"), ("OpenApplications", "open in an app"),
    ]

    var name: String { Self.known.first { $0.key == key }?.name ?? key }

    /// Only what was measured (#303, macOS 27.4): a download from a site with 0 begins at once. Everything else is shown as
    /// it is stored, and is not explained. Without a value the general setting of Safari applies, and that was not looked for.
    var meaning: String? {
        switch (key, value) {
        case ("Downloads", .number(0)): "allow"
        default: nil
        }
    }

    static func settings(of host: String, in database: SQLiteReader.Database) throws -> [SiteSetting] {
        // A site has at most one row for a setting: the table says so for `domain` as it is written, and Safari writes it in
        // small letters.
        let sql = "SELECT preference, preference_value FROM preference_values WHERE domain = ? ORDER BY preference"
        let rows = try SQLiteReader.query(in: database, sql: sql, bindings: [.text(host)]) { row -> SiteSetting? in
            guard row.count == 2, let name = row[0].stringValue else { return nil }
            let value: Value
            switch row[1] {
            case .integer(let number): value = .number(number)
            case .double(let number): value = .decimal(number)
            case .text(let text): value = .text(text)
            case .null: value = .null
            }
            return SiteSetting(key: name.hasPrefix(prefix) ? String(name.dropFirst(prefix.count)) : name, value: value)
        }
        return known.map { one in rows.first { $0.key == one.key } ?? SiteSetting(key: one.key, value: nil) }
            + rows.filter { row in !known.contains { $0.key == row.key } }
    }
}

struct SettingsShow: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "show",
        abstract: "Show where downloads go, and with --host what Safari stores for one site (requires Full Disk Access)",
        discussion: """
            Nothing is changed, and Safari does not have to run. Full Disk Access is
            needed for what is stored for a site. Where downloads go can be read
            without --host, and needs no permission.

            A value is explained only where it was measured. Otherwise it is shown as
            Safari stores it. A site without a value follows the general setting of
            Safari, and that one is not shown.

            Sites are looked up one at a time: the list of all of them says where you
            have been.
            """
    )

    @Option(name: .long, help: "The host as Safari stores it, such as www.example.org. A site with and without www. are two")
    var host: String?

    @Flag(name: .long, help: "Output as JSON")
    var json = false

    func validate() throws {
        guard let host else { return }
        if host.isEmpty || host.contains(where: { "/:@?#".contains($0) || $0.isWhitespace }) {
            throw ValidationError("--host needs the host alone, such as www.example.org, without a scheme, a port or a path")
        }
    }

    func run() throws {
        try run(location: .current(), database: SafariDataStore.safariDirectory.appendingPathComponent("PerSitePreferences.db"))
    }

    func run(location: DownloadLocation, database: URL) throws {
        let host = host?.lowercased()
        var settings: [SiteSetting]?
        if let host {
            do {
                settings = try SafariDataStore.withDatabaseSnapshot(sourceURL: database) { try SiteSetting.settings(of: host, in: $0) }
            } catch SafariBrowserError.safariDataFileNotFound {
                LocalDataOutput.writeStderr("Safari has stored no settings for sites on this Mac: \(database.lastPathComponent) does not exist.\n")
                settings = SiteSetting.known.map { SiteSetting(key: $0.key, value: nil) }
            }
        }
        print(json ? try Self.encodeJSON(location, host: host, settings) : Self.text(location, host: host, settings))
    }

    // MARK: - Formatting

    static func text(_ location: DownloadLocation, host: String?, _ settings: [SiteSetting]?) -> String {
        func safe(_ text: String) -> String { LocalDataOutput.sanitizeTextField(text) }
        let place = switch location {
        case .folder(let path): safe(path)
        case .ask: "Safari asks each time, in a panel"
        case .unknown(let reason): "unknown (\(reason))"
        }
        var lines = ["download location: \(place)"]
        if let host, let settings {
            lines.append("site \(safe(host)):")
            lines += settings.map { setting in
                let stored = switch setting.value {
                case nil: "nothing stored under this name, so the general setting of Safari applies"
                case .number(let number): "\(number)"
                case .decimal(let number): "\(number)"
                case .text(let text): safe(text)
                case .null: "null"
                }
                let said = setting.meaning.map { " (\($0))" } ?? (setting.value == nil ? "" : " (meaning not known)")
                return "  \(safe(setting.name)): \(stored)\(said)"
            }
        }
        return lines.joined(separator: "\n")
    }

    static func encodeJSON(_ location: DownloadLocation, host: String?, _ settings: [SiteSetting]?) throws -> String {
        var place: [String: Any] = ["path": NSNull(), "reason": NSNull()]
        switch location {
        case .folder(let path): (place["state"], place["path"]) = ("folder", path)
        case .ask: place["state"] = "ask"
        case .unknown(let reason): (place["state"], place["reason"]) = ("unknown", reason)
        }
        var payload: [String: Any] = ["download_location": place]
        if let host, let settings {
            payload["host"] = host
            payload["site"] = Dictionary(uniqueKeysWithValues: settings.map { setting in
                let value: Any = switch setting.value {
                case .number(let number): number
                case .decimal(let number): number.isFinite ? number : NSNull()
                case .text(let text): text
                case .null, nil: NSNull()
                }
                return (setting.key, ["stored": setting.value != nil, "value": value, "meaning": setting.meaning as Any? ?? NSNull()] as [String: Any])
            })
        }
        return String(decoding: try JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]), as: UTF8.self)
    }
}
