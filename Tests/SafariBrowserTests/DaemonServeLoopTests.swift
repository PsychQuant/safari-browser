import XCTest
import Foundation
@testable import SafariBrowser

/// Task 6.2 — `DaemonServeLoop.Server` encapsulates the full daemon serve
/// lifecycle (pid file + server + cache + dispatch registration + watchdog
/// + graceful shutdown) so the CLI subcommand bodies can be thin wrappers
/// and the core logic is testable in-process without forking a real process.
final class DaemonServeLoopTests: XCTestCase {

    var socketPath: String!
    var pidPath: String!

    override func setUp() async throws {
        try await super.setUp()
        let suffix = String(UUID().uuidString.prefix(8))
        socketPath = "\(NSTemporaryDirectory())sl-\(suffix).sock"
        pidPath = "\(NSTemporaryDirectory())sl-\(suffix).pid"
    }

    override func tearDown() async throws {
        unlink(socketPath)
        unlink(pidPath)
        try await super.tearDown()
    }

    // MARK: - Lifecycle

    func testStart_writesPidFile() async throws {
        let loop = DaemonServeLoop.Server()
        try await loop.start(
            socketPath: socketPath,
            pidPath: pidPath,
            idleTimeout: 60
        )
        defer { Task { await loop.stop() } }

        XCTAssertTrue(FileManager.default.fileExists(atPath: pidPath))
        // Section 4: pid file is JSON `PidRecord` with (pid, exec, boot)
        // — readPidFile decodes and verifies the recorded pid matches us.
        switch DaemonPaths.readPidFile(at: pidPath) {
        case .ok(let record):
            XCTAssertEqual(record.pid, getpid())
            XCTAssertFalse(record.exec.isEmpty)
        case .stale, .absent:
            XCTFail("pid file should be readable as JSON PidRecord")
        }
    }

    func testStop_removesPidAndSocket() async throws {
        let loop = DaemonServeLoop.Server()
        try await loop.start(
            socketPath: socketPath,
            pidPath: pidPath,
            idleTimeout: 60
        )
        XCTAssertTrue(FileManager.default.fileExists(atPath: pidPath))
        XCTAssertTrue(FileManager.default.fileExists(atPath: socketPath))

        await loop.stop()

        XCTAssertFalse(FileManager.default.fileExists(atPath: pidPath))
        XCTAssertFalse(FileManager.default.fileExists(atPath: socketPath))
    }

    func testStart_twice_isIdempotent() async throws {
        let loop = DaemonServeLoop.Server()
        try await loop.start(
            socketPath: socketPath,
            pidPath: pidPath,
            idleTimeout: 60
        )
        // Second start must be a no-op, not throw.
        try await loop.start(
            socketPath: socketPath,
            pidPath: pidPath,
            idleTimeout: 60
        )
        defer { Task { await loop.stop() } }

        XCTAssertTrue(FileManager.default.fileExists(atPath: socketPath))
    }

    // MARK: - daemon.shutdown method

    func testDaemonShutdown_method_exitsLoop() async throws {
        let loop = DaemonServeLoop.Server()
        try await loop.start(
            socketPath: socketPath,
            pidPath: pidPath,
            idleTimeout: 60
        )

        // Send shutdown request by pointing the raw-socket client at the
        // test socket path directly; the production DaemonClient uses a
        // NAME-based path that doesn't apply here.
        let fd = try TestUnixSocket.connect(path: socketPath)
        try TestUnixSocket.writeLine(
            fd: fd,
            line: #"{"method":"daemon.shutdown","params":{},"requestId":1}"#
        )
        _ = try TestUnixSocket.readLine(fd: fd)
        close(fd)

        // Give the daemon a beat to process shutdown and clean up. Wait for
        // both files: Server.stop() removes the socket inside the underlying
        // server and the pid file only after hopping back to its own actor,
        // so "socket gone" does not imply "pid gone" yet (#178: this assertion
        // failed about 1 run in 10 on main under heavy load).
        for _ in 0..<50 {
            if !FileManager.default.fileExists(atPath: socketPath)
                && !FileManager.default.fileExists(atPath: pidPath) { break }
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: socketPath))
        XCTAssertFalse(FileManager.default.fileExists(atPath: pidPath))
    }

    // MARK: - daemon.status method

    // spectra-scenario: persistent-daemon / Status includes required fields / the number of compiled scripts
    // spectra-scenario: persistent-daemon / Repeated commands do not re-compile AppleScript / a daemon that has just started
    func testDaemonStatusCountsTheCompiledScripts() async throws {
        let loop = DaemonServeLoop.Server()
        try await loop.start(socketPath: socketPath, pidPath: pidPath, idleTimeout: 60)
        defer { Task { await loop.stop() } }
        let fd = try TestUnixSocket.connect(path: socketPath)
        defer { close(fd) }
        func ask(_ request: String) throws -> [String: Any] {
            try TestUnixSocket.writeLine(fd: fd, line: request)
            let answer = try JSONSerialization.jsonObject(with: Data(try TestUnixSocket.readLine(fd: fd).utf8)) as? [String: Any]
            return try XCTUnwrap(answer?["result"] as? [String: Any], "\(answer ?? [:])")
        }
        let status = #"{"method":"daemon.status","params":{},"requestId":1}"#
        let run = { (code: String) in "{\"method\":\"applescript.execute\",\"params\":{\"source\":\"\(code)\"},\"requestId\":2}" }
        XCTAssertEqual(try ask(status)["preCompiledCount"] as? Int, 0, "a daemon that has just started holds no script (#266)")
        for (code, count) in [("return 1", 1), ("return 1", 1), ("return 2", 2)] {
            _ = try ask(run(code))
            XCTAssertEqual(try ask(status)["preCompiledCount"] as? Int, count, code)
        }
    }

    /// A status that counted itself would always say "now".
    // spectra-scenario: persistent-daemon / Status includes required fields / the last request
    func testTheLastRequestIsNotTheStatusItself() async throws {
        let loop = DaemonServeLoop.Server()
        try await loop.start(socketPath: socketPath, pidPath: pidPath, idleTimeout: 60)
        defer { Task { await loop.stop() } }
        let fd = try TestUnixSocket.connect(path: socketPath)
        defer { close(fd) }
        func ask(_ request: String) throws -> [String: Any] {
            try TestUnixSocket.writeLine(fd: fd, line: request)
            let answer = try JSONSerialization.jsonObject(with: Data(try TestUnixSocket.readLine(fd: fd).utf8)) as? [String: Any]
            return try XCTUnwrap(answer?["result"] as? [String: Any], "\(answer ?? [:])")
        }
        let status = #"{"method":"daemon.status","params":{},"requestId":1}"#
        for _ in 0..<2 { XCTAssertTrue(try ask(status)["lastRequestEpoch"] is NSNull, "nothing but its status was asked for") }
        let before = Date().timeIntervalSince1970
        _ = try ask(#"{"method":"applescript.execute","params":{"source":"return 1"},"requestId":2}"#)
        let after = Date().timeIntervalSince1970
        try await Task.sleep(for: .milliseconds(50))
        for _ in 0..<2 {
            let last = try XCTUnwrap(try ask(status)["lastRequestEpoch"] as? Double)
            XCTAssertTrue((before...after).contains(last), "\(last) is not between \(before) and \(after)")
        }
    }

    /// Started again, it has had no request yet.
    func testTheLastRequestOfAnEarlierRunIsNotKept() async throws {
        let loop = DaemonServeLoop.Server()
        func lastRequest(after requests: [String]) async throws -> Any? {
            try await loop.start(socketPath: socketPath, pidPath: pidPath, idleTimeout: 60)
            let fd = try TestUnixSocket.connect(path: socketPath)
            defer { close(fd) }
            var answer: [String: Any]?
            for request in requests + [#"{"method":"daemon.status","params":{},"requestId":1}"#] {
                try TestUnixSocket.writeLine(fd: fd, line: request)
                answer = try JSONSerialization.jsonObject(with: Data(try TestUnixSocket.readLine(fd: fd).utf8)) as? [String: Any]
            }
            await loop.stop()
            return (answer?["result"] as? [String: Any])?["lastRequestEpoch"]
        }
        let first = try await lastRequest(after: [#"{"method":"applescript.execute","params":{"source":"return 1"},"requestId":2}"#])
        XCTAssertTrue(first is Double, "\(first ?? "nil")")
        let second = try await lastRequest(after: [])
        XCTAssertTrue(second is NSNull, "\(second ?? "nil")")
    }

    func testDaemonStatus_method_returnsStats() async throws {
        let loop = DaemonServeLoop.Server()
        try await loop.start(
            socketPath: socketPath,
            pidPath: pidPath,
            idleTimeout: 60
        )
        defer { Task { await loop.stop() } }

        let fd = try TestUnixSocket.connect(path: socketPath)
        defer { close(fd) }
        try TestUnixSocket.writeLine(
            fd: fd,
            line: #"{"method":"daemon.status","params":{},"requestId":1}"#
        )
        let line = try TestUnixSocket.readLine(fd: fd)
        let data = Data(line.utf8)
        let json = try JSONSerialization.jsonObject(with: data, options: []) as? [String: Any]
        let result = try XCTUnwrap(json?["result"] as? [String: Any])
        XCTAssertNotNil(result["pid"], "status should include pid")
        XCTAssertNotNil(result["uptimeSeconds"], "status should include uptime")
        XCTAssertNotNil(result["requestCount"], "status should include request count")
        XCTAssertNotNil(result["preCompiledCount"], "status should include the number of compiled scripts")
        XCTAssertNotNil(result["lastActivityEpoch"], "status should include last activity")
    }

    // MARK: - isDaemonAlive helper

    func testIsDaemonAlive_returnsFalseWhenNothingRunning() {
        let alive = DaemonServeLoop.isDaemonAlive(
            socketPath: socketPath,
            pidPath: pidPath
        )
        XCTAssertFalse(alive)
    }

    func testIsDaemonAlive_returnsTrueWhenLoopRunning() async throws {
        let loop = DaemonServeLoop.Server()
        try await loop.start(
            socketPath: socketPath,
            pidPath: pidPath,
            idleTimeout: 60
        )
        defer { Task { await loop.stop() } }

        let alive = DaemonServeLoop.isDaemonAlive(
            socketPath: socketPath,
            pidPath: pidPath
        )
        XCTAssertTrue(alive)
    }

    func testIsDaemonAlive_stalePidFile_returnsFalse() throws {
        // Write a pid pointing at a definitely-dead process.
        // PID 1 (launchd) is always alive on macOS, so pick something high
        // that's very unlikely to be a real running process.
        try "999999".write(toFile: pidPath, atomically: true, encoding: .utf8)
        // Matching socket file to pass the cheap existence check.
        FileManager.default.createFile(atPath: socketPath, contents: nil)

        let alive = DaemonServeLoop.isDaemonAlive(
            socketPath: socketPath,
            pidPath: pidPath
        )
        XCTAssertFalse(alive)
    }
}
