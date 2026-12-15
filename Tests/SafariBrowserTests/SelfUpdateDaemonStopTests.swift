import Darwin
import XCTest

@testable import SafariBrowser

/// #316: `SelfUpdateDaemonsLive.stopper` against daemons in a private socket
/// directory, so the step that sends `daemon.shutdown` and the poll that waits
/// for the daemon to go are both exercised. Dropping the send fails the first
/// test; inverting the poll condition fails the second.
final class SelfUpdateDaemonStopTests: XCTestCase {
    /// A short, private (0700) directory: a socket path must stay under 104
    /// bytes, and the stopper refuses a world-writable directory.
    private func socketDirectory() throws -> String {
        let dir = NSTemporaryDirectory() + "su-" + String(UUID().uuidString.prefix(8))
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: false,
                                                attributes: [.posixPermissions: 0o700])
        return dir
    }

    func testLiveStopperStopsARunningDaemonAndReportsItStopped() async throws {
        let dir = try socketDirectory(); defer { try? FileManager.default.removeItem(atPath: dir) }
        let socket = DaemonClient.socketPath(dir: dir, name: "su"), pid = DaemonClient.pidPath(dir: dir, name: "su")
        let loop = DaemonServeLoop.Server()
        try await loop.start(socketPath: socket, pidPath: pid, idleTimeout: 60)
        XCTAssertEqual(SelfUpdateDaemonsLive.liveNames(in: dir), ["su"], "the daemon is alive before the stop")

        // TMPDIR with a trailing slash, as macOS sets it.
        let report = await SelfUpdateDaemonsLive.stopper(environment: ["TMPDIR": dir + "/"]).stopAll()

        XCTAssertEqual(report, SelfUpdateDaemonReport(directory: dir, results: [SelfUpdateDaemonResult(name: "su", stopped: true)]))
        // The socket goes first and the pid file just after (#178), so wait for both.
        for _ in 0..<50 {
            if !FileManager.default.fileExists(atPath: socket) && !FileManager.default.fileExists(atPath: pid) { break }
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: socket), "the daemon removed its socket")
        XCTAssertFalse(FileManager.default.fileExists(atPath: pid), "the daemon removed its pid file")
        XCTAssertEqual(SelfUpdateDaemonsLive.liveNames(in: dir), [])
        await loop.stop()
    }

    /// A daemon that is alive (socket present, pid file naming a live process)
    /// but never answers: the request times out, the five-second wait runs out,
    /// and the report says it was not stopped.
    func testLiveStopperReportsADaemonThatDoesNotAnswerAsNotStopped() async throws {
        let dir = try socketDirectory(); defer { try? FileManager.default.removeItem(atPath: dir) }
        let socket = DaemonClient.socketPath(dir: dir, name: "stuck"), pid = DaemonClient.pidPath(dir: dir, name: "stuck")
        let listener = try Self.listenWithoutAccepting(at: socket)
        defer { close(listener); unlink(socket) }
        let record = try XCTUnwrap(DaemonPaths.currentPidRecord())
        try DaemonPaths.writePidFile(record: record, at: pid)
        XCTAssertEqual(SelfUpdateDaemonsLive.liveNames(in: dir), ["stuck"], "the fake daemon counts as alive")

        let report = await SelfUpdateDaemonsLive.stopper(environment: ["TMPDIR": dir]).stopAll()

        XCTAssertEqual(report, SelfUpdateDaemonReport(directory: dir, results: [SelfUpdateDaemonResult(name: "stuck", stopped: false)]))
        XCTAssertEqual(SelfUpdateDaemonsLive.liveNames(in: dir), ["stuck"])
    }

    /// A Unix socket that accepts connections into its backlog and never reads
    /// or writes, so a client waits for a handshake that never comes.
    private static func listenWithoutAccepting(at path: String) throws -> Int32 {
        let listener = socket(AF_UNIX, SOCK_STREAM, 0)
        guard listener >= 0 else { throw POSIXError(.EIO) }
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        guard path.utf8.count < MemoryLayout.size(ofValue: address.sun_path) else {
            close(listener); throw POSIXError(.ENAMETOOLONG)
        }
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: Array(path.utf8) + [0]) }
        let rc = withUnsafePointer(to: &address) { p in
            p.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.bind(listener, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard rc == 0, listen(listener, 4) == 0 else { close(listener); throw POSIXError(.EIO) }
        return listener
    }
}
