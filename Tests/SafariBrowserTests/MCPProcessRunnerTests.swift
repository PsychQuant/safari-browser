import Foundation
import XCTest
import Darwin
@testable import SafariBrowser

/// How long a run may take whose time is not what its test checks (#442). A passing run does not wait for it.
/// Each test that waits next to a run cancels it when it ends early; it does not wait for the worker to be gone. Should
/// that fail too, the worker of such a test ends by itself after 120 s.
let mcpStartupBudget: TimeInterval = 30

/// For a test whose subject is the timeout: the worker has to have started by then, and on a busy machine an
/// interpreter needs longer than a short timeout leaves it. Such a run says nothing, so it is made again with
/// a longer timeout; the last one counts whatever happened (#442). An attempt that is given up must still have
/// cleaned up after itself, and may not have ended before its timeout: a pending or lost process, and a timeout that is
/// reported early, are failures of the product, not of a busy machine.
func runUntilStarted<Value>(timeouts: [TimeInterval], file: StaticString = #filePath, line: UInt = #line,
                            _ run: (TimeInterval) async throws -> (value: Value, started: Bool, failure: String?)) async rethrows -> (value: Value, timeout: TimeInterval) {
    for timeout in timeouts.dropLast() {
        let began = ProcessInfo.processInfo.systemUptime
        let attempt = try await run(timeout)
        if attempt.started { return (attempt.value, timeout) }
        let seconds = ProcessInfo.processInfo.systemUptime - began
        XCTAssertGreaterThanOrEqual(seconds, 0.8 * timeout, "gave up a \(timeout) s run that ended early: \(attempt.failure ?? "no failure")", file: file, line: line)
        XCTAssertTrue(attempt.failure?.contains("timed out") == true, "gave up a \(timeout) s run that failed otherwise: \(attempt.failure ?? "no failure")", file: file, line: line)
        for unclean in ["pending", "ownership"] {
            XCTAssertFalse(attempt.failure?.contains(unclean) == true, "gave up a \(timeout) s run that did not clean up: \(attempt.failure ?? "")", file: file, line: line)
        }
    }
    return (try await run(timeouts.last!).value, timeouts.last!)
}

/// Whether the process, or with a negative number the process group, is gone within 10 s. The first probe that
/// finds nothing is the answer: the number may be given to another process after it.
func processGoes(_ pid: pid_t) async throws -> Bool {
    let deadline = ProcessInfo.processInfo.systemUptime + 10
    repeat {
        if processIsGone(pid) { return true }
        try await Task.sleep(for: .milliseconds(5))
    } while ProcessInfo.processInfo.systemUptime < deadline
    return false
}

/// Whether the process is gone. One probe answers: the result and its errno belong together.
func processIsGone(_ pid: pid_t) -> Bool {
    let result = kill(pid, 0), reason = errno
    return result == -1 && reason == ESRCH
}

final class MCPProcessRunnerTests: XCTestCase, @unchecked Sendable {
    private func wait(for file: URL) async throws {
        let deadline = ProcessInfo.processInfo.systemUptime + mcpStartupBudget
        while !FileManager.default.fileExists(atPath: file.path), ProcessInfo.processInfo.systemUptime < deadline {
            try await Task.sleep(for: .milliseconds(5))
        }
    }
    private func fixture(timeout: TimeInterval = 2 * mcpStartupBudget, limit: Int = 2 * 1024 * 1024, cleanupTimeout: TimeInterval = 2,
                         lifecycle: MCPProcessRunner.Lifecycle = .init()) -> MCPProcessRunner {
        MCPProcessRunner(executable: URL(fileURLWithPath: "/usr/bin/python3"), workerPrefix: ["-c"], supervisorExecutable: Bundle(for: Self.self).bundleURL.deletingLastPathComponent().appendingPathComponent("safari-browser"), timeout: timeout, outputLimit: limit, cleanupTimeout: cleanupTimeout, lifecycle: lifecycle)
    }

    func testStoppedWorkerWaitsForTimeoutInsteadOfBeingMistakenForExit() async {
        let (result, _) = await runUntilStarted(timeouts: [1, 5, mcpStartupBudget]) { timeout in
            let started = ProcessInfo.processInfo.systemUptime
            let result = await fixture(timeout: timeout).run(
                arguments: ["import os,signal; print('stopped-fixture',flush=True); os.kill(os.getpid(),signal.SIGSTOP)"],
                input: Data(), expectedImage: "test")
            let seconds = ProcessInfo.processInfo.systemUptime - started
            // Here for the attempt that counts; `runUntilStarted` looks at the ones that are given up.
            XCTAssertGreaterThanOrEqual(seconds, 0.8 * timeout, "the \(timeout) s run ended early: \(result.failure ?? "no failure")")
            XCTAssertLessThan(seconds, timeout + mcpStartupBudget, "the timeout took effect late")
            return (result, !result.stdout.isEmpty, result.failure)
        }
        XCTAssertEqual(result.stdout, Data("stopped-fixture\n".utf8))
        XCTAssertTrue(result.failure?.contains("timed out") == true)
    }

    func testStoppedSupervisorRetainsTheLeaderUntilTimeout() async {
        // Deliberately non-cooperative helper fixture: it stops itself before
        // interpreting bootstrap input. The host owns this direct-child leader.
        let python = URL(fileURLWithPath: "/usr/bin/python3")
        let (result, _) = await runUntilStarted(timeouts: [1, 5, mcpStartupBudget]) { timeout in
            let runner = MCPProcessRunner(executable: python, workerPrefix: ["-c"], supervisorExecutable: python, timeout: timeout)
            let started = ProcessInfo.processInfo.systemUptime
            let result = await runner.run(arguments: ["import os,signal; print('stopped-supervisor',flush=True); os.kill(os.getpid(),signal.SIGSTOP)"],
                                          input: Data(), expectedImage: "fixture")
            let seconds = ProcessInfo.processInfo.systemUptime - started
            // Here for the attempt that counts; `runUntilStarted` looks at the ones that are given up.
            XCTAssertGreaterThanOrEqual(seconds, 0.8 * timeout, "the \(timeout) s run ended early: \(result.failure ?? "no failure")")
            XCTAssertLessThan(seconds, timeout + mcpStartupBudget, "the timeout took effect late")
            return (result, !result.stdout.isEmpty, result.failure)
        }
        XCTAssertEqual(result.stdout, Data("stopped-supervisor\n".utf8))
        XCTAssertTrue(result.failure?.contains("timed out") == true)
    }

    func testShutdownCancelsActiveExecutionAndRejectsLaterCalls() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let started = directory.appendingPathComponent("started")
        let runner = fixture()
        let active = Task { await runner.run(arguments: ["import pathlib,sys,time; pathlib.Path(sys.argv[1]).touch(); time.sleep(120)", started.path], input: Data(), expectedImage: "fixture") }
        defer { active.cancel() }
        try await wait(for: started)
        XCTAssertTrue(FileManager.default.fileExists(atPath: started.path))
        let start = ProcessInfo.processInfo.systemUptime
        let cleanup = await runner.shutdown()
        XCTAssertNil(cleanup)
        let result = await active.value
        XCTAssertTrue(result.cancelled)
        XCTAssertLessThan(ProcessInfo.processInfo.systemUptime - start, 10,
                          "The worker sleeps for 120 s and the timeout is \(2 * mcpStartupBudget) s; a shutdown waits for neither")
        let later = await runner.run(arguments: ["print('unexpected')"], input: Data(), expectedImage: "fixture")
        XCTAssertTrue(later.failure?.contains("not executed") == true)
        XCTAssertEqual(later.stdout, Data())
    }

    func testConcurrentExecutionIsRejectedBeforeItsEffect() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let started = directory.appendingPathComponent("started"), release = directory.appendingPathComponent("release"), effect = directory.appendingPathComponent("effect")
        let runner = fixture()
        let active = Task { await runner.run(arguments: ["import pathlib,sys,time; pathlib.Path(sys.argv[1]).touch(); end=time.monotonic()+120\nwhile not pathlib.Path(sys.argv[2]).exists() and time.monotonic()<end: time.sleep(.005)", started.path, release.path], input: Data(), expectedImage: "fixture") }
        defer { active.cancel() }
        try await wait(for: started)
        // Without the first worker the second request says nothing, and could run to its own timeout.
        guard FileManager.default.fileExists(atPath: started.path) else { return XCTFail("The first worker did not start within \(mcpStartupBudget) s") }
        let result = await runner.run(arguments: ["import pathlib,sys; pathlib.Path(sys.argv[1]).touch()", effect.path], input: Data(), expectedImage: "fixture")
        FileManager.default.createFile(atPath: release.path, contents: nil)
        let first = await active.value
        XCTAssertNil(first.failure)
        XCTAssertTrue(result.failure?.contains("not executed") == true)
        XCTAssertFalse(FileManager.default.fileExists(atPath: effect.path))
    }

    func testPendingCleanupPreventsAnotherEffectUntilTheSameOwnerRetires() async throws {
        final class Gate: @unchecked Sendable {
            let lock = NSLock()
            private var blocked = true
            private var firstAsked: TimeInterval?
            func unblock() { lock.withLock { blocked = false } }
            var isBlocked: Bool {
                lock.withLock { firstAsked = firstAsked ?? ProcessInfo.processInfo.systemUptime; return blocked }
            }
            var firstAskedAt: TimeInterval? { lock.withLock { firstAsked } }
        }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let effect = directory.appendingPathComponent("effect")
        let gate = Gate()
        var lifecycle = MCPProcessRunner.Lifecycle()
        // Released, the retirement may take its time: a busy machine needs more than the cleanupTimeout below.
        lifecycle.retire = { gate.isBlocked ? .pending : $0.retire(timeout: 10) }
        let runner = MCPProcessRunner(executable: URL(fileURLWithPath: "/usr/bin/python3"), workerPrefix: ["-c"],
            supervisorExecutable: Bundle(for: Self.self).bundleURL.deletingLastPathComponent().appendingPathComponent("safari-browser"),
            timeout: mcpStartupBudget, cleanupTimeout: 0.05, lifecycle: lifecycle)
        let first = await runner.run(arguments: ["print('first')"], input: Data(), expectedImage: "fixture")
        let ended = ProcessInfo.processInfo.systemUptime
        // The budget is 0.05 s. A runner that does not look at it waits its default of 2 s, and a busy machine may
        // need more than the 0.05 s (#442), so the line is just under the 2 s.
        XCTAssertLessThan(ended - (try XCTUnwrap(gate.firstAskedAt)), 1.9, "Unconfirmed retirement must return within its userspace budget")
        XCTAssertEqual(first.stdout, Data("first\n".utf8))
        XCTAssertTrue(first.failure?.contains("pending") == true)
        let rejected = await runner.run(arguments: ["import pathlib,sys; pathlib.Path(sys.argv[1]).touch()", effect.path], input: Data(), expectedImage: "fixture")
        XCTAssertTrue(rejected.failure?.contains("not executed") == true)
        XCTAssertFalse(FileManager.default.fileExists(atPath: effect.path))
        gate.unblock()
        let recovered = await runner.run(arguments: ["print('recovered')"], input: Data(), expectedImage: "fixture")
        XCTAssertNil(recovered.failure)
        XCTAssertEqual(recovered.stdout, Data("recovered\n".utf8))
        let cleanup = await runner.shutdown(); XCTAssertNil(cleanup)
    }

    func testInheritedDeadlineCannotExtendConfiguredTimeout() async {
        let runner = MCPProcessRunner(executable: URL(fileURLWithPath: "/usr/bin/python3"), workerPrefix: ["-c"],
            supervisorExecutable: Bundle(for: Self.self).bundleURL.deletingLastPathComponent().appendingPathComponent("safari-browser"),
            timeout: 0.15, invocationDeadline: ProcessInfo.processInfo.systemUptime + 30)
        let started = ProcessInfo.processInfo.systemUptime
        let result = await runner.run(arguments: ["import time; time.sleep(30)"], input: Data(), expectedImage: "fixture")
        XCTAssertTrue(result.failure?.contains("timed out") == true)
        XCTAssertLessThan(ProcessInfo.processInfo.systemUptime - started, 10,
                          "An inherited budget may shorten, but never extend, the configured timeout")
    }

    /// Ends a run as the product does, but sends the KILL only when the supervisor has ended by itself. The product gives
    /// the worker 0.15 s, in which a busy machine may not run its handler to the end (#556).
    private final class KillAfterTheSupervisorEnded: @unchecked Sendable {
        private let lock = NSLock()
        private var asked: TimeInterval?
        func retire(_ child: MCPChildReservation) -> MCPChildReservation.Retirement {
            let now = ProcessInfo.processInfo.systemUptime
            let first = lock.withLock { () -> TimeInterval in asked = asked ?? now; return asked! }
            // The first call sends the TERM. After 3 s the product has its way, so that the run ends within `cleanupTimeout`.
            if first < now, now - first < 3, (try? child.observe()) == .running { return .pending }
            return child.retire(timeout: 0)
        }
    }

    /// One run of a worker that ends 0.1 s after TERM, by that signal, and what it wrote about that.
    private func runWithASlowEnd(timeout: TimeInterval, in directory: URL, lifecycle: MCPProcessRunner.Lifecycle) async -> (result: MCPCommandResult, said: String?) {
        let marker = directory.appendingPathComponent(UUID().uuidString)
        let script = """
        import os,signal,sys,time,pathlib
        def finish(sig,frame):
            pathlib.Path(sys.argv[1]).write_text('received')
            # A coalesced sleep can consume the whole 150 ms TERM grace.
            # Do 100 ms of work on the monotonic clock in this fixture only.
            until = time.monotonic() + .1
            while time.monotonic() < until:
                pass
            pathlib.Path(sys.argv[1]).write_text('completed')
            signal.signal(signal.SIGTERM,signal.SIG_DFL)
            os.kill(os.getpid(),signal.SIGTERM)
        signal.signal(signal.SIGTERM,finish)
        print('ready',flush=True)
        time.sleep(60)
        """
        let result = await fixture(timeout: timeout, cleanupTimeout: 5, lifecycle: lifecycle)
            .run(arguments: [script, marker.path], input: Data(), expectedImage: "fixture")
        return (result, try? String(contentsOf: marker, encoding: .utf8))
    }

    /// Whenever the worker came to its end, its status is there. A run whose worker did not start, or was not run to its
    /// end in 3 s, says nothing. A run without the status counts, so a status that gets lost now and then is found. The
    /// supervisor gets the time it needs here; that it is quick enough is the matter of the next test.
    func testTimeoutReportsTheSignalStatusOfTheActualWorker() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        for number in 1...4 {
            let (run, _) = await runUntilStarted(timeouts: [0.4, 1, 5, mcpStartupBudget]) { timeout in
                let end = KillAfterTheSupervisorEnded()
                let run = await runWithASlowEnd(timeout: timeout, in: directory, lifecycle: .init(retire: { end.retire($0) }))
                return (run, !run.result.stdout.isEmpty && run.said == "completed", run.result.failure)
            }
            XCTAssertEqual(run.result.stdout, Data("ready\n".utf8))
            XCTAssertTrue(run.result.failure?.contains("timed out") == true)
            XCTAssertEqual(run.said, "completed", "run \(number)")
            XCTAssertEqual(run.result.exitCode, 143, "Report the actual CLI signal status, not a missing helper record (run \(number))")
        }
    }

    /// With the KILL of the product, and a worker that needs 0.1 s of its 0.15 s after the TERM: the supervisor has yet to
    /// write its status down then, and may take longer than what is left (#559). A busy machine can keep the worker from
    /// ending in time, so one run of ten is enough here. This finds a supervisor that is always too slow. That it may take
    /// longer than the 0.15 s at all is `testASupervisorThatIsAloneMayFinish`: a fast one can be in time here without that.
    func testTheStatusOfAWorkerThatEndedInTimeGetsThrough() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        var codes: [String] = []
        repeat {
            let (run, _) = await runUntilStarted(timeouts: [0.4, 1, 5, mcpStartupBudget]) { timeout in
                let attempt = await runWithASlowEnd(timeout: timeout, in: directory, lifecycle: .init())
                return (attempt, !attempt.result.stdout.isEmpty, attempt.result.failure)
            }
            let result = run.result
            XCTAssertEqual(result.stdout, Data("ready\n".utf8))
            XCTAssertTrue(result.failure?.contains("timed out") == true)
            codes.append(result.exitCode.map { "\($0)" } ?? "none (\(run.said ?? "no marker"))")
        } while codes.last != "143" && codes.count < 10
        XCTAssertEqual(codes.last, "143", "No run got the status of its worker through: \(codes)")
    }

    /// Writes down when the product began to end a run and when it had sent the first KILL.
    private final class KillClock: @unchecked Sendable {
        private let lock = NSLock()
        private var began: TimeInterval?, killed: TimeInterval?
        var seconds: TimeInterval? { lock.withLock { began.flatMap { began in killed.map { $0 - began } } } }
        func retire(_ child: MCPChildReservation) -> MCPChildReservation.Retirement {
            let now = ProcessInfo.processInfo.systemUptime
            lock.withLock { began = began ?? now }
            let retirement = child.retire(timeout: 0)
            if child.firstKillSent { lock.withLock { killed = killed ?? ProcessInfo.processInfo.systemUptime } }
            return retirement
        }
    }

    /// The worker has 0.15 s to end by itself between the TERM and the KILL. Both times are read around the calls of the
    /// product, so a busy machine can only make the difference larger. Whether the status of a worker gets through is the
    /// matter of the two tests above.
    func testTimeoutPreservesActualWorkerTermGrace() async throws {
        let script = "import signal,time; signal.signal(signal.SIGTERM,signal.SIG_IGN); print('ready',flush=True); time.sleep(60)"
        let (run, _) = await runUntilStarted(timeouts: [0.4, 1, 5, mcpStartupBudget]) { timeout in
            let clock = KillClock()
            let result = await fixture(timeout: timeout, cleanupTimeout: 5, lifecycle: .init(retire: { clock.retire($0) }))
                .run(arguments: [script], input: Data(), expectedImage: "fixture")
            return ((result: result, grace: clock.seconds), !result.stdout.isEmpty, result.failure)
        }
        XCTAssertEqual(run.result.stdout, Data("ready\n".utf8))
        XCTAssertTrue(run.result.failure?.contains("timed out") == true)
        XCTAssertGreaterThanOrEqual(try XCTUnwrap(run.grace, "nothing was killed"), 0.15,
                                    "The real CLI must retain its TERM grace even though a supervisor leads its group")
    }

    func testSeparateStreamsStdinArgumentsAndContext() async {
        let script = "import os,sys; sys.stdout.buffer.write(sys.stdin.buffer.read()); print(repr(sys.argv[1:]),file=sys.stderr); print(os.environ['SAFARI_BROWSER_MCP_DIRECT']+os.environ['SAFARI_BROWSER_MCP_IMAGE_ID'],file=sys.stderr); sys.exit(7)"
        let result = await fixture().run(arguments: [script, "--literal", "a b'\"$()"], input: Data([0, 10, 255]), expectedImage: "IMAGE")
        XCTAssertEqual(result.stdout, Data([0, 10, 255]))
        XCTAssertTrue(String(decoding: result.stderr, as: UTF8.self).contains("--literal"))
        XCTAssertTrue(String(decoding: result.stderr, as: UTF8.self).contains("1IMAGE"))
        XCTAssertEqual(result.exitCode, 7)
        XCTAssertNil(result.failure)
    }

    func testDrainsBothStreamsWhileWritingLargeInput() async {
        let script = "import sys; sys.stdout.buffer.write(b'x'*200000); sys.stdout.flush(); sys.stderr.buffer.write(b'y'*200000); sys.stderr.flush(); print(len(sys.stdin.buffer.read()))"
        let result = await fixture().run(arguments: [script], input: Data(repeating: 97, count: 200000), expectedImage: "test")
        XCTAssertEqual(result.stdout.count, 200007)
        XCTAssertEqual(result.stderr.count, 200000)
        XCTAssertEqual(result.exitCode, 0)
        XCTAssertNil(result.failure)
    }

    func testCaptureLimitStopsWorkerAndMarksIncomplete() async {
        let result = await fixture(limit: 1024).run(arguments: ["import os;\nwhile True: os.write(1,b'x'*4096)"], input: Data(), expectedImage: "test")
        XCTAssertEqual(result.stdout.count, 1024)
        XCTAssertTrue(result.truncated)
        XCTAssertNotNil(result.failure)
    }

    func testTimeoutAndCancellationKillOwnedDescendants() async throws {
        for cancel in [false, true] {
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: directory) }
            let started = directory.appendingPathComponent("started"), group = directory.appendingPathComponent("group")
            // Both processes ignore TERM and outlast every timeout. Each file appears whole. The
            // number of the group is there before the fork, so that a run given up between the two is checked too.
            let script = "import os,time,signal,sys; signal.signal(signal.SIGTERM,signal.SIG_IGN)\ndef put(path,n):\n open(path+'.new','w').write(str(n)); os.rename(path+'.new',path)\nput(sys.argv[2],os.getpgrp()); p=os.fork()\nif p==0:\n time.sleep(120); os._exit(0)\nput(sys.argv[1],p); time.sleep(120)"
            var checked = false
            let (result, _) = try await runUntilStarted(timeouts: cancel ? [2 * mcpStartupBudget] : [0.6, 5, mcpStartupBudget]) { timeout in
                try? FileManager.default.removeItem(at: group)
                checked = false
                let runner = fixture(timeout: timeout)
                let task = Task { await runner.run(arguments: [script, started.path, group.path], input: Data(), expectedImage: "test") }
                defer { task.cancel() }
                if cancel { try await wait(for: started) }
                let cancelledAt = ProcessInfo.processInfo.systemUptime
                if cancel { task.cancel() }
                let result = await task.value
                if cancel {
                    XCTAssertLessThan(ProcessInfo.processInfo.systemUptime - cancelledAt, 10, "a cancellation waits neither for the 120 s of the processes nor for the \(timeout) s timeout")
                }
                if let number = (try? String(contentsOf: group, encoding: .utf8)).flatMap({ pid_t($0) }) {
                    let gone = try await processGoes(-number)
                    XCTAssertTrue(gone, "A process of the group outlived a \(timeout) s run")
                    checked = true
                }
                return (result, FileManager.default.fileExists(atPath: started.path), result.failure)
            }
            XCTAssertTrue(FileManager.default.fileExists(atPath: started.path), "Fixture must actually fork before cleanup is tested")
            XCTAssertEqual(result.cancelled, cancel)
            XCTAssertNotNil(result.failure)
            // The descendant is in the group, so a group that is gone has none left. Its own number is not asked
            // about after that: another process may have it by then.
            XCTAssertTrue(checked, "The group of the run was not looked at")
        }
    }

    func testStderrOverflowAndSignalExitAreErrors() async {
        let limited = await fixture(limit: 512).run(arguments: ["import os; os.write(2,b'x'*513)"], input: Data(), expectedImage: "test")
        XCTAssertEqual(limited.stderr.count, 512)
        XCTAssertTrue(limited.truncated)
        XCTAssertNotNil(limited.failure)
        let signalled = await fixture().run(arguments: ["import os,signal; os.kill(os.getpid(),signal.SIGTERM)"], input: Data(), expectedImage: "test")
        XCTAssertEqual(signalled.exitCode, 143)
        XCTAssertNotNil(signalled.failure)
    }

    func testCompletedWorkerIsReapedAndExactLimitIsComplete() async throws {
        let result = await fixture(limit: 1024).run(arguments: ["import os; print(os.getpid(),flush=True); os.write(2,b'x'*1024)"], input: Data(), expectedImage: "test")
        XCTAssertEqual(result.stderr.count, 1024)
        XCTAssertFalse(result.truncated)
        XCTAssertNil(result.failure)
        let pid = try XCTUnwrap(Int32(String(decoding: result.stdout, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)))
        var status: Int32 = 0
        XCTAssertEqual(waitpid(pid, &status, WNOHANG), -1)
        XCTAssertEqual(errno, ECHILD)
    }

    func testAlreadyCancelledTaskNeverLaunchesWorker() async {
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return await fixture().run(arguments: ["print('executed')"], input: Data(), expectedImage: "test")
        }
        let result = await task.value
        XCTAssertTrue(result.cancelled)
        XCTAssertEqual(result.stdout, Data())
        XCTAssertNil(result.exitCode)
    }

    func testEarlyStdinCloseDoesNotSignalParent() async {
        let result = await fixture().run(arguments: ["import os; os.close(0)"], input: Data(repeating: 1, count: 1000000), expectedImage: "test")
        XCTAssertEqual(result.exitCode, 0)
    }

    func testInvalidInputAndMissingExecutableFailWithoutLaunch() async {
        let oversized = await fixture().run(arguments: ["pass"], input: Data(repeating: 1, count: 4 * 1024 * 1024 + 1), expectedImage: "test")
        XCTAssertNil(oversized.exitCode)
        XCTAssertNotNil(oversized.failure)
        let nul = await fixture().run(arguments: ["pass\0"], input: Data(), expectedImage: "test")
        XCTAssertNil(nul.exitCode)
        XCTAssertNotNil(nul.failure)
        let missing = await MCPProcessRunner(executable: URL(fileURLWithPath: "/no/such/mcp-worker")).run(arguments: [], input: Data(), expectedImage: "test")
        XCTAssertNil(missing.exitCode)
        XCTAssertNotNil(missing.failure)
    }
}
