import Foundation
import Darwin
import XCTest
@testable import SafariBrowser

final class MCPProcessOwnershipTests: XCTestCase, @unchecked Sendable {
    private final class Gate: @unchecked Sendable {
        private let lock = NSLock()
        private var blocked = true
        private var retireCalls = 0
        private var launchCount = 0
        var isBlocked: Bool { lock.withLock { blocked } }
        var calls: Int { lock.withLock { retireCalls } }
        var launches: Int { lock.withLock { launchCount } }
        func release() { lock.withLock { blocked = false } }
        func retired() { lock.withLock { retireCalls += 1 } }
        func launched() { lock.withLock { launchCount += 1 } }
    }
    private var binary: URL { Bundle(for: Self.self).bundleURL.deletingLastPathComponent().appendingPathComponent("safari-browser") }
    private func image() throws -> String { try MCPExecutableIdentity.readImage(at: binary, architecture: MCPExecutableIdentity.currentArchitecture()) }

    /// What the late-joining fixture established (#217). Only `.joined` lets
    /// the product assertions speak; every other phase is a fixture failure,
    /// reported with its own message and the recorded events.
    private enum LateJoinPhase: Equatable {
        /// The pre-started member never reported ready.
        case memberNotReady
        /// No retirement pass left the leader exited but still reserved for the
        /// fixture to observe: the runner failed before a callback ran, the
        /// leader died on its own, or a pass reaped it in the pass that first
        /// sent the KILL. Classified by the evidence of pending cleanup, not by
        /// absence alone: pending cleanup is reported as a product failure.
        case exitNeverObserved
        /// The member answered the join command with an errno.
        case joinFailed(String)
        /// The member did not answer the join command.
        case joinTimedOut
        case joined
    }

    private struct LateJoinEvidence {
        /// How long the runner took, from its own start.
        var seconds: TimeInterval
        var phase: LateJoinPhase
        /// Whether the member was in the leader's group, also when its answer came after the wait for it had ended.
        var joined = false
        var events: [String]
        var result: MCPCommandResult
        var memberExited: Bool
        var observationFailure: String?
        var memberCleanup: MCPChildReservation.Retirement?
        var cleanup: String?
        var callbackFailures: [String]
    }

    /// One run of the late-joining scenario (#217). The member is started and
    /// warmed BEFORE the runner and joins the leader's group on command, so
    /// joining does not wait on interpreter start-up.
    ///
    /// The fixture learns that the first KILL was sent from the product's own
    /// read-only `MCPChildReservation.firstKillSent` (#249). The pass that
    /// sends that KILL began with the leader alive, so it returns `.pending`
    /// and the leader is unreaped. From then until the member has been asked
    /// to join, the callback lets no further product pass run: it returns
    /// `.pending` itself while the leader's exit is not visible yet, and joins
    /// the member once it is. A later product pass therefore cannot see the
    /// exit and reap the leader before the member is in its group.
    ///
    /// Before #249 the fixture inferred the KILL from its own clock, with a
    /// hand-copied 150 ms, and a second check before each pass covered what
    /// the clock missed. That left a window between the check and `retire`'s
    /// own observation: with the product's grace shortened to 0.10 s or less a
    /// reviewer measured 2 to 4 misses in 150 runs, reported as a `Fixture:`
    /// failure. The fixture no longer copies the grace.
    ///
    /// The property this test cannot observe from outside, that one retirement
    /// pass kills a late member before it releases the leader, is not
    /// asserted here. The step-driven `MCPWorkerSupervisorTests`
    /// `testRetirementKillsAnOwnedMemberThatJoinsAfterTheFirstKill` covers the
    /// staging deterministically: no runner callback, no fixture race.
    ///
    /// What this proves from outside: the member joined the leader's group
    /// while the leader was reserved (a reaped leader leaves no group, and
    /// `setpgid` fails), the member died by SIGKILL, and retirement completed.
    /// Whether one retirement pass kills the member before or after it reaps
    /// the leader is not observable from outside that single call: the
    /// correct order kills and reaps in the same pass once the group is
    /// quiet.
    private func runLateJoinScenario(timeout: TimeInterval) async throws -> LateJoinEvidence {
        final class Fixture: @unchecked Sendable {
            let lock = NSLock()
            var commandFD: Int32 = -1
            var firstPass: TimeInterval?
            var joinRequested = false
            var heldForExit = false
            var phase: LateJoinPhase?
            var events: [String] = []
            var failures: [String] = []
            func note(_ event: String) { lock.withLock { events.append(event) } }
            func closeCommand() { lock.withLock { if commandFD >= 0 { close(commandFD); commandFD = -1 } } }
        }
        let fixture = Fixture()
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let status = directory.appendingPathComponent("status")
        var command: [Int32] = [-1, -1]
        XCTAssertEqual(pipe(&command), 0)
        // A member that died after reporting ready must surface as EPIPE, not
        // as a SIGPIPE that kills the test process.
        _ = fcntl(command[1], F_SETNOSIGPIPE, 1)
        fixture.commandFD = command[1]
        defer { fixture.closeCommand() }
        let script = """
            import os,signal,sys
            signal.signal(signal.SIGTERM,signal.SIG_IGN)
            out=open(sys.argv[1],'w'); out.write('ready\\n'); out.flush()
            line=sys.stdin.readline()
            try:
                os.setpgid(0,int(line)); out.write('joined:%d\\n'%os.getpgrp())
            except OSError as e:
                out.write('failed:%d\\n'%e.errno)
            out.flush(); signal.pause()
            """
        let member: MCPChildReservation
        do {
            defer { close(command[0]) }
            member = try MCPWorkerSpawn.child(executable: URL(fileURLWithPath: "/usr/bin/python3"),
                arguments: ["-c", script, status.path], environment: [:], descriptors: [0: command[0]], group: .inherit)
        }
        @Sendable func statusLine(_ prefix: String) -> String? {
            // Complete lines only: a torn last line is not an answer yet.
            guard let text = try? String(contentsOf: status, encoding: .utf8) else { return nil }
            return text.split(separator: "\n", omittingEmptySubsequences: false).dropLast()
                .map(String.init).first { $0.hasPrefix(prefix) }
        }
        // Readiness is established outside the product's retirement window, so
        // this bound is only a failure ceiling, never the pass condition.
        let launchedAt = ProcessInfo.processInfo.systemUptime
        let readyDeadline = launchedAt + mcpStartupBudget
        while statusLine("ready") == nil && ProcessInfo.processInfo.systemUptime < readyDeadline { usleep(2_000) }
        guard statusLine("ready") != nil else {
            let waited = String(format: "the member had %.1f s to become ready", ProcessInfo.processInfo.systemUptime - launchedAt)
            return LateJoinEvidence(seconds: 0, phase: .memberNotReady, events: [waited], result: MCPCommandResult(), memberExited: false,
                                    memberCleanup: member.retire(), callbackFailures: [])
        }
        /// Ask the member to join the leader's group and wait for its answer.
        /// Runs inside the retirement callback, so both waits are bounded.
        @Sendable func join(_ leader: MCPChildReservation) {
            let line = Array("\(leader.pid)\n".utf8)
            // errno is read inside the lock, immediately after `write`.
            let refusal: String? = fixture.lock.withLock {
                fixture.joinRequested = true
                guard fixture.commandFD >= 0 else { return "command pipe already closed" }
                let count = write(fixture.commandFD, line, line.count)
                if count == line.count { return nil }
                return count < 0 ? "command write errno \(errno)" : "short command write (\(count) of \(line.count))"
            }
            let phase: LateJoinPhase
            if let refusal {
                phase = .joinFailed(refusal)
            } else {
                let deadline = ProcessInfo.processInfo.systemUptime + 3
                var answer: LateJoinPhase?
                while answer == nil && ProcessInfo.processInfo.systemUptime < deadline {
                    if let joined = statusLine("joined:") {
                        answer = joined == "joined:\(leader.pid)" ? .joined : .joinFailed("joined \(joined)")
                    } else if let failed = statusLine("failed:") {
                        answer = .joinFailed(failed)
                    } else { usleep(1_000) }
                }
                phase = answer ?? .joinTimedOut
            }
            fixture.note("member \(phase)")
            fixture.lock.withLock { fixture.phase = phase }
        }
        var lifecycle = MCPProcessRunner.Lifecycle()
        lifecycle.retire = { leader in
            let requested = fixture.lock.withLock { fixture.joinRequested }
            // True only after a product pass sent the KILL: a leader that died
            // before any signal was not killed by the product, and joining it
            // would blur a fixture premise into a product assertion.
            if !requested, leader.firstKillSent {
                do {
                    guard try leader.observe() == .exited else {
                        // The KILL is on its way. No product pass runs until its
                        // effect is visible and the member has been asked to join.
                        let alreadyNoted = fixture.lock.withLock { () -> Bool in
                            let noted = fixture.heldForExit
                            fixture.heldForExit = true
                            return noted
                        }
                        if !alreadyNoted { fixture.note("first KILL sent, waiting for the leader's exit") }
                        return .pending
                    }
                    fixture.note("leader exited, still reserved")
                    join(leader)
                } catch { fixture.lock.withLock { fixture.failures.append(String(describing: error)) } }
            }
            let first = fixture.lock.withLock { () -> TimeInterval in
                if fixture.firstPass == nil { fixture.firstPass = ProcessInfo.processInfo.systemUptime }
                return fixture.firstPass!
            }
            let retirement = leader.retire(timeout: 0)
            let after = ProcessInfo.processInfo.systemUptime
            fixture.note(String(format: "%.3f retire → %@, first KILL sent: %@", after - first, String(describing: retirement),
                                String(describing: leader.firstKillSent)))
            return retirement
        }
        let python = URL(fileURLWithPath: "/usr/bin/python3")
        // cleanupTimeout counts from the start of retirement, and the fixture
        // holds the runner's queue while the member answers the join command
        // (up to 3 s); 5 s, the most a runner accepts, leaves room for that. This
        // loosens the time bound this test enforces, so a retirement that takes up to 5 s
        // passes here; the criteria retirement must meet are unchanged (#249
        // added a read-only property to Sources/ and nothing else), and the time
        // bound is held by `testShutdownReportsPendingAndCanFinishTheSameReservationLater`. `timeout` bounds the leader's own
        // interpreter start-up; the caller tries again with more when it was too short.
        let runner = MCPProcessRunner(executable: python, workerPrefix: ["-c"], supervisorExecutable: python,
            timeout: timeout, cleanupTimeout: 5, lifecycle: lifecycle)
        let began = ProcessInfo.processInfo.systemUptime
        let result = await runner.run(arguments: ["import os,signal; signal.signal(signal.SIGTERM,signal.SIG_IGN); print('started',flush=True); os.kill(os.getpid(),signal.SIGSTOP)"],
                                      input: Data(), expectedImage: "fixture")
        let seconds = ProcessInfo.processInfo.systemUptime - began
        let phase = fixture.lock.withLock { fixture.phase } ?? .exitNeverObserved
        // Darwin can remove the process from group/proc snapshots before the
        // parent's WEXITED observation becomes available. Observe boundedly,
        // before sending any fixture cleanup signal, rather than assuming both
        // kernel views become visible in the same scheduler turn.
        var memberExited = false
        var observationFailure: String?
        // An answer that came after the 3 s still says that the member was in the group: the product had to kill it.
        let leaderAnswer = statusLine("joined:")
        let joined = phase == .joined || (phase == .joinTimedOut && leaderAnswer != nil)
        if joined {
            let observationDeadline = ProcessInfo.processInfo.systemUptime + 0.3
            while ProcessInfo.processInfo.systemUptime < observationDeadline {
                do {
                    if try member.observe() == .exited { memberExited = true; break }
                } catch { observationFailure = String(describing: error); break }
                // Not `try`: a cancelled test must still reach the cleanup below,
                // or the SIGTERM-ignoring member outlives it.
                try? await Task.sleep(for: .milliseconds(5))
            }
        }
        // Member has its own local spawn reservation. Cleanup never uses a PID
        // obtained from ps or a worker reply.
        let memberCleanup = member.retire()
        let cleanup = await runner.shutdown()
        fixture.closeCommand()   // a later pass must not write to a reused descriptor number
        return fixture.lock.withLock {
            LateJoinEvidence(seconds: seconds, phase: phase, joined: joined, events: fixture.events, result: result, memberExited: memberExited,
                             observationFailure: observationFailure, memberCleanup: memberCleanup, cleanup: cleanup,
                             callbackFailures: fixture.failures)
        }
    }

    /// `SAFARI_BROWSER_LATE_JOIN_REPEAT=N` repeats the scenario N times inside
    /// this one process (scripts/stress-late-join.sh). Whether that mode
    /// discriminates depends on the machine: one reviewer saw misses of the
    /// old fixture in it, two other attempts did not.
    func testOneShotRetirementKillsARealLateJoiningMember() async throws {
        let environment = ProcessInfo.processInfo.environment["SAFARI_BROWSER_LATE_JOIN_REPEAT"]
        let repeats = max(1, environment.flatMap { Int($0) } ?? 1)
        for index in 1...repeats {
            let (run, _) = try await runUntilStarted(timeouts: [0.6, 5, mcpStartupBudget]) { timeout in
                let run = try await runLateJoinScenario(timeout: timeout)
                // Without a member there was no run to give up: `checkLateJoin` says so.
                let started = run.phase == .memberNotReady || !run.result.stdout.isEmpty
                if !started { // given up, but it must have cleaned up all the same
                    // Without the time that the member needed to start, which `runUntilStarted` counts as well.
                    XCTAssertGreaterThanOrEqual(run.seconds, 0.8 * timeout, "a \(timeout) s run that was given up ended early")
                    XCTAssertNil(run.cleanup, "a \(timeout) s run that was given up")
                    if case .reaped = run.memberCleanup {} else { XCTFail("a \(timeout) s run that was given up: \(String(describing: run.memberCleanup))") }
                    XCTAssertEqual(run.callbackFailures, [], "a \(timeout) s run that was given up")
                    // The member ends with the runner's cleanup, not with the one this test makes afterwards.
                    if run.joined { XCTAssertTrue(run.memberExited, "a \(timeout) s run that was given up: \(run.observationFailure ?? "the member was left")") }
                }
                return (run, started, run.result.failure)
            }
            checkLateJoin(run, label: repeats > 1 ? "run \(index)/\(repeats): " : "")
        }
    }

    /// The fixture phases speak first; only `.joined` lets the product
    /// assertions speak. Every message carries the runner's and the member's
    /// own cleanup evidence, so a fixture stall is not mistaken for the product.
    private func checkLateJoin(_ run: LateJoinEvidence, label: String) {
        let trace = run.events.joined(separator: "; ")
        let evidence = "runner failure: \(run.result.failure ?? "none"); runner cleanup: \(run.cleanup ?? "none"); "
            + "member cleanup: \(run.memberCleanup.map { String(describing: $0) } ?? "none"); trace: \(trace)"
        XCTAssertEqual(run.callbackFailures, [], "\(label)observe() failed inside retirement: \(trace)")
        switch run.phase {
        case .memberNotReady:
            return XCTFail("\(label)Fixture: the pre-started member never became ready (\(evidence))")
        case .exitNeverObserved:
            // A retirement that never completes is the product's failure, not
            // the fixture's: it never killed the leader it was retiring.
            if run.cleanup != nil || run.result.failure?.contains("pending") == true {
                return XCTFail("\(label)Retirement never killed the leader (\(evidence))")
            }
            // This also reports a product that stopped keeping its reservation in the
            // pass that first sends the KILL; `MCPWorkerSupervisorTests` (the
            // step-driven `…JoinsAfterTheFirstKill`) fails first in that case.
            return XCTFail("\(label)Fixture: no retirement pass left the leader exited but still reserved for the fixture to observe (\(evidence))")
        case .joinFailed(let why):
            return XCTFail("\(label)Fixture: the member could not join the still-reserved group (\(why)): \(evidence)")
        case .joinTimedOut:
            return XCTFail("\(label)Fixture: the member did not answer the join command: \(evidence)")
        case .joined:
            break
        }
        // The leader is the runner's own interpreter and cannot be pre-warmed:
        // one killed before it printed anything is a start-up-time fixture
        // failure, not a product regression.
        if run.result.stdout.isEmpty {
            return XCTFail("\(label)Fixture: the leader was terminated before its interpreter printed 'started' (\(evidence))")
        }
        XCTAssertEqual(run.result.stdout, Data("started\n".utf8), "\(label)leader output")
        XCTAssertTrue(run.result.failure?.contains("timed out") == true, "\(label)runner failure: \(run.result.failure ?? "none")")
        XCTAssertFalse(run.result.failure?.contains("pending") == true, "\(label)retirement left pending: \(trace)")
        XCTAssertNil(run.observationFailure)
        XCTAssertTrue(run.memberExited, "\(label)A late member that joined the reserved group survived the one-shot runner's retirement: \(trace)")
        guard case .reaped(let status)? = run.memberCleanup else { return XCTFail("\(label)Owned fixture member was not reaped") }
        XCTAssertEqual(status & 0x7f, SIGKILL, "\(label)The late member must have been terminated, not completed naturally")
        XCTAssertNil(run.cleanup, "\(label)runner shutdown left cleanup pending")
    }

    func testImageRejectionKeepsIntentionalCaptureDistinctionBetweenModes() async {
        let isolated = MCPProcessRunner(executable: binary, timeout: mcpStartupBudget)
        let persistent = MCPPersistentRunner(executable: binary, timeout: mcpStartupBudget)
        let oneShot = await isolated.run(arguments: ["wait", "0"], input: Data(), expectedImage: "different-catalog-image")
        let warm = await persistent.run(arguments: ["wait", "0"], input: Data(), expectedImage: "different-catalog-image")
        for result in [oneShot, warm] {
            XCTAssertEqual(result.exitCode, 64)
            XCTAssertTrue(String(decoding: result.stderr, as: UTF8.self).contains("executable changed"))
            XCTAssertEqual(MCPSession.toolResult(result)["isError"], .bool(true))
        }
        let isolatedResult = MCPSession.toolResult(oneShot)["structuredContent"]
        let persistentResult = MCPSession.toolResult(warm)["structuredContent"]
        XCTAssertEqual(isolatedResult?["capture_complete"], .bool(true))
        XCTAssertEqual(isolatedResult?["failure"], .null)
        XCTAssertEqual(persistentResult?["capture_complete"], .bool(false))
        XCTAssertTrue(persistentResult?["failure"]?.stringValue?.contains("restart") == true)
        let firstCleanup = await isolated.shutdown(), secondCleanup = await persistent.shutdown()
        XCTAssertNil(firstCleanup); XCTAssertNil(secondCleanup)
    }

    func testLostReservationRemainsTerminalWithoutAnotherLaunchOrRetirement() async throws {
        let gate = Gate()
        var lifecycle = MCPProcessRunner.Lifecycle()
        lifecycle.didLaunch = { _ in gate.launched() }
        lifecycle.retire = { child in
            gate.retired()
            // Deliberately reap only this known direct child after its normal
            // helper exit. The reservation must observe actual ECHILD afterward.
            var status: Int32 = 0
            let reaped = waitpid(child.pid, &status, WNOHANG)
            if reaped == 0 { return .pending }
            return child.retire(timeout: 0)
        }
        let runner = MCPProcessRunner(executable: binary, timeout: mcpStartupBudget, cleanupTimeout: 0.05, lifecycle: lifecycle)
        let first = await runner.run(arguments: ["wait", "0"], input: Data(), expectedImage: try image())
        XCTAssertTrue(first.failure?.contains("ownership was lost") == true)
        let observedCalls = gate.calls
        for _ in 0..<2 {
            let next = await runner.run(arguments: ["--help"], input: Data(), expectedImage: try image())
            XCTAssertTrue(next.failure?.contains("not executed") == true)
            XCTAssertEqual(next.stdout, Data())
        }
        let cleanup = await runner.shutdown()
        XCTAssertTrue(cleanup?.contains("ownership was lost") == true)
        XCTAssertEqual(gate.launches, 1)
        XCTAssertEqual(gate.calls, observedCalls, "Lost authority must never enter the signal/reap path again")
    }

    func testShutdownReportsPendingAndCanFinishTheSameReservationLater() async throws {
        let gate = Gate()
        defer { gate.release() }
        var lifecycle = MCPProcessRunner.Lifecycle()
        lifecycle.retire = { gate.isBlocked ? .pending : $0.retire(timeout: 10) }
        let runner = MCPProcessRunner(executable: binary, timeout: mcpStartupBudget, cleanupTimeout: 0.05, lifecycle: lifecycle)
        let result = await runner.run(arguments: ["wait", "0"], input: Data(), expectedImage: try image())
        XCTAssertTrue(result.failure?.contains("pending") == true)
        let started = ProcessInfo.processInfo.systemUptime
        let pending = await runner.shutdown()
        XCTAssertTrue(pending?.contains("pending") == true)
        // 0.05 s, and just under the 2 s of a runner that does not look at its `cleanupTimeout` (#442).
        XCTAssertLessThan(ProcessInfo.processInfo.systemUptime - started, 1.9, "A shutdown must not wait for a retirement that the gate holds")
        gate.release()
        let cleaned = await runner.shutdown(); XCTAssertNil(cleaned)
        let rejected = await runner.run(arguments: ["--help"], input: Data(), expectedImage: try image())
        XCTAssertTrue(rejected.failure?.contains("not executed") == true)
        XCTAssertEqual(rejected.stdout, Data())
    }

    func testPreselectedPendingOwnerBlocksBothOneShotAndNewPersistentPair() async throws {
        let gate = Gate()
        defer { gate.release() }
        var lifecycle = MCPPersistentRunner.Lifecycle()
        lifecycle.isolated.retire = { gate.isBlocked ? .pending : $0.retire(timeout: 10) }
        lifecycle.didLaunch = { _ in gate.launched() }
        // This test checks who owns a pending one-shot, not how fast a run is. The run budget was 2 s for a
        // spawn with an argument list of about half of ARG_MAX; it is wide now (#268, as #258), and the
        // messages say how long a run took. `cleanupTimeout` is short on purpose, since every run waits it out
        // while the gate holds the retirement; the warm pair at the end has to be read out within it too, so it is
        // not as short as the 0.05 s it was (#442).
        let budget: TimeInterval = 30
        let runner = MCPPersistentRunner(executable: binary, environment: [:], timeout: budget, cleanupTimeout: 0.5, lifecycle: lifecycle)
        let identifier = try image()
        let large = String(repeating: "0", count: sysconf(_SC_ARG_MAX) / 2 + 4096)
        let firstStartedAt = ContinuousClock.now
        let first = await runner.run(arguments: ["wait", large], input: Data(), expectedImage: identifier)
        let firstTook = firstStartedAt.duration(to: .now)
        XCTAssertTrue(first.failure?.contains("pending") == true,
                      "large-argument run took \(firstTook) of a \(budget) s budget; failure: \(first.failure ?? "none")")
        let script = Data("[{\"cmd\":\"wait\",\"args\":[\"0\"]}]".utf8)
        let rejected = await runner.run(arguments: ["exec"], input: script, expectedImage: identifier)
        XCTAssertTrue(rejected.failure?.contains("not executed") == true)
        XCTAssertEqual(rejected.stdout, Data(), "A new normal call must not execute around an old pending one-shot")
        XCTAssertEqual(gate.launches, 0)
        let secondLarge = await runner.run(arguments: ["wait", large], input: Data(), expectedImage: identifier)
        XCTAssertTrue(secondLarge.failure?.contains("not executed") == true)
        gate.release()
        let recoveredStartedAt = ContinuousClock.now
        let recovered = await runner.run(arguments: ["wait", "0"], input: Data(), expectedImage: identifier)
        let recoveredTook = recoveredStartedAt.duration(to: .now)
        XCTAssertNil(recovered.failure, "recovered run took \(recoveredTook) of a \(budget) s budget")
        XCTAssertEqual(gate.launches, 1)
        // Each shutdown gives the warm pair 0.5 s; a busy machine may need more than one (#442). Only a retirement that
        // is still pending is asked for again: a process that was lost stays lost, and another shutdown says so again.
        var cleanup = await runner.shutdown()
        let deadline = ProcessInfo.processInfo.systemUptime + 10
        while cleanup?.contains("pending") == true, ProcessInfo.processInfo.systemUptime < deadline { cleanup = await runner.shutdown() }
        XCTAssertNil(cleanup, "\(ProcessInfo.processInfo.systemUptime - deadline + 10) s after the first shutdown")
    }
}
