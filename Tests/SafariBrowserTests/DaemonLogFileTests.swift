import Darwin
import Foundation
import XCTest
@testable import SafariBrowser

final class DaemonLogFileTests: XCTestCase {
    private final class Counter: @unchecked Sendable {
        private let lock = NSLock()
        private var count = 0
        func hit() { lock.withLock { count += 1 } }
        var value: Int { lock.withLock { count } }
    }

    private func directory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("sink205-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        return directory
    }

    func testCapturedWriterKeepsSinkAliveUntilLastOwnerRetires() throws {
        let directory = try directory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("owned.log"), closes = Counter()
        var owner: DaemonLogFile? = try XCTUnwrap(DaemonLogFile(path: url.path, onClose: { closes.hit() }))
        let observed = { [weak owner] in owner }
        var writer: (@Sendable (String) -> Void)? = { [file = owner!] line in file.write(line) }
        owner = nil
        XCTAssertNotNil(observed())
        XCTAssertEqual(closes.value, 0)
        writer?("late-owned-record\n")
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), "late-owned-record\n")
        writer = nil
        XCTAssertNil(observed())
        XCTAssertEqual(closes.value, 1)
    }

    func testNewFileIsPrivateCloseOnExecAndAppendsAcrossOwners() throws {
        let directory = try directory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("owned.log")
        let old = try XCTUnwrap(DaemonLogFile(path: url.path))
        let flags = old.descriptorFlagsForTesting
        XCTAssertGreaterThanOrEqual(flags, 0)
        XCTAssertNotEqual(flags & FD_CLOEXEC, 0)
        let permissions = try XCTUnwrap(FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? NSNumber)
        XCTAssertEqual(permissions.intValue & 0o777, 0o600)
        old.write("old-first\n")
        let replacement = try XCTUnwrap(DaemonLogFile(path: url.path))
        replacement.write("new-record\n")
        old.write("old-late\n")
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), "old-first\nnew-record\nold-late\n")
    }

    private func mode(of url: URL) throws -> Int {
        try XCTUnwrap(FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? NSNumber).intValue & 0o777
    }

    /// A log that others may read, as `daemon start` made it once, is for its owner alone from the next start on, with what
    /// it holds. What the owner may do stays as it is.
    // spectra-scenario: persistent-daemon / The log is for its owner alone / a log that others may read
    func testALogThatIsThereIsForItsOwnerAlone() throws {
        let directory = try directory()
        defer { try? FileManager.default.removeItem(at: directory) }
        for (before, after) in [(0o644, 0o600), (0o666, 0o600), (0o755, 0o700), (0o600, 0o600)] {
            let url = directory.appendingPathComponent("log-\(before)")
            try Data("old\n".utf8).write(to: url)
            try FileManager.default.setAttributes([.posixPermissions: before], ofItemAtPath: url.path)
            try XCTUnwrap(DaemonLogFile(path: url.path)).write("new\n")
            XCTAssertEqual(try mode(of: url), after, String(before, radix: 8))
            XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), "old\nnew\n")
        }
    }

    /// A link at the place of the log: what it leads to can be a file that has nothing to do with the daemon.
    // spectra-scenario: persistent-daemon / The log is for its owner alone / a link
    func testWhatALinkLeadsToKeepsItsModeAndItsAccessList() throws {
        let directory = try directory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let target = directory.appendingPathComponent("target"), link = directory.appendingPathComponent("link")
        try Data("old\n".utf8).write(to: target)
        try FileManager.default.setAttributes([.posixPermissions: 0o664], ofItemAtPath: target.path)
        _ = try run("/bin/chmod", ["+a", "everyone allow read", target.path])
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)
        try XCTUnwrap(DaemonLogFile(path: link.path)).write("new\n")
        XCTAssertEqual(try String(contentsOf: target, encoding: .utf8), "old\nnew\n")
        XCTAssertEqual(try mode(of: target), 0o664)
        XCTAssertTrue(try run("/bin/ls", ["-le", target.path]).contains("everyone allow read"))
        // A link to a file that is not there yet makes it, for its owner alone.
        try FileManager.default.removeItem(at: target)
        try XCTUnwrap(DaemonLogFile(path: link.path)).write("first\n")
        XCTAssertEqual(try mode(of: target), 0o600)
    }

    private func run(_ program: String, _ arguments: [String]) throws -> String {
        let process = Process(), out = Pipe()
        process.executableURL = URL(fileURLWithPath: program); process.arguments = arguments; process.standardOutput = out
        try process.run()
        let text = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        XCTAssertEqual(process.terminationStatus, 0, "\(program) \(arguments)")
        return text
    }

    /// A folder can hand down an access list that lets everyone read what is made in it, whatever its mode is.
    // spectra-scenario: persistent-daemon / The log is for its owner alone / an access list of the folder
    func testAnAccessListOfTheFolderIsNotThatOfTheLog() throws {
        let directory = try directory()
        defer { try? FileManager.default.removeItem(at: directory) }
        _ = try run("/bin/chmod", ["+a", "everyone allow read,file_inherit", directory.path])
        let made = directory.appendingPathComponent("made"), there = directory.appendingPathComponent("there")
        try Data("old\n".utf8).write(to: there)
        XCTAssertTrue(try run("/bin/ls", ["-le", there.path]).contains("allow read"), "the folder hands it down")
        for log in [made, there] {
            try XCTUnwrap(DaemonLogFile(path: log.path)).write("new\n")
            XCTAssertFalse(try run("/bin/ls", ["-le", log.path]).contains("allow"), log.lastPathComponent)
        }
    }

    /// `daemon start` opens the log before the daemon does.
    // spectra-scenario: persistent-daemon / The log is for its owner alone / daemon start
    func testDaemonStartMakesTheLogForItsOwnerAlone() throws {
        let program = Bundle(for: Self.self).bundleURL.deletingLastPathComponent().appendingPathComponent("safari-browser")
        for isThere in [false, true] {
            let folder = URL(fileURLWithPath: "/tmp/sb564-\(UUID().uuidString.prefix(8))")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o755])
            defer { try? FileManager.default.removeItem(at: folder) }
            let log = URL(fileURLWithPath: DaemonClient.logPath(dir: folder.path, name: "l"))
            if isThere {
                try Data("old\n".utf8).write(to: log)
                try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: log.path)
            }
            for action in ["start", "stop"] {
                let process = Process()
                process.executableURL = program
                process.arguments = ["daemon", action, "--name", "l", "--socket-dir", folder.path, "--allow-unsafe-socket-dir"]
                // Should `stop` not reach it, it ends by itself.
                process.environment = ["SAFARI_BROWSER_DAEMON_IDLE_TIMEOUT": "20", "TMPDIR": NSTemporaryDirectory()]
                process.standardOutput = FileHandle.nullDevice; process.standardError = FileHandle.nullDevice
                try process.run(); process.waitUntilExit()
                XCTAssertEqual(try mode(of: log), 0o600, "\(action), a log is there: \(isThere)")
            }
        }
        // A daemon that ends before it opens its log, because something else is at the place of its pid file.
        for isThere in [false, true] {
            let folder = URL(fileURLWithPath: "/tmp/sb564-\(UUID().uuidString.prefix(8))"), log = URL(fileURLWithPath: DaemonClient.logPath(dir: folder.path, name: "l"))
            defer { try? FileManager.default.removeItem(at: folder) }
            try FileManager.default.createDirectory(at: URL(fileURLWithPath: DaemonClient.pidPath(dir: folder.path, name: "l")), withIntermediateDirectories: true)
            // The folder hands an access list down. No daemon takes it off here: `daemon start` does it by itself (#570).
            _ = try run("/bin/chmod", ["+a", "everyone allow read,file_inherit", folder.path])
            if isThere {
                try Data("old\n".utf8).write(to: log)
                try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: log.path)
                XCTAssertTrue(try run("/bin/ls", ["-le", log.path]).contains("allow read"), "the folder hands it down")
            }
            let process = Process()
            process.executableURL = program
            process.arguments = ["daemon", "start", "--name", "l", "--socket-dir", folder.path, "--allow-unsafe-socket-dir"]
            process.environment = ["SAFARI_BROWSER_DAEMON_IDLE_TIMEOUT": "20", "TMPDIR": NSTemporaryDirectory()]
            process.standardOutput = FileHandle.nullDevice; process.standardError = FileHandle.nullDevice
            try process.run(); process.waitUntilExit()
            XCTAssertNotEqual(process.terminationStatus, 0, "no daemon")
            XCTAssertEqual(try mode(of: log), 0o600, "a log is there: \(isThere)")
            XCTAssertEqual(try String(contentsOf: log, encoding: .utf8).hasPrefix("old\n"), isThere)
            XCTAssertFalse(try run("/bin/ls", ["-le", log.path]).contains("allow"), "a log is there: \(isThere)")
        }
    }

    func testLateWriterKeepsOriginalInodeAfterRotation() throws {
        let directory = try directory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("owned.log"), rotated = directory.appendingPathComponent("old.log")
        let old = try XCTUnwrap(DaemonLogFile(path: url.path))
        old.write("old-first\n")
        try FileManager.default.moveItem(at: url, to: rotated)
        let replacement = try XCTUnwrap(DaemonLogFile(path: url.path))
        replacement.write("new-record\n")
        old.write("old-late\n")
        XCTAssertEqual(try String(contentsOf: rotated, encoding: .utf8), "old-first\nold-late\n")
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), "new-record\n")
    }

    func testConcurrentEntriesWithinOneSinkRemainWhole() throws {
        let directory = try directory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("owned.log"), sink = try XCTUnwrap(DaemonLogFile(path: url.path))
        let payload = String(repeating: "台灣", count: 500)
        let entries = try (0..<40).map { index in
            String(decoding: try JSONSerialization.data(withJSONObject: ["index": index, "value": payload]), as: UTF8.self) + "\n"
        }
        DispatchQueue.concurrentPerform(iterations: entries.count) { sink.write(entries[$0]) }
        let rows = try String(contentsOf: url, encoding: .utf8).split(separator: "\n").map {
            try XCTUnwrap(JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any])
        }
        XCTAssertEqual(rows.count, entries.count)
        XCTAssertEqual(Set(rows.compactMap { $0["index"] as? Int }), Set(0..<40))
        XCTAssertTrue(rows.allSatisfy { $0["value"] as? String == payload })
    }

    func testOpenFailureDoesNotCreateAnOwner() throws {
        let directory = try directory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let closes = Counter()
        XCTAssertNil(DaemonLogFile(path: directory.path, onClose: { closes.hit() }))
        XCTAssertEqual(closes.value, 0)
    }
}
