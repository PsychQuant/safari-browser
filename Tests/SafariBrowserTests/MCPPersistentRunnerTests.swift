import Foundation
import Darwin
import XCTest
@testable import SafariBrowser

final class MCPPersistentRunnerTests: XCTestCase, @unchecked Sendable {
    private var binary: URL {
        Bundle(for: Self.self).bundleURL.deletingLastPathComponent().appendingPathComponent("safari-browser")
    }
    private func identity() throws -> String {
        try MCPExecutableIdentity.readImage(at: binary, architecture: MCPExecutableIdentity.currentArchitecture())
    }
    private func runner(timeout: TimeInterval = mcpStartupBudget, idle: TimeInterval = 30, limit: Int = 2 * 1024 * 1024) -> MCPPersistentRunner {
        var environment = ProcessInfo.processInfo.environment
        environment["SAFARI_BROWSER_TRACE_TIMING"] = "1"
        return MCPPersistentRunner(executable: binary, environment: environment, timeout: timeout, idleTimeout: idle, outputLimit: limit)
    }
    private func trace(_ result: MCPCommandResult) throws -> PerformanceTrace.Summary {
        XCTAssertNil(result.failure)
        XCTAssertEqual(result.exitCode, 0)
        XCTAssertFalse(result.cancelled); XCTAssertFalse(result.truncated)
        let text = String(decoding: result.stderr, as: UTF8.self)
        let line = try XCTUnwrap(text.split(separator: "\n").first { $0.hasPrefix(PerformanceTrace.prefix) })
        return try JSONDecoder().decode(PerformanceTrace.Summary.self, from: Data(line.dropFirst(PerformanceTrace.prefix.count).utf8))
    }
    private func eventuallyExited(_ pid: Int32, timeout: TimeInterval = 10) async -> Bool {
        let deadline = ProcessInfo.processInfo.systemUptime + timeout
        while ProcessInfo.processInfo.systemUptime < deadline {
            var info = proc_bsdinfo()
            let count = proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, Int32(MemoryLayout<proc_bsdinfo>.size))
            if count == 0, errno == ESRCH { return true }
            if count == MemoryLayout<proc_bsdinfo>.size, info.pbi_status == SZOMB { return true }
            try? await Task.sleep(for: .milliseconds(5))
        }
        return false
    }

    /// Each shutdown gives the pair 2 s; a busy machine may need more than one (#453). Only a retirement that is still
    /// pending is asked for again.
    private func shutDown(_ runner: MCPPersistentRunner, line: UInt = #line) async {
        let deadline = ProcessInfo.processInfo.systemUptime + 10
        var failure = await runner.shutdown()
        while failure?.contains("pending") == true, ProcessInfo.processInfo.systemUptime < deadline { failure = await runner.shutdown() }
        XCTAssertNil(failure, line: line)
    }
    /// A call that is running, and how the runner refused another one meanwhile. That it refuses shows that the call has
    /// started: a fixed pause does not, on a busy machine (#453).
    private func activeCall(_ runner: MCPPersistentRunner, _ image: String) async throws -> (call: Task<MCPCommandResult, Never>, refused: MCPCommandResult, seconds: TimeInterval) {
        for pause in [50, 500, 5000] {
            let call = Task { await runner.run(arguments: ["wait", "120000"], input: Data(), expectedImage: image) }
            try await Task.sleep(for: .milliseconds(pause))
            let asked = ProcessInfo.processInfo.systemUptime
            let refused = await runner.run(arguments: ["wait", "0"], input: Data(), expectedImage: image)
            if refused.failure?.contains("busy") == true { return (call, refused, ProcessInfo.processInfo.systemUptime - asked) }
            call.cancel(); _ = await call.value
        }
        struct NotRefused: Error {}
        throw NotRefused()
    }

    func testSequentialCallsReuseActualWorkerAndShutdownCleansIdleProcess() async throws {
        let runner = runner(), image = try identity()
        var pids = Set<Int>(), ids = Set<String>()
        for _ in 0..<5 {
            let result = await runner.run(arguments: ["wait", "0"], input: Data(), expectedImage: image)
            let summary = try trace(result)
            pids.insert(try XCTUnwrap(summary.processID)); ids.insert(summary.requestID)
        }
        XCTAssertEqual(pids.count, 1); XCTAssertEqual(ids.count, 5)
        await shutDown(runner)
        if let pid = pids.first { let gone = await eventuallyExited(Int32(pid)); XCTAssertTrue(gone) }
        let after = await runner.run(arguments: ["wait", "0"], input: Data(), expectedImage: image)
        XCTAssertNotNil(after.failure); XCTAssertNil(after.exitCode)
    }

    func testIdleExpiryReapsPairAndNextCallStartsFreshWorker() async throws {
        let runner = runner(idle: 0.05), image = try identity()
        let first = try trace(await runner.run(arguments: ["wait", "0"], input: Data(), expectedImage: image))
        let pid = try XCTUnwrap(first.processID)
        let gone = await eventuallyExited(Int32(pid))
        XCTAssertTrue(gone, "Idle owner must actually retire without another request")
        let next = try trace(await runner.run(arguments: ["wait", "0"], input: Data(), expectedImage: image))
        XCTAssertNotEqual(next.processID, pid)
        await shutDown(runner)
    }

    func testBusyCancellationAndLaterDistinctCall() async throws {
        let runner = runner(), image = try identity()
        _ = try trace(await runner.run(arguments: ["wait", "0"], input: Data(), expectedImage: image))
        // The active call ends by its time limit of 30 s; neither the refusal nor the cancellation waits for that.
        let (active, busy, seconds) = try await activeCall(runner, image)
        XCTAssertNil(busy.exitCode)
        XCTAssertLessThan(seconds, 10)
        let cancelStart = ProcessInfo.processInfo.systemUptime
        active.cancel()
        let cancelled = await active.value
        XCTAssertLessThan(ProcessInfo.processInfo.systemUptime - cancelStart, 10)
        XCTAssertTrue(cancelled.cancelled); XCTAssertNotNil(cancelled.failure)
        _ = try trace(await runner.run(arguments: ["wait", "0"], input: Data(), expectedImage: image))
        await shutDown(runner)
    }

    func testTimeoutAndShutdownCancelActiveWorkWithoutReusingIt() async throws {
        let image = try identity()
        // The first call launches the worker, within the time limit that the second one has to exceed.
        let ((before, late, next), _) = await runUntilStarted(timeouts: [0.3, 1, 5, mcpStartupBudget]) { timeout in
            let runner = runner(timeout: timeout)
            func call(_ milliseconds: String) async -> MCPCommandResult { await runner.run(arguments: ["wait", milliseconds], input: Data(), expectedImage: image) }
            let before = await call("0")
            let late = before.failure == nil ? await call("120000") : before
            let next = before.failure == nil ? await call("0") : before
            await shutDown(runner)
            return ((before, late, next), before.failure == nil && next.failure == nil, before.failure ?? next.failure)
        }
        XCTAssertTrue(late.failure?.contains("timed out") == true)
        XCTAssertNotEqual(try trace(next).processID, try trace(before).processID)

        let runner = runner()
        _ = try trace(await runner.run(arguments: ["wait", "0"], input: Data(), expectedImage: image))
        let (active, _, _) = try await activeCall(runner, image)
        await shutDown(runner)
        let result = await active.value
        XCTAssertNotNil(result.failure)
        XCTAssertTrue(result.cancelled)
    }

    /// A machine that pauses between two calls for longer than the idle time lets the worker retire, rightly. A longer
    /// idle time is tried then; a runner whose old deadline ends a later call fails with each of them.
    func testOldIdleDeadlineCannotRetireAnActiveOrFollowingCall() async throws {
        let image = try identity()
        var workers: [[Int?]] = []
        for idle in [0.2, 1, 5] {
            let runner = runner(idle: idle)
            workers = []
            for _ in 0..<3 {
                var calls: [Int?] = []
                for milliseconds in [0, Int(idle * 1500), 0] {
                    calls.append(try trace(await runner.run(arguments: ["wait", "\(milliseconds)"], input: Data(), expectedImage: image)).processID)
                }
                workers.append(calls)
            }
            await shutDown(runner)
            if workers.allSatisfy({ Set($0).count == 1 }) { break }
        }
        for calls in workers { XCTAssertEqual(Set(calls).count, 1, "\(workers)") }
    }

    func testInvalidInputAndPrecancelNeverDispatchAndDoNotPoisonWarmPair() async throws {
        let runner = runner(), image = try identity()
        let before = try trace(await runner.run(arguments: ["wait", "0"], input: Data(), expectedImage: image))
        for (args, input) in [(["wait", "0\0"], Data()), (["wait", "0"], Data(repeating: 0, count: 4 * 1024 * 1024 + 1))] {
            let result = await runner.run(arguments: args, input: input, expectedImage: image)
            XCTAssertNil(result.exitCode); XCTAssertTrue(result.failure?.contains("not executed") == true)
        }
        let cancelled = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return await runner.run(arguments: ["wait", "30000"], input: Data(), expectedImage: image)
        }
        let result = await cancelled.value
        XCTAssertTrue(result.cancelled); XCTAssertNil(result.exitCode)
        let after = try trace(await runner.run(arguments: ["wait", "0"], input: Data(), expectedImage: image))
        XCTAssertEqual(before.processID, after.processID)
        await shutDown(runner)
    }
}
