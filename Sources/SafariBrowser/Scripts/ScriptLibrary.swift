import Foundation

/// The folders that scripts are kept in (#493). A closed list, in the order in which a name is looked for: the project,
/// then the person. A folder that is named (`--dir`, for the scripts of a plugin) is the only one.
struct ScriptLibrary {
    enum Location: String, CaseIterable { case project, personal = "global", directory }

    struct Entry {
        let name: String, location: Location, file: URL
        var alsoAt: [Location] = []
        var script: NamedScript?
        var problem: String?

        /// The name, the place, the description and the parameters, those that can be left out in brackets.
        var line: String {
            let last = problem.map { "cannot be read: " + $0 }
            let parameters = script?.parameters.map { $0.required ? $0.name : "[\($0.name)]" }.joined(separator: ", ") ?? ""
            return [name, location.rawValue, last ?? script?.description ?? "", parameters].map { TerminalText.escaped($0) }.joined(separator: "\t")
        }
    }

    let workingDirectory: URL, home: URL, directory: String?

    init(workingDirectory: URL = URL(fileURLWithPath: FileManager.default.currentDirectoryPath),
         home: URL = FileManager.default.homeDirectoryForCurrentUser, directory: String? = nil) {
        self.workingDirectory = workingDirectory
        self.home = home
        self.directory = directory
    }

    /// The folder of the project is at the top of the repository, the nearest folder upwards that has a `.git`.
    func folder(_ location: Location) -> URL? {
        switch location {
        case .personal: return home.appendingPathComponent(".config/safari-browser/scripts")
        case .directory: return directory.map { URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath, relativeTo: workingDirectory) }
        case .project:
            var at = workingDirectory.standardizedFileURL
            while !FileManager.default.fileExists(atPath: at.appendingPathComponent(".git").path) {
                guard at.pathComponents.count > 1 else { return nil }
                at.deleteLastPathComponent()
            }
            return at.appendingPathComponent(".safari-browser/scripts")
        }
    }

    private var places: [(location: Location, folder: URL)] {
        (directory == nil ? [.project, .personal] : [.directory]).compactMap { location in folder(location).map { (location, $0) } }
    }

    private static func file(_ name: String, in folder: URL) throws -> URL {
        guard name.range(of: "^[A-Za-z0-9][A-Za-z0-9._-]*$", options: .regularExpression) != nil else {
            throw NamedScript.Problem("'\(TerminalText.escaped(name, limit: 80))' is no name of a script: it is letters, digits, `.`, `_` and `-`, and begins with a letter or a digit")
        }
        return folder.appendingPathComponent(name + ".json")
    }

    /// Whether something is at this path, also a link that leads nowhere. When that cannot be told, it is an error, so that
    /// no script of another place runs instead: a folder that may not be read, a file in the place of a folder, or a link on
    /// the way that leads nowhere, which looks like a folder that is not there.
    private static func isThere(_ url: URL) throws -> Bool {
        var info = stat()
        if lstat(url.path, &info) == 0 { return true }
        let code = errno
        guard code == ENOENT else { throw NamedScript.Problem("\(url.path) cannot be read: \(String(cString: strerror(code)))") }
        let folder = url.deletingLastPathComponent()
        if folder.path != url.path { try refuseALinkToNothing(folder, "the folder") }
        return false
    }

    private static func refuseALinkToNothing(_ url: URL, _ what: String) throws {
        guard try isThere(url), !FileManager.default.fileExists(atPath: url.path) else { return }
        throw NamedScript.Problem("\(what) \(url.path) is a link that leads nowhere")
    }

    func find(_ name: String) throws -> Entry {
        for place in places { try Self.refuseALinkToNothing(place.folder, "the folder") }
        let found = try places.map { ($0.location, try Self.file(name, in: $0.folder)) }.filter { try Self.isThere($0.1) }
        guard let first = found.first else {
            _ = try Self.file(name, in: home)   // also without a place to look in, a name has to be one
            throw NamedScript.Problem("there is no script '\(name)' in " + places.map(\.folder.path).joined(separator: " or in "))
        }
        try Self.refuseALinkToNothing(first.1, "the script '\(name)',")
        return Entry(name: name, location: first.0, file: first.1, alsoAt: found.dropFirst().map(\.0))
    }

    /// Every script of every place. One that cannot be read is in the list, with the reason. A folder that is not there has
    /// none; one that is there and cannot be read is an error, and not an empty list.
    func list() throws -> [Entry] {
        try places.flatMap { place -> [Entry] in
            guard try Self.isThere(place.folder) else { return [] }
            let files: [URL]
            // By its path, and not by its URL: a folder that is a symbolic link cannot be listed by that.
            do { files = try FileManager.default.contentsOfDirectory(atPath: place.folder.path).map { place.folder.appendingPathComponent($0) } } catch {
                throw NamedScript.Problem("the folder \(place.folder.path) cannot be read: \(error.localizedDescription)")
            }
            return files.filter { $0.pathExtension == "json" }.map { ($0.deletingPathExtension().lastPathComponent, $0) }
                .filter { (try? Self.file($0.0, in: place.folder)) != nil }.sorted { $0.0 < $1.0 }.map { name, url in
                    var entry = Entry(name: name, location: place.location, file: url)
                    do { entry.script = try NamedScript(Data(contentsOf: url)) } catch { entry.problem = (error as? LocalizedError)?.errorDescription ?? "\(error)" }
                    return entry
                }
        }
    }

    static func json(_ entries: [Entry]) -> String {
        let rows = entries.map { entry -> [String: Any] in
            var row: [String: Any] = ["name": entry.name, "location": entry.location.rawValue, "path": entry.file.path]
            if let problem = entry.problem { row["problem"] = problem }
            if let text = entry.script?.description { row["description"] = text }
            if let script = entry.script {
                row["params"] = script.parameters.map { parameter -> [String: Any] in
                    var one: [String: Any] = ["name": parameter.name, "required": parameter.required, "secret": parameter.secret]
                    if let text = parameter.description { one["description"] = text }
                    if let pattern = parameter.pattern { one["pattern"] = pattern }
                    return one
                }
            }
            return row
        }
        let data = (try? JSONSerialization.data(withJSONObject: rows, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])) ?? Data("[]".utf8)
        return String(decoding: data, as: UTF8.self)
    }

    /// Saves a script that can be read. The file is complete or not there: it is written beside its place and then renamed.
    func save(_ source: Data, as name: String, to location: Location, force: Bool) throws -> URL {
        _ = try NamedScript(source)
        guard let folder = folder(location) else {
            throw NamedScript.Problem("this folder is in no repository, so there is no project to save to; --to global saves for every project")
        }
        let target = try Self.file(name, in: folder)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let staged = folder.appendingPathComponent(".\(name).\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: staged) }
        try source.write(to: staged)
        guard renamex_np(staged.path, target.path, force ? 0 : UInt32(RENAME_EXCL)) == 0 else {
            let code = errno
            throw NamedScript.Problem(code == EEXIST ? "there is a script '\(name)' already (\(target.path)); --force replaces it"
                                      : "the script could not be saved: \(String(cString: strerror(code)))")
        }
        return target
    }
}
