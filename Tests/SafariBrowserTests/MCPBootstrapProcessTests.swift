import Foundation
import Darwin
import XCTest
@testable import SafariBrowser

final class MCPBootstrapProcessTests: XCTestCase, @unchecked Sendable {
    private var binary: URL { Bundle(for: Self.self).bundleURL.deletingLastPathComponent().appendingPathComponent("safari-browser") }
    /// #380: how long the steps that only wait for a helper to get going may take. In full runs this class
    /// failed twice when they were 1.5 s and the helper's deadline 3 s: a prefix was not sent in time, and both `kill`
    /// calls returned -1; errno was not recorded. A helper that had ended, for instance at its deadline, fits
    /// that; it was not shown. These waits are not what the tests check, and each returns as soon as
    /// its condition holds, so a wide budget does not slow a passing run. The checks that a cancellation, a
    /// cap or a lease EOF ends the helper promptly have `promptBudget` (malformed metadata has the start-up
    /// budget, because that wait includes the start-up), and each checks that the helper's own deadline is still far off, so that a helper ending at its deadline cannot pass
    /// for a prompt exit.
    fileprivate static let startupBudget: TimeInterval = 30
    /// The helper's own deadline, counted from before it is started. It leaves room for the four start-up waits that a
    /// test has at most, and a minute for the launch and the rest. When even that is not enough,
    /// `assertDeadlineAhead` fails with the time of each step.
    fileprivate static let helperDeadline: TimeInterval = 6 * startupBudget
    /// How long a helper that has to end at once may take. What it is told apart from is the deadline, at
    /// least 10 s away (`assertDeadlineAhead`), so this can allow for a busy machine: it was 0.5 s, and 1 s
    /// in one test, and nobody had looked at those under load (#442).
    fileprivate static let promptBudget: TimeInterval = 5
    private final class Harness {
        let child: MCPChildReservation
        let metadata: MCPWorkerFD
        let lease: MCPWorkerFD
        let output: MCPWorkerFD
        let status: MCPWorkerFD
        /// The `systemUptime` at which the helper ends itself if it has not finished.
        let deadline: TimeInterval
        private let launchedAt: TimeInterval
        /// When each step ended, in seconds since the launch began, for failure messages (#380, #442).
        private(set) var steps: [String] = []
        func note(_ step: String) {
            steps.append(String(format: "%@ at %.3f s", step, ProcessInfo.processInfo.systemUptime - launchedAt))
        }
        var trace: String { steps.isEmpty ? "no step ended" : steps.joined(separator: ", ") }
        init(child: MCPChildReservation, metadata: MCPWorkerFD, lease: MCPWorkerFD, output: MCPWorkerFD, status: MCPWorkerFD,
             deadline: TimeInterval, launchedAt: TimeInterval) {
            self.child = child; self.metadata = metadata; self.lease = lease; self.output = output; self.status = status
            self.deadline = deadline; self.launchedAt = launchedAt
            note("launched")
        }
        /// A promptness check means something only while the helper's own deadline is far off (#380).
        func assertDeadlineAhead(file: StaticString = #filePath, line: UInt = #line) {
            let left = deadline - ProcessInfo.processInfo.systemUptime
            XCTAssertGreaterThan(left, 10, "The helper's own deadline is \(left) s away, too close for a prompt exit to mean anything (\(trace))",
                                 file: file, line: line)
        }
        /// Sends `signal` to the helper's group. A failure says why, and when: the reason is read at once (#380, #442).
        @discardableResult func send(signal: Int32, _ name: String, file: StaticString = #filePath, line: UInt = #line) -> Bool {
            let result = kill(-child.pid, signal), reason = errno
            note(result == 0 ? "\(name) sent" : "\(name) failed with errno \(reason)")
            if result != 0 {
                XCTFail("\(name) failed with errno \(reason); the helper was \(String(describing: try? child.observe())) (\(trace))", file: file, line: line)
            }
            return result == 0
        }
        func cleanup() {
            metadata.close(); lease.close()
            guard case .reaped = child.retire(timeout: 2) else { return XCTFail("Owned bootstrap fixture was not reaped") }
        }
        func exited(within seconds: TimeInterval) throws -> Bool {
            let deadline = ProcessInfo.processInfo.systemUptime + seconds
            defer { note("waited for the exit") }
            repeat {
                if try child.observe() == .exited { return true }
                usleep(1_000)
            } while ProcessInfo.processInfo.systemUptime < deadline
            return false
        }
        @discardableResult func send(_ data: Data, within seconds: TimeInterval = MCPBootstrapProcessTests.startupBudget) throws -> Int {
            let deadline = ProcessInfo.processInfo.systemUptime + seconds
            var offset = 0
            defer { note("sent \(offset) of \(data.count) bytes") }
            while offset < data.count, ProcessInfo.processInfo.systemUptime < deadline {
                let count = data.withUnsafeBytes { Darwin.write(metadata.value, $0.baseAddress!.advanced(by: offset), min(16384, data.count - offset)) }
                if count > 0 { offset += count }
                else if count < 0, errno == EPIPE { return offset }
                else if count < 0, errno != EINTR && errno != EAGAIN && errno != EWOULDBLOCK {
                    let reason = errno
                    note("write failed with errno \(reason)"); XCTFail("The write failed with errno \(reason) (\(trace))")
                    throw MCPWorkerLaunchError.descriptors
                }
                else { var item = pollfd(fd: metadata.value, events: Int16(POLLOUT), revents: 0); _ = poll(&item, 1, 5) }
            }
            return offset
        }
    }
    private func launch(marker: URL) throws -> Harness {
        let launchedAt = ProcessInfo.processInfo.systemUptime
        var step = "preparing", since = launchedAt, done = false
        defer {
            if !done {
                let now = ProcessInfo.processInfo.systemUptime
                XCTFail(String(format: "The launch failed while %@, %.3f s into that and %.3f s after it began", step, now - since, now - launchedAt))
            }
        }
        let (metadataRead, metadataWrite) = try MCPWorkerFD.pipePair()
        let (leaseRead, leaseWrite) = try MCPWorkerFD.pipePair()
        let (outputRead, outputWrite) = try MCPWorkerFD.pipePair()
        let (statusRead, statusWrite) = try MCPWorkerFD.pipePair()
        let helperDeadline = ProcessInfo.processInfo.systemUptime + Self.helperDeadline
        let header = try MCPIsolatedBootstrap.context(parent: getpid(), deadline: helperDeadline)
        let written = header.withUnsafeBytes { Darwin.write(metadataWrite.value, $0.baseAddress!, $0.count) }
        guard written == header.count else { throw MCPWorkerLaunchError.descriptors }
        try metadataWrite.nonblocking(); try outputRead.nonblocking(); try statusRead.nonblocking()
        guard fcntl(metadataWrite.value, F_SETNOSIGPIPE, 1) == 0 else { throw MCPWorkerLaunchError.descriptors }
        let null = open("/dev/null", O_RDONLY | O_CLOEXEC)
        guard null >= 0 else { throw MCPWorkerLaunchError.descriptors }
        defer { Darwin.close(null) }
        step = "spawning"; since = ProcessInfo.processInfo.systemUptime
        let child = try MCPWorkerSpawn.child(executable: binary,
            arguments: ["-c", "import pathlib,sys; pathlib.Path(sys.argv[1]).write_text('executed')", marker.path],
            environment: [MCPWorkerContext.directKey: "2", MCPWorkerContext.imageKey: "fixture"],
            descriptors: [0: null, 1: outputWrite.value, 2: outputWrite.value, 3: metadataRead.value,
                          4: leaseRead.value, 5: statusWrite.value], argument0: "/usr/bin/python3", blockTermination: true)
        done = true
        metadataRead.close(); leaseRead.close(); outputWrite.close(); statusWrite.close()
        return Harness(child: child, metadata: metadataWrite, lease: leaseWrite, output: outputRead, status: statusRead,
                       deadline: helperDeadline, launchedAt: launchedAt)
    }
    private func directory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    func testMalformedOrIncompleteEnvironmentNeverStartsActualCLI() throws {
        let directory = try directory(); defer { try? FileManager.default.removeItem(at: directory) }
        let values = ["", "{", "[]", "{\"SAFARI_BROWSER_MCP_DIRECT\":\"2\"}",
                      "{\"SAFARI_BROWSER_MCP_DIRECT\":\"1\",\"SAFARI_BROWSER_MCP_IMAGE_ID\":\"fixture\"}",
                      "{\"SAFARI_BROWSER_MCP_DIRECT\":true,\"SAFARI_BROWSER_MCP_IMAGE_ID\":\"fixture\"}"]
        for (index, value) in values.enumerated() {
            let marker = directory.appendingPathComponent(String(index))
            let fixture = try launch(marker: marker)
            defer { fixture.cleanup() }
            let data = Data(value.utf8)
            XCTAssertEqual(try fixture.send(data), data.count, fixture.trace)
            fixture.metadata.close()
            // The metadata fits the pipe, so this wait includes the helper's start-up.
            XCTAssertTrue(try fixture.exited(within: Self.startupBudget), fixture.trace)
            fixture.assertDeadlineAhead()
            XCTAssertFalse(FileManager.default.fileExists(atPath: marker.path), "Invalid metadata must not execute the target")
            var byte: UInt8 = 0
            XCTAssertEqual(Darwin.read(fixture.status.value, &byte, 1), 0, "No actual worker status exists when startup is rejected")
        }
    }

    func testEnvironmentCapRejectsBeforeEOFOrDeadline() throws {
        let directory = try directory(); defer { try? FileManager.default.removeItem(at: directory) }
        let marker = directory.appendingPathComponent("effect")
        let fixture = try launch(marker: marker); defer { fixture.cleanup() }
        // Keep metadata writer OPEN. Without the cap the helper must still be
        // awaiting more JSON rather than exiting from malformed EOF.
        let expectedLimit = 8 * 1024 * 1024
        let sent = try fixture.send(Data(repeating: 32, count: expectedLimit + 8192))
        XCTAssertGreaterThan(sent, expectedLimit, "\(fixture.trace), of a \(Self.startupBudget) s budget")
        fixture.assertDeadlineAhead()
        XCTAssertTrue(try fixture.exited(within: Self.promptBudget), "Metadata limit must reject without waiting for EOF or the deadline (\(fixture.trace))")
        XCTAssertFalse(FileManager.default.fileExists(atPath: marker.path))
    }

    func testLeaseEOFWhileReadingPartialEnvironmentTerminatesHelper() throws {
        let directory = try directory(); defer { try? FileManager.default.removeItem(at: directory) }
        let marker = directory.appendingPathComponent("effect")
        let fixture = try launch(marker: marker); defer { fixture.cleanup() }
        // More than a pipe buffer must be consumed, proving the helper entered
        // its environment read loop (which comes after arming the lease).
        let partial = Data(repeating: 32, count: 256 * 1024)
        XCTAssertEqual(try fixture.send(partial), partial.count, "\(fixture.trace), of a \(Self.startupBudget) s budget")
        XCTAssertEqual(try fixture.child.observe(), .running, fixture.trace)
        fixture.lease.close() // Metadata stays open, so its EOF cannot end this test.
        fixture.assertDeadlineAhead()
        XCTAssertTrue(try fixture.exited(within: Self.promptBudget), fixture.trace)
        XCTAssertFalse(FileManager.default.fileExists(atPath: marker.path))
    }

    func testLargeParentEnvironmentUsesProductionPumpWithoutTruncation() async {
        let size = 131072
        let runner = MCPProcessRunner(executable: URL(fileURLWithPath: "/usr/bin/python3"),
            environment: ["OWNED_PAYLOAD": String(repeating: "\u{0001}", count: size)], workerPrefix: ["-c"],
            supervisorExecutable: binary, timeout: Self.startupBudget)
        let result = await runner.run(arguments: ["import os; v=os.environ['OWNED_PAYLOAD']; assert all(ord(c)==1 for c in v); print(len(v))"],
                                      input: Data(), expectedImage: "fixture")
        XCTAssertEqual(result.stdout, Data("131072\n".utf8), result.failure ?? "no failure")
        XCTAssertEqual(result.exitCode, 0)
        XCTAssertNil(result.failure)
        let cleanup = await runner.shutdown(); XCTAssertNil(cleanup)
    }

    func testCancellationWhileEnvironmentRemainsOpenRejectsBeforeDeadline() throws {
        let directory = try directory(); defer { try? FileManager.default.removeItem(at: directory) }
        let marker = directory.appendingPathComponent("partial-cancel-effect")
        let fixture = try launch(marker: marker); defer { fixture.cleanup() }
        let prefix = Data(repeating: 32, count: 256 * 1024)
        XCTAssertEqual(try fixture.send(prefix), prefix.count, "\(fixture.trace), of a \(Self.startupBudget) s budget")
        fixture.send(signal: SIGTERM, "SIGTERM")
        // Metadata and lease remain OPEN, and no host retirement/KILL runs
        // before the assertion. Only the read-loop cancellation check can
        // reject promptly; the final spawn gate is unreachable without EOF.
        fixture.assertDeadlineAhead()
        XCTAssertTrue(try fixture.exited(within: Self.promptBudget), "Partial metadata cancellation must not wait for the deadline (\(fixture.trace))")
        XCTAssertFalse(FileManager.default.fileExists(atPath: marker.path))
    }

    func testCancellationAfterCompleteEnvironmentDoesNotStartCLI() throws {
        let directory = try directory(); defer { try? FileManager.default.removeItem(at: directory) }
        let marker = directory.appendingPathComponent("cancelled-effect")
        let fixture = try launch(marker: marker); defer { fixture.cleanup() }
        // A consumed prefix larger than the pipe proves the helper reached the
        // environment loop, after installing its TERM policy and lease monitor.
        let prefix = Data(repeating: 32, count: 256 * 1024)
        let sent = try fixture.send(prefix)
        let state = sent == prefix.count ? "" : "; the helper was \(String(describing: try? fixture.child.observe()))"
        XCTAssertEqual(sent, prefix.count, "\(fixture.trace), of a \(Self.startupBudget) s budget\(state)")
        guard sent == prefix.count else { return }
        // The last prefix write can leave the pipe full. Stop the helper only once the pipe has room again,
        // so that the environment below fits while the helper is stopped (#380).
        var writable = pollfd(fd: fixture.metadata.value, events: Int16(POLLOUT), revents: 0)
        let roomBy = ProcessInfo.processInfo.systemUptime + Self.startupBudget
        while poll(&writable, 1, 10) == 0 || writable.revents & Int16(POLLOUT) == 0 {
            guard writable.revents & Int16(POLLERR | POLLHUP) == 0 else { fixture.note("the pipe closed"); return XCTFail("The helper closed its metadata pipe before the environment (\(fixture.trace))") }
            guard ProcessInfo.processInfo.systemUptime < roomBy else { fixture.note("gave up on the pipe"); return XCTFail("The metadata pipe had no room again within \(Self.startupBudget) s (\(fixture.trace))") }
            writable.revents = 0
        }
        fixture.note("the pipe had room")
        guard fixture.send(signal: SIGSTOP, "SIGSTOP") else { return }
        let deadline = ProcessInfo.processInfo.systemUptime + Self.startupBudget
        var stopped = false
        repeat {
            var info = siginfo_t()
            let result = waitid(P_PID, id_t(fixture.child.pid), &info, WSTOPPED | WNOHANG | WNOWAIT)
            if result == 0, info.si_pid == fixture.child.pid, info.si_code == CLD_STOPPED { stopped = true; break }
            usleep(1_000)
        } while ProcessInfo.processInfo.systemUptime < deadline
        fixture.note("waited for the stop")
        XCTAssertTrue(stopped, "The owned helper must be stopped before completing metadata (\(fixture.trace))")
        guard stopped else { return }
        // The full environment plus EOF is now available before TERM. Stopping
        // only schedules the window; no product test hook changes its behavior.
        let environment = try JSONEncoder().encode([MCPWorkerContext.directKey: "2", MCPWorkerContext.imageKey: "fixture"])
        XCTAssertEqual(try fixture.send(environment), environment.count, fixture.trace)
        fixture.metadata.close()
        XCTAssertFalse(FileManager.default.fileExists(atPath: marker.path))
        fixture.send(signal: SIGTERM, "SIGTERM")
        fixture.send(signal: SIGCONT, "SIGCONT")
        fixture.assertDeadlineAhead()
        XCTAssertTrue(try fixture.exited(within: Self.promptBudget), fixture.trace)
        XCTAssertFalse(FileManager.default.fileExists(atPath: marker.path), "A cancellation delivered before CLI spawn must prevent the owned side effect")
    }

    func testMissingTruncatedOversizedAndInvalidStatusRemainIncomplete() async {
        for record in ["b''", "b'x'*11", "b'x'*13", "b'x'*12"] {
            let python = URL(fileURLWithPath: "/usr/bin/python3")
            let runner = MCPProcessRunner(executable: python, workerPrefix: ["-c"], supervisorExecutable: python, timeout: Self.startupBudget)
            let result = await runner.run(arguments: ["import os\nwhile os.read(3,65536): pass\nos.write(1,b'payload'); os.write(5," + record + ")"],
                                          input: Data(), expectedImage: "fixture")
            XCTAssertEqual(result.stdout, Data("payload".utf8))
            XCTAssertNil(result.exitCode, "A successful helper is not proof of the actual CLI exit status")
            XCTAssertTrue(result.failure?.contains("valid status record") == true)
            XCTAssertEqual(MCPSession.toolResult(result)["isError"], .bool(true))
            let cleanup = await runner.shutdown(); XCTAssertNil(cleanup)
        }
    }
}
