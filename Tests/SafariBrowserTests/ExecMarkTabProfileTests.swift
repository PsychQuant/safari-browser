import Foundation
import XCTest
@testable import SafariBrowser

/// #170 re-review: the marker stays within the exec-level `--profile`. The tab is resolved within it when it is marked,
/// and the restore goes to that tab (#476): one that has to be looked up again is looked up within the profile too.
final class ExecMarkTabProfileTests: XCTestCase, @unchecked Sendable {
    /// A Safari whose tab title can be read and written, and whose windows change profile on cue.
    private final class TitledSafari: @unchecked Sendable {
        private let lock = NSLock()
        private let fake = ExecSharedTargetTests.Fake()
        let page: FakePage = { let page = FakePage(); _ = page.evaluate("var document = { title: 'Page' };"); return page }()
        /// The scripts that ran in the page.
        private(set) var ran = 0
        private(set) var renamed = false
        /// Nothing is at the place of the marked tab any more.
        var goneFrom2 = false
        private(set) var javaScriptAfterRename = 0
        /// After this many scripts the windows are in another profile; 0 is from the first call.
        let renameAfter: Int

        init(renameAfter: Int) {
            self.renameAfter = renameAfter
            self.renamed = renameAfter == 0
        }

        func respond(_ script: String) throws -> String {
            lock.lock(); defer { lock.unlock() }
            if script.contains("do JavaScript") {
                if renamed { javaScriptAfterRename += 1 }
                if goneFrom2 { throw SafariBrowserError.appleScriptFailed("execution error: Invalid index. (-1719)") }
                ran += 1
                if ran >= renameAfter { renamed = true }
                return try page.respond(script)
            }
            let answer = try fake.respond(script)
            // After the cue every window belongs to another profile.
            return renamed ? answer.replacingOccurrences(of: "個人 — ", with: "其他 — ") : answer
        }
    }

    private func run(_ mode: TargetOptions.MarkTabMode, renameAfter: Int, during: @escaping @Sendable (TitledSafari) -> Void = { _ in }) async -> (error: Error?, safari: TitledSafari) {
        let safari = TitledSafari(renameAfter: renameAfter)
        let context = DaemonRequestContext(probe: { _ in .clear }, environment: [:])
        do {
            try await DaemonRequestContext.$current.withValue(context) {
                try await DaemonRequestContext.$appleScriptRunner.withValue({ try safari.respond($0) }) {
                    try await SafariBridge.markTabIfRequested(
                        target: .urlMatch(.contains("w1.example/2")), mode: mode, firstMatch: false, profile: "個人"
                    ) { () async throws -> Void in during(safari) }
                }
            }
            return (nil, safari)
        } catch { return (error, safari) }
    }

    private func assertStopsAtTheProfile(_ label: String, _ result: (error: Error?, safari: TitledSafari), file: StaticString = #filePath, line: UInt = #line) {
        guard case SafariBrowserError.documentNotFound? = result.error else {
            return XCTFail("\(label): expected documentNotFound once the window left the profile, got \(String(describing: result.error))", file: file, line: line)
        }
        XCTAssertTrue(result.safari.renamed, "\(label): the cue was reached", file: file, line: line)
        XCTAssertEqual(result.safari.javaScriptAfterRename, 0,
                       "\(label): nothing may be sent to a window that is no longer in the profile", file: file, line: line)
    }

    func testTheProfileIsForwardedByEveryCallOfTheMarker() async {
        assertStopsAtTheProfile("persist, the marking", await run(.persist, renameAfter: 0))
        assertStopsAtTheProfile("ephemeral, the marking", await run(.ephemeral, renameAfter: 0))
        // The restore looks the tab up again when nothing is at its place: within the profile there is none.
        let lost = await run(.ephemeral, renameAfter: 1, during: { $0.goneFrom2 = true })
        XCTAssertNil(lost.error, "the operation is over and went well")
        XCTAssertEqual(lost.safari.javaScriptAfterRename, 2, "both tries go to the place that was marked, and to no window of another profile")
        XCTAssertEqual(lost.safari.ran, 1)
        // The tab that was marked is still there: its window was checked, and the marker is taken off.
        let there = await run(.ephemeral, renameAfter: 1)
        XCTAssertNil(there.error)
        XCTAssertEqual(there.safari.page.evaluate("document.title"), "Page")
    }

    /// A request cancelled before the marker wraps issues no AppleScript for it, in either mode.
    func testACancelledRequestWrapsNoTitle() async {
        for mode in [TargetOptions.MarkTabMode.persist, .ephemeral] {
            let safari = TitledSafari(renameAfter: .max)
            let task = Task { () -> Void in
                while !Task.isCancelled { await Task.yield() }   // start only once cancelled
                let context = DaemonRequestContext(probe: { _ in .clear }, environment: [:])
                try await DaemonRequestContext.$current.withValue(context) {
                    try await DaemonRequestContext.$appleScriptRunner.withValue({ try safari.respond($0) }) {
                        try await SafariBridge.markTabIfRequested(
                            target: .urlMatch(.contains("w1.example/2")), mode: mode, firstMatch: false, profile: "個人"
                        ) { () async throws -> Void in }
                    }
                }
            }
            task.cancel()
            do { try await task.value; XCTFail("\(mode): a cancelled request must not proceed") }
            catch is CancellationError {} catch { XCTFail("\(mode): expected CancellationError, got \(error)") }
            XCTAssertEqual(safari.ran, 0, "\(mode): nothing was read or written")
        }
    }

    func testTheMarkerIsAppliedAndRemovedInsideTheProfile() async {
        // The control: with the profile unchanged the same calls run to the end.
        let safari = TitledSafari(renameAfter: .max)
        let context = DaemonRequestContext(probe: { _ in .clear }, environment: [:])
        do {
            try await DaemonRequestContext.$current.withValue(context) {
                try await DaemonRequestContext.$appleScriptRunner.withValue({ try safari.respond($0) }) {
                    try await SafariBridge.markTabIfRequested(
                        target: .urlMatch(.contains("w1.example/2")), mode: .ephemeral, firstMatch: false, profile: "個人"
                    ) { () async throws -> Void in }
                }
            }
        } catch { XCTFail("\(error)") }
        XCTAssertEqual(safari.ran, 2, "marked, then restored")
        XCTAssertEqual(safari.page.evaluate("document.title"), "Page")
    }
}
