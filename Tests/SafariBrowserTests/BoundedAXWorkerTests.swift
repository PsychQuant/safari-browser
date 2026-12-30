import Foundation
import XCTest
@testable import SafariBrowser

final class BoundedAXWorkerTests: XCTestCase {
    private final class Counter: @unchecked Sendable {
        private let lock = NSLock()
        private var value = 0
        func increment() { lock.lock(); value += 1; lock.unlock() }
        var count: Int { lock.lock(); defer { lock.unlock() }; return value }
    }

    /// How long to wait for what should happen; each wait ends when it does (#453).
    private let patience: TimeInterval = 30

    /// Has an operation hold the allowance after its caller gave up, until `release` is signalled. The worker rightly
    /// starts nothing when the budget is used up before its thread runs, which happens on a busy machine; the call is
    /// made again then.
    private func occupy(_ worker: BoundedAXWorker, budget: TimeInterval, release: DispatchSemaphore, finished: DispatchSemaphore? = nil, line: UInt = #line) {
        let entered = DispatchSemaphore(value: 0), deadline = Date().addingTimeInterval(patience), patience = patience
        while Date() < deadline {
            let started = Date()
            XCTAssertEqual(worker.run(budget: budget, fallback: "expired") { _ in
                entered.signal()
                _ = release.wait(timeout: .now() + patience)
                finished?.signal()
                return "late"
            }, "expired", line: line)
            XCTAssertLessThan(Date().timeIntervalSince(started), patience / 3, "the caller waited for the operation, or the machine was too slow for this test", line: line)
            while Date() < deadline {
                if entered.wait(timeout: .now() + 0.005) == .success { return }
                if worker.isQuiescent { break }   // skipped: an operation that started does not leave before `release`
            }
        }
        XCTFail("no operation started", line: line)
    }

    /// The answer of an operation that ran in time.
    private func answer<Value: Sendable & Equatable>(_ worker: BoundedAXWorker, budget: TimeInterval, fallback: Value, _ operation: @escaping @Sendable (DispatchTime) -> Value) -> Value {
        let deadline = Date().addingTimeInterval(patience)
        var value = fallback
        while value == fallback, Date() < deadline { value = worker.run(budget: budget, fallback: fallback, operation: operation) }
        return value
    }

    func testQuiescenceStaysFalseUntilTimedOutWorkActuallyReturns() {
        let worker = BoundedAXWorker()
        let release = DispatchSemaphore(value: 0)
        defer { release.signal() }
        XCTAssertTrue(worker.isQuiescent)
        occupy(worker, budget: 0.03, release: release)
        XCTAssertFalse(worker.isQuiescent)
        release.signal()
        assertEventuallyAvailable(worker)
        XCTAssertTrue(worker.isQuiescent)
        worker.withExclusive(fallback: ()) { XCTAssertFalse(worker.isQuiescent) }
        XCTAssertTrue(worker.isQuiescent)
    }

    func testInvalidBudgetsDoNotRunOrAcquireTheAllowance() {
        let worker = BoundedAXWorker()
        let calls = Counter()
        for budget in [0, -1, Double.nan, Double.infinity, -Double.infinity] {
            XCTAssertEqual(worker.run(budget: budget, fallback: "unknown") { _ in
                calls.increment()
                return "unexpected"
            }, "unknown")
        }
        XCTAssertEqual(calls.count, 0)
        XCTAssertEqual(worker.withExclusive(fallback: "busy") { "available" }, "available")
    }

    /// Holds however long the machine pauses: the deadline is the budget after a moment between the call and the
    /// operation.
    private func assertDeadline(of budget: TimeInterval, is seconds: TimeInterval, line: UInt = #line) {
        let worker = BoundedAXWorker(), clock = Clock()
        let deadline = answer(worker, budget: budget, fallback: UInt64(0)) { deadline in
            clock.now = DispatchTime.now().uptimeNanoseconds
            return deadline.uptimeNanoseconds
        }
        XCTAssertGreaterThan(deadline, 0, "the operation never ran in time", line: line)
        let left = (Double(deadline) - Double(clock.now)) / 1_000_000_000
        XCTAssertLessThanOrEqual(left, seconds + 0.000_001, line: line)
        // The other side needs a moment before the call, of the call whose operation ran.
        let patient = Date().addingTimeInterval(patience)
        while Date() < patient {
            let seen = Clock(), started = DispatchTime.now().uptimeNanoseconds
            _ = worker.run(budget: budget, fallback: 0) { seen.now = $0.uptimeNanoseconds; return 1 }
            let deadline = seen.now
            guard deadline != 0 else { continue }
            return XCTAssertGreaterThanOrEqual((Double(deadline) - Double(started)) / 1_000_000_000, seconds - 0.000_001, line: line)
        }
        XCTFail("the operation never ran in time", line: line)
    }
    private final class Clock: @unchecked Sendable {
        private let lock = NSLock()
        private var value: UInt64 = 0
        var now: UInt64 { get { lock.withLock { value } } set { lock.withLock { value = newValue } } }
    }

    func testHugeFiniteBudgetIsCappedWithoutDeadlineOverflow() {
        assertDeadline(of: Double.greatestFiniteMagnitude, is: 0.8)
    }

    func testCallerBudgetReachesOperationAsAnAbsoluteDeadline() {
        assertDeadline(of: 0.04, is: 0.04)
    }

    func testTimeoutKeepsAllowanceAndBusyCallsAreNeverQueued() {
        let worker = BoundedAXWorker()
        let release = DispatchSemaphore(value: 0)
        let finished = DispatchSemaphore(value: 0)
        let calls = Counter()
        defer { release.signal() }
        occupy(worker, budget: 0.02, release: release, finished: finished)
        let busyStarted = Date()
        for _ in 0..<10 {
            XCTAssertEqual(worker.run(budget: 0.8, fallback: "busy") { _ in
                calls.increment()
                return "unexpected"
            }, "busy")
        }
        XCTAssertLessThan(Date().timeIntervalSince(busyStarted), 4,
                          "ten calls that wait for their budget need 8 s; or the machine was too slow for this test")
        XCTAssertEqual(calls.count, 0)
        release.signal()
        XCTAssertEqual(finished.wait(timeout: .now() + patience), .success)
        assertEventuallyAvailable(worker)
        XCTAssertEqual(calls.count, 0, "rejected operations must never run after the old worker ends")
    }

    func testLateValueCannotContaminateANewCallWithDifferentResultType() {
        let worker = BoundedAXWorker()
        let release = DispatchSemaphore(value: 0)
        defer { release.signal() }
        occupy(worker, budget: 0.01, release: release)
        release.signal()
        assertEventuallyAvailable(worker)
        XCTAssertEqual(answer(worker, budget: 0.1, fallback: -1) { _ in 42 }, 42)
    }

    func testBackgroundReadExcludesSynchronousActionEvenAfterTimeout() {
        let worker = BoundedAXWorker()
        let release = DispatchSemaphore(value: 0)
        defer { release.signal() }
        occupy(worker, budget: 0.01, release: release)
        var actionCalled = false
        XCTAssertEqual(worker.withExclusive(fallback: "busy") {
            actionCalled = true
            return "pressed"
        }, "busy")
        XCTAssertFalse(actionCalled)
        release.signal()
        assertEventuallyAvailable(worker)
    }

    func testSynchronousActionExcludesBackgroundReadsAndNestedActions() {
        let worker = BoundedAXWorker()
        let calls = Counter()
        let result = worker.withExclusive(fallback: "busy") {
            XCTAssertEqual(worker.run(budget: 0.8, fallback: "busy") { _ in
                calls.increment()
                return "unexpected"
            }, "busy")
            XCTAssertEqual(worker.withExclusive(fallback: "busy") {
                calls.increment()
                return "unexpected"
            }, "busy")
            return "done"
        }
        XCTAssertEqual(result, "done")
        XCTAssertEqual(calls.count, 0)
        XCTAssertEqual(answer(worker, budget: 0.1, fallback: "busy") { _ in "available" }, "available")
    }

    func testExclusiveOperationStaysOnCallingThreadAndAllowsNonSendableValues() {
        let worker = BoundedAXWorker()
        let thread = Thread.current
        let value = NSMutableString(string: "local node")
        let result = worker.withExclusive(fallback: value) {
            XCTAssertTrue(Thread.current === thread)
            value.append(" retained")
            return value
        }
        XCTAssertTrue(result === value)
        XCTAssertEqual(result as String, "local node retained")
    }

    private struct EmptyProvider: DialogProbeProvider {
        let calls: Counter
        func windows(timeout: Float) throws -> [Int] { calls.increment(); return [] }
        func windowID(_ node: Int, timeout: Float) throws -> Int { node }
        func role(_ node: Int, timeout: Float) throws -> String { "AXWindow" }
        func subrole(_ node: Int, timeout: Float) throws -> String? { nil }
        func children(_ node: Int, timeout: Float) throws -> [Int] { [] }
        func valueIsSettable(_ node: Int, timeout: Float) throws -> Bool? { nil }
        func text(_ node: Int, timeout: Float) throws -> String? { nil }
        func buttonTitle(_ node: Int, timeout: Float) throws -> String? { nil }
        func cancelButton(_ node: Int, timeout: Float) throws -> Int? { nil }
    }

    func testInjectedAllowanceExcludesEntryProbeWithoutConstructingProvider() {
        let worker = BoundedAXWorker()
        let calls = Counter()
        let factories = Counter()
        let probe = BoundedDialogProbe(worker: worker) {
            factories.increment()
            return EmptyProvider(calls: calls)
        }
        let state = worker.withExclusive(fallback: BlockingDialogState.clear) {
            probe.check(windowKey: .front)
        }
        XCTAssertEqual(state, .unprobed)
        XCTAssertEqual(factories.count, 0)
        XCTAssertEqual(calls.count, 0)
        // A probe that a busy machine did not finish in time says so and is made again; each makes one provider at most.
        let deadline = Date().addingTimeInterval(patience)
        var probed = BlockingDialogState.unprobed, checks = 0
        while probed == .unprobed, Date() < deadline { probed = probe.check(windowKey: .front); checks += 1 }
        XCTAssertEqual(probed, .clear)
        XCTAssertGreaterThanOrEqual(calls.count, 1)
        XCTAssertLessThanOrEqual(factories.count, checks)
        XCTAssertLessThanOrEqual(calls.count, checks)
    }

    private func assertEventuallyAvailable(
        _ worker: BoundedAXWorker, file: StaticString = #filePath, line: UInt = #line
    ) {
        let deadline = Date().addingTimeInterval(patience)
        repeat {
            if worker.withExclusive(fallback: false, operation: { true }) { return }
            Thread.sleep(forTimeInterval: 0.001)
        } while Date() < deadline
        XCTFail("worker did not release its allowance after completion", file: file, line: line)
    }
}
