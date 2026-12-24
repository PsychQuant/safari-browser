import Darwin
import XCTest
@testable import SafariBrowser

/// #242: a request whose client is gone starts nothing more. The caller sees an unknown outcome and may run the script
/// again; a daemon that went on with the first one would do its side effects twice.
final class DaemonGoneClientTests: XCTestCase {
    /// Opened once; every wait after that returns at once. It does not notice a cancellation, as a script in Safari.
    private actor Gate {
        private var isOpen = false
        private var waiting: [CheckedContinuation<Void, Never>] = []
        func wait() async { if !isOpen { await withCheckedContinuation { waiting.append($0) } } }
        func open() { isOpen = true; waiting.forEach { $0.resume() }; waiting = [] }
    }

    /// Records the steps; the first one waits for the gate, and then says whether its request was cancelled by then.
    private final class Steps: StepDispatcher, @unchecked Sendable {
        private let lock = NSLock()
        private var _started: [String] = []
        private let gate: Gate, entered: XCTestExpectation
        init(gate: Gate, entered: XCTestExpectation) { self.gate = gate; self.entered = entered }
        var started: [String] { lock.withLock { _started } }
        func dispatch(cmd: String, args: [String], sharedTargetArgs: [String]) async throws -> String {
            let first = lock.withLock { _started.append(args.first ?? cmd); return _started.count == 1 }
            if first { entered.fulfill(); await gate.wait() }
            return ""
        }
    }

    private func withServer(_ body: (DaemonServer.Instance, String) async throws -> Void) async throws {
        let path = "/tmp/gone-\(UUID().uuidString.prefix(8)).sock"
        defer { unlink(path) }
        let server = DaemonServer.Instance()
        try await server.start(socketPath: path)
        do { try await body(server, path) } catch { await server.stop(); throw error }
        await server.stop()
    }

    /// True when it became so within 30 seconds; the limit is for a machine that is busy.
    private func eventually(_ condition: () async -> Bool) async -> Bool {
        for _ in 0..<3000 {
            if await condition() { return true }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return false
    }

    /// Runs three steps, of which the first is still running when `leave` is called with the client's socket.
    private func run(_ leave: (Int32) -> Void, then check: (DaemonServer.Instance, String, Gate, Steps, Finished) async throws -> Void) async throws {
        try await withServer { server, path in
            let gate = Gate(), entered = expectation(description: "the first step runs"), finished = Finished()
            let steps = Steps(gate: gate, entered: entered)
            await server.register("fixture.script") { _ in
                do {
                    let results = try await ScriptInterpreter(dispatcher: steps).run(
                        source: #"[{"cmd":"js","args":["1"]},{"cmd":"js","args":["2"],"onError":"continue"},{"cmd":"js","args":["3"]}]"#,
                        target: try TargetOptions.parse([]))
                    finished.set("\(results.count) results")
                } catch is CancellationError { finished.set("cancelled"); throw CancellationError() }
                return Data("{}".utf8)
            }
            let client = try TestUnixSocket.connect(path: path)
            try TestUnixSocket.writeLine(fd: client, line: #"{"method":"fixture.script","params":{},"requestId":1}"#)
            await fulfillment(of: [entered], timeout: 30)
            leave(client)
            try await check(server, path, gate, steps, finished)
        }
    }

    private final class Finished: @unchecked Sendable {
        private let lock = NSLock(); private var _how: String?
        func set(_ how: String) { lock.withLock { _how = how } }
        var how: String? { lock.withLock { _how } }
    }

    // spectra-scenario: persistent-daemon / The client of a running request is gone / a script of three steps
    // spectra-scenario: script-exec / The client of the request goes away / the client closes during the first of three steps
    // spectra-scenario: script-exec / The client reaches its limit / two of three steps do not run
    func testNoFurtherStepStartsWhenTheClientClosed() async throws {
        try await run({ close($0) }) { server, path, gate, steps, finished in
            let retired = await eventually { await server.snapshotInFlight().isEmpty }
            XCTAssertTrue(retired, "the connection is given up while the step still runs")
            XCTAssertNil(finished.how, "the running step is not interrupted")
            await gate.open()
            let ended = await eventually { finished.how != nil }
            XCTAssertTrue(ended)
            XCTAssertEqual(finished.how, "cancelled")
            XCTAssertEqual(steps.started, ["1"])
            // The daemon goes on with the next client.
            let next = try TestUnixSocket.connect(path: path)
            defer { close(next) }
            try TestUnixSocket.writeLine(fd: next, line: #"{"method":"daemon.status","params":{},"requestId":2}"#)
            XCTAssertTrue(try TestUnixSocket.readLine(fd: next).contains("\"requestId\":2"))
        }
    }

    // spectra-scenario: persistent-daemon / The client of a running request is gone / a client that only stops writing
    func testAClientThatOnlyStopsWritingGetsItsReply() async throws {
        try await run({ shutdown($0, SHUT_WR) }) { server, _, gate, steps, finished in
            try await Task.sleep(for: DaemonServer.Instance.clientCheckInterval * 4)
            let running = await server.snapshotInFlight().count
            XCTAssertEqual(running, 1)
            await gate.open()
            let ended = await eventually { finished.how != nil }
            XCTAssertTrue(ended)
            XCTAssertEqual(finished.how, "3 results")
            XCTAssertEqual(steps.started, ["1", "2", "3"])
        }
    }

    func testAConnectionKnowsWhetherItsClientIsThere() throws {
        for (leave, gone) in [({ (_: Int32) in }, false), ({ _ = Darwin.write($0, "x", 1) }, false), ({ shutdown($0, SHUT_WR) }, false),
                              ({ close($0) }, true)] as [((Int32) -> Void, Bool)] {
            var pair: [Int32] = [-1, -1]
            XCTAssertEqual(socketpair(AF_UNIX, SOCK_STREAM, 0, &pair), 0)
            let connection = try DaemonConnection(adopting: pair[0])
            leave(pair[1])
            XCTAssertEqual(connection.clientIsGone, gone)
            connection.revoke()
            XCTAssertFalse(connection.clientIsGone, "a revoked connection has nothing to ask")
            if !gone { close(pair[1]) }
        }
    }
}
