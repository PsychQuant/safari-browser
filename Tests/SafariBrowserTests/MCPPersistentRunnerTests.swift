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
    private func runner(timeout: TimeInterval = mcpStartupBudget, idle: TimeInterval = 30, limit: Int = 2 * 1024 * 1024, cleanup: TimeInterval = 2) -> MCPPersistentRunner {
        var environment = ProcessInfo.processInfo.environment
        environment["SAFARI_BROWSER_TRACE_TIMING"] = "1"
        return MCPPersistentRunner(executable: binary, environment: environment, timeout: timeout, idleTimeout: idle, outputLimit: limit, cleanupTimeout: cleanup)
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
    /// The next call after one that was ended. The runner refuses it while it is still cleaning up, which takes a busy
    /// machine longer than the 2 s it waits; such a call did nothing and is made again (#453).
    private func nextCall(_ runner: MCPPersistentRunner, _ image: String) async -> MCPCommandResult {
        let deadline = ProcessInfo.processInfo.systemUptime + mcpStartupBudget
        while true {
            let result = await runner.run(arguments: ["wait", "0"], input: Data(), expectedImage: image)
            guard result.failure?.contains("pending") == true, result.failure?.contains("not executed") == true,
                  ProcessInfo.processInfo.systemUptime < deadline else { return result }
        }
    }

    private struct Interrupted {
        let runner: MCPPersistentRunner, result: MCPCommandResult, refused: MCPCommandResult
        let refusedAfter: TimeInterval, endedAfter: TimeInterval
    }
    private struct NothingToInterrupt: Error {}
    /// Interrupts a call that its worker is running, and says how another call was refused meanwhile. The refusal alone
    /// shows only that the call was accepted. That it was sent shows in its own failure, which then speaks of side
    /// effects; a call that was ended before that tests something else, and another runner gets more time (#453).
    private func interrupt(_ image: String, by interruption: (MCPPersistentRunner, Task<MCPCommandResult, Never>) async -> Void) async throws -> Interrupted {
        for pause in [50, 500, 5000] {
            let runner = runner()
            _ = try trace(await runner.run(arguments: ["wait", "0"], input: Data(), expectedImage: image))
            let call = Task { await runner.run(arguments: ["wait", "120000"], input: Data(), expectedImage: image) }
            try await Task.sleep(for: .milliseconds(pause))
            let asked = ProcessInfo.processInfo.systemUptime
            let refused = await runner.run(arguments: ["wait", "0"], input: Data(), expectedImage: image)
            let interrupted = ProcessInfo.processInfo.systemUptime
            if refused.failure?.contains("busy") == true { await interruption(runner, call) } else { call.cancel() }
            let result = await call.value
            let ended = ProcessInfo.processInfo.systemUptime
            if refused.failure?.contains("busy") == true, result.failure?.contains("may already have occurred") == true {
                return Interrupted(runner: runner, result: result, refused: refused, refusedAfter: interrupted - asked, endedAfter: ended - interrupted)
            }
            await shutDown(runner)
        }
        throw NothingToInterrupt()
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
        if let pid = pids.first { let gone = await eventuallyExited(Int32(pid)); XCTAssertTrue(gone, "the worker still runs, or the machine was too slow for this test") }
        let after = await runner.run(arguments: ["wait", "0"], input: Data(), expectedImage: image)
        XCTAssertNotNil(after.failure); XCTAssertNil(after.exitCode)
    }

    func testIdleExpiryReapsPairAndNextCallStartsFreshWorker() async throws {
        let runner = runner(idle: 0.05), image = try identity()
        let first = try trace(await runner.run(arguments: ["wait", "0"], input: Data(), expectedImage: image))
        let pid = try XCTUnwrap(first.processID)
        let gone = await eventuallyExited(Int32(pid))
        XCTAssertTrue(gone, "Idle owner must actually retire without another request, or the machine was too slow for this test")
        let next = try trace(await runner.run(arguments: ["wait", "0"], input: Data(), expectedImage: image))
        XCTAssertNotEqual(next.processID, pid)
        await shutDown(runner)
    }

    func testBusyCancellationAndLaterDistinctCall() async throws {
        let image = try identity()
        let call = try await interrupt(image) { _, call in call.cancel() }
        XCTAssertNil(call.refused.exitCode)
        // The call would end by its time limit of 30 s; neither the refusal nor the cancellation waits for that.
        let slow = "waited for the time limit of the call, or the machine was too slow for this test"
        XCTAssertLessThan(call.refusedAfter, 10, slow)
        XCTAssertLessThan(call.endedAfter, 10, slow)
        XCTAssertTrue(call.result.cancelled)
        _ = try trace(await nextCall(call.runner, image))
        await shutDown(call.runner)
    }

    func testTimeoutAndShutdownCancelActiveWorkWithoutReusingIt() async throws {
        let image = try identity()
        // The first call launches the worker, within the time limit that the second one has to exceed.
        let ((before, late, next), _) = await runUntilStarted(timeouts: [0.3, 1, 5, mcpStartupBudget]) { timeout in
            // The longest clean-up that the runner takes: one that is not done in time fails the attempt.
            let runner = runner(timeout: timeout, cleanup: 5)
            func call(_ milliseconds: String) async -> MCPCommandResult { await runner.run(arguments: ["wait", milliseconds], input: Data(), expectedImage: image) }
            let began = ProcessInfo.processInfo.systemUptime
            let before = await call("0")
            let launched = ProcessInfo.processInfo.systemUptime
            let late = before.failure == nil ? await call("120000") : before
            // How late it may be is measured on this machine: the first call launches a worker, which takes longer than
            // ending one.
            let seconds = ProcessInfo.processInfo.systemUptime - launched, room = 3 + 20 * (launched - began)
            if before.failure == nil {
                XCTAssertLessThan(seconds, timeout + room, "the time limit of \(timeout) s came late, or the machine was too slow for this test")
            }
            let next = before.failure == nil ? await nextCall(runner, image) : before
            await shutDown(runner)
            // Without this the time was over before the second call was sent, and no active work was ended.
            let active = late.failure?.contains("may already have occurred") == true
            return ((before, late, next), before.failure == nil && active && next.failure == nil,
                    before.failure ?? (active ? next.failure : late.failure))
        }
        XCTAssertTrue(late.failure?.contains("timed out") == true)
        XCTAssertTrue(late.failure?.contains("may already have occurred") == true, late.failure ?? "no failure")
        XCTAssertNotEqual(try trace(next).processID, try trace(before).processID)

        let ended = try await interrupt(image) { runner, _ in await shutDown(runner) }
        XCTAssertTrue(ended.result.cancelled)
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
