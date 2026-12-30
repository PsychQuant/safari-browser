import ArgumentParser
import XCTest
@testable import SafariBrowser

/// #495: what `daemon status` prints, not only what the daemon answers.
final class DaemonStatusOutputTests: XCTestCase {
    /// The command itself against a daemon in this process.
    // spectra-scenario: persistent-daemon / Status includes required fields / what the command prints
    func testTheCommandPrintsTheTimeOfTheLastRequest() async throws {
        let dir = "/tmp/st-\(UUID().uuidString.prefix(8))"
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(atPath: dir) }
        let socket = DaemonClient.socketPath(dir: dir, name: "work"), loop = DaemonServeLoop.Server()
        try await loop.start(socketPath: socket, pidPath: DaemonClient.pidPath(dir: dir, name: "work"), idleTimeout: 60)
        func status() async throws -> [String] {
            let command = try XCTUnwrap(try DaemonStatusCommand.parseAsRoot(["--name", "work", "--socket-dir", dir]) as? DaemonStatusCommand)
            return try await captured { try await command.run() }.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        }
        do {
            let fresh = try await status()
            XCTAssertEqual(fresh.count, 7, "\(fresh)")
            XCTAssertEqual(fresh[0], "daemon work:")
            XCTAssertEqual(fresh[5], "  last request:       none")
            let client = try TestUnixSocket.connect(path: socket)
            let before = Date(timeIntervalSince1970: Date().timeIntervalSince1970.rounded(.down))
            try TestUnixSocket.writeLine(fd: client, line: #"{"method":"applescript.execute","params":{"source":"return 1"},"requestId":2}"#)
            _ = try TestUnixSocket.readLine(fd: client)
            close(client)
            let line = try await status()[5]
            XCTAssertTrue(line.hasPrefix("  last request:       "), line)
            let time = try XCTUnwrap(ISO8601DateFormatter().date(from: String(line.dropFirst(22))), line)
            XCTAssertTrue((before...Date()).contains(time), line)
        } catch { await loop.stop(); throw error }
        await loop.stop()
    }

    func testTheTimeHasItsOffsetAndAnOlderDaemonIsNotTakenForAnIdleOne() throws {
        let taipei = try XCTUnwrap(TimeZone(identifier: "Asia/Taipei"))
        for (reply, text) in [(["lastRequestEpoch": 1_798_105_390.9], "2026-12-24T17:43:10+08:00"), (["lastRequestEpoch": NSNull()], "none"),
                              (["lastActivityEpoch": 1_798_105_390.0], "not known (the daemon is of an older version)")] as [([String: Any], String)] {
            XCTAssertEqual(DaemonStatusCommand.lastRequest(in: reply, timeZone: taipei), text)
        }
    }

    private func captured(_ body: () async throws -> Void) async throws -> String {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("status-\(UUID().uuidString)")
        FileManager.default.createFile(atPath: file.path, contents: nil)
        defer { try? FileManager.default.removeItem(at: file) }
        let handle = try FileHandle(forWritingTo: file)
        fflush(nil)
        let saved = dup(STDOUT_FILENO)
        dup2(handle.fileDescriptor, STDOUT_FILENO)
        let result: Result<Void, any Error>
        do { result = .success(try await body()) } catch { result = .failure(error) }
        fflush(nil)
        dup2(saved, STDOUT_FILENO)
        close(saved)
        try handle.close()
        try result.get()
        return try String(contentsOf: file, encoding: .utf8)
    }
}
