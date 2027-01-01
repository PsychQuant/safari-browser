import ArgumentParser
import Foundation
import SQLite3
import XCTest

@testable import SafariBrowser

/// #303, #388: what Safari stores is shown, and nothing is explained that was not measured.
final class SettingsCommandTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("settings-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try FileManager.default.removeItem(at: directory) }

    private func database(_ rows: String = "") throws -> URL {
        let url = directory.appendingPathComponent(UUID().uuidString + ".db")
        var db: OpaquePointer?
        XCTAssertEqual(sqlite3_open(url.path, &db), SQLITE_OK)
        defer { sqlite3_close(db) }
        // The table as macOS 27.4 has it.
        let table = "CREATE TABLE preference_values (id INTEGER PRIMARY KEY AUTOINCREMENT, domain TEXT NOT NULL, preference TEXT NOT NULL, preference_value NUMERIC, timestamp TEXT, sync_data BLOB, record_name TEXT, UNIQUE(domain, preference));"
        XCTAssertEqual(sqlite3_exec(db, table + rows, nil, nil, nil), SQLITE_OK)
        return url
    }

    private func insert(_ domain: String, _ preference: String, _ value: String) -> String {
        "INSERT INTO preference_values(domain, preference, preference_value) VALUES ('\(domain)', '\(preference)', \(value));"
    }

    // spectra-scenario: safari-settings / Where a download goes / what is said
    func testTheDownloadLocationIsReadOrUnknown() throws {
        let folder = directory.appendingPathComponent("My downloads", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let bookmark = try folder.bookmarkData()
        let path = try XCTUnwrap(URL.resourceValues(forKeys: [.pathKey], fromBookmarkData: bookmark)?.path)
        XCTAssertTrue(path.hasSuffix("/My downloads"), path)
        for (stored, location) in [
            (["AlwaysPromptForDownloadFolder": false, "DownloadLocation": bookmark], .folder(path: path)),
            (["AlwaysPromptForDownloadFolder": true, "DownloadLocation": bookmark], .ask),
            (["AlwaysPromptForDownloadFolder": true], .ask),
            (["DownloadLocation": bookmark], .unknown(reason: "AlwaysPromptForDownloadFolder is not stored")),
            (["AlwaysPromptForDownloadFolder": 1], .unknown(reason: "AlwaysPromptForDownloadFolder is not a Boolean")),
            (["AlwaysPromptForDownloadFolder": "no"], .unknown(reason: "AlwaysPromptForDownloadFolder is not a Boolean")),
            (["AlwaysPromptForDownloadFolder": false], .unknown(reason: "DownloadLocation is not stored as a bookmark")),
            (["AlwaysPromptForDownloadFolder": false, "DownloadLocation": Data("x".utf8)], .unknown(reason: "DownloadLocation has no path that can be read")),
        ] as [([String: Any], DownloadLocation)] {
            XCTAssertEqual(DownloadLocation.read { stored[$0] }, location)
        }

        // Safari follows the folder when it gets another name.
        let renamed = directory.appendingPathComponent("Renamed", isDirectory: true), stored: [String: Any] = ["AlwaysPromptForDownloadFolder": false, "DownloadLocation": bookmark]
        try FileManager.default.moveItem(at: folder, to: renamed)
        guard case .folder(let moved) = DownloadLocation.read({ stored[$0] }) else { return XCTFail("the folder is still there") }
        XCTAssertTrue(moved.hasSuffix("/Renamed"), moved)
        try FileManager.default.removeItem(at: renamed)
        XCTAssertEqual(DownloadLocation.read { stored[$0] }, .unknown(reason: "the folder that was chosen is not there"))
    }

    // spectra-scenario: safari-settings / What is stored for a site / what is shown
    func testTheSettingsOfOneSite() throws {
        let url = try database(
            insert("www.example.test", "PerSitePreferencesDownloads", "0") + insert("www.example.test", "PerSitePreferencesPopUpWindow", "2")
                + insert("www.example.test", "PerSitePreferencesCamera", "1") + insert("www.example.test", "PageZoom", "1.5") + insert("www.example.test", "PerSitePreferencesSound", "NULL") + insert("www.example.test", "PerSitePreferencesOpenApplications", "'zoomus'")
                + insert("example.test", "PerSitePreferencesDownloads", "7") + insert("secret.test", "PerSitePreferencesDownloads", "0"))
        let output = try captured(["--host", "WWW.example.test"], database: url)
        XCTAssertEqual(output, """
            download location: Safari asks each time, in a panel
            site www.example.test:
              downloads: 0 (allow)
              pop-up windows: 2 (meaning not known)
              location: nothing stored under this name, so the general setting of Safari applies
              content blockers: nothing stored under this name, so the general setting of Safari applies
              reader: nothing stored under this name, so the general setting of Safari applies
              open in an app: zoomus (meaning not known)
              PageZoom: 1.5 (meaning not known)
              Camera: 1 (meaning not known)
              Sound: null (meaning not known)

            """)
        XCTAssertTrue(try captured(["--host", "example.test"], database: url).contains("downloads: 7 (meaning not known)"))

        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(captured(["--host", "www.example.test", "--json"], database: url).utf8)) as? [String: Any])
        XCTAssertEqual(json["host"] as? String, "www.example.test")
        XCTAssertEqual((json["download_location"] as? [String: Any])?["state"] as? String, "ask")
        let site = try XCTUnwrap(json["site"] as? [String: [String: Any]])
        XCTAssertEqual(site["Downloads"] as NSDictionary?, ["stored": true, "value": 0, "meaning": "allow"])
        XCTAssertEqual(site["PopUpWindow"] as NSDictionary?, ["stored": true, "value": 2, "meaning": NSNull()])
        XCTAssertEqual(site["Geolocation"] as NSDictionary?, ["stored": false, "value": NSNull(), "meaning": NSNull()])
        XCTAssertEqual(site["PageZoom"]?["value"] as? Double, 1.5)
        XCTAssertEqual(site["Sound"] as NSDictionary?, ["stored": true, "value": NSNull(), "meaning": NSNull()])
        XCTAssertEqual(site.count, 9)
    }

    /// Without a host the database is not opened, so no Full Disk Access is needed, and nothing says which sites are in it.
    // spectra-scenario: safari-settings / What is stored for a site / without a host
    func testWithoutAHostNoSiteIsRead() throws {
        let missing = directory.appendingPathComponent("none.db")
        XCTAssertEqual(try captured([], database: missing), "download location: Safari asks each time, in a panel\n")
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(captured(["--json"], database: missing).utf8)) as? [String: Any])
        XCTAssertEqual(Set(json.keys), ["download_location"])
    }

    /// Safari writes the database with the first setting of a site, so without one nothing is stored.
    // spectra-scenario: safari-settings / What is stored for a site / without the database
    func testWithoutTheDatabaseNothingIsStored() throws {
        let output = try captured(["--host", "example.test"], database: directory.appendingPathComponent("none.db"))
        XCTAssertTrue(output.hasPrefix("download location: Safari asks each time, in a panel\nsite example.test:\n  downloads: nothing stored"), output)
    }

    /// The table tells hosts of other capitals apart. Safari writes them in small letters, and only that one is read.
    func testTheSameHostInOtherCapitalsIsNotMixedIn() throws {
        let url = try database(insert("Example.test", "PerSitePreferencesCamera", "1") + insert("example.test", "PerSitePreferencesCamera", "2"))
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(captured(["--host", "Example.Test", "--json"], database: url).utf8)) as? [String: Any])
        XCTAssertEqual((json["site"] as? [String: [String: Any]])?["Camera"]?["value"] as? Int, 2)
    }

    // spectra-scenario: safari-settings / What is stored for a site / what is no host
    func testOnlyAHostIsTaken() throws {
        for host in ["", "https://example.test", "example.test/a", "example.test:8080", "a b", "me@example.test"] {
            XCTAssertThrowsError(try SettingsShow.parse(["--host", host]), host)
        }
        XCTAssertNoThrow(try SettingsShow.parse(["--host", "localhost"]))
    }

    /// The database is read from a copy in memory, and the file stays as it was.
    func testNothingIsWritten() throws {
        let url = try database(insert("example.test", "PerSitePreferencesDownloads", "0"))
        let before = try Data(contentsOf: url)
        _ = try captured(["--host", "example.test"], database: url)
        XCTAssertEqual(try Data(contentsOf: url), before)
    }

    func testTextOfTheDatabaseDoesNotActOnTheTerminal() {
        let text = SettingsShow.text(.folder(path: "/tmp/a\u{1B}[2J"), host: "x\ny", [SiteSetting(key: "K\u{7}", value: .text("v\u{1B}"))])
        XCTAssertFalse(text.unicodeScalars.contains { $0.value < 32 && $0 != "\n" }, text)
        XCTAssertEqual(text.components(separatedBy: "\n").count, 3, text)
    }

    private func captured(_ arguments: [String], database: URL) throws -> String {
        let command = try SettingsShow.parse(arguments), file = directory.appendingPathComponent(UUID().uuidString)
        FileManager.default.createFile(atPath: file.path, contents: nil)
        let handle = try FileHandle(forWritingTo: file)
        fflush(nil)
        let saved = dup(STDOUT_FILENO)
        dup2(handle.fileDescriptor, STDOUT_FILENO)
        defer { fflush(nil); dup2(saved, STDOUT_FILENO); close(saved) }
        try command.run(location: .ask, database: database)
        fflush(nil)
        return try String(contentsOf: file, encoding: .utf8)
    }
}
