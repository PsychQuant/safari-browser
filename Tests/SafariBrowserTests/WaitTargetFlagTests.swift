import Foundation
import XCTest
@testable import SafariBrowser

/// #252: `wait` with `--first-match` and with `--profile`. No test ran it with either flag, so one that got lost on the
/// way would have made it watch another tab. What the tab does while the wait runs is in `WaitFollowsItsTabTests`.
final class WaitTargetFlagTests: XCTestCase, @unchecked Sendable {
    typealias FakeSafari = JSCommandRoundTripTests.FakeSafari

    /// The two kinds of a wait. Neither condition ever holds.
    private let conditions = [["--for-url", "/never"], ["--js", "window.ready"]]

    private func runWait(_ args: [String], on fake: FakeSafari, before: @escaping @Sendable (String) -> Void = { _ in }) async throws -> (error: SafariBrowserError?, stderr: String) {
        let command = try WaitCommand.parse(args + ["--timeout", "1200"])
        let context = DaemonRequestContext(probe: { _ in .clear }, environment: [:])
        let err = JSCommandRoundTripTests.FDCapture(STDERR_FILENO)
        err.start()
        do {
            try await DaemonRequestContext.$current.withValue(context) {
                try await DaemonRequestContext.$appleScriptRunner.withValue({ before($0); return try fake.respond($0) }) {
                    // On a clock of its own, which only the pauses move: a busy machine takes no poll away.
                    var time = Date(timeIntervalSince1970: 0)
                    try await command.run(sleep: { time += Double($0) / 1_000_000_000 }, now: { time })
                }
            }
            return (nil, err.stop())
        } catch {
            let stderr = err.stop()
            return (try XCTUnwrap(error as? SafariBrowserError, "\(error)"), stderr)
        }
    }

    private func polls(_ fake: FakeSafari) -> [String] { fake.windowURLReads + fake.javaScripts }

    private func assertTimedOut(_ error: SafariBrowserError?, _ fake: FakeSafari, _ condition: [String]) {
        guard case .timeout = error else { return XCTFail("\(condition): expected a timeout, got \(String(describing: error))\n\(fake.transcript)") }
    }

    // MARK: - --first-match

    func testFirstMatchWatchesTheFirstMatchingTabAndWarnsOnce() async throws {
        for condition in conditions {
            let fake = FakeSafari(tabCounts: [3, 3])
            let (error, stderr) = try await runWait(condition + ["--url", "example/2", "--first-match"], on: fake)
            assertTimedOut(error, fake, condition)
            XCTAssertGreaterThanOrEqual(polls(fake).count, 2, "\(condition)\n\(fake.transcript)")
            XCTAssertTrue(polls(fake).allSatisfy { $0.contains("window id 101") }, "\(condition)\n\(fake.transcript)")
            XCTAssertTrue(fake.javaScripts.allSatisfy { $0.contains("tab 2 of window id 101") }, fake.transcript)
            XCTAssertEqual(fake.enumerations, 1, "\(condition)")
            XCTAssertEqual(stderr.components(separatedBy: "https://w2.example/2").count - 1, 1,
                           "\(condition): the tabs it chose from are listed once, not once per poll:\n\(stderr)")
        }
    }

    func testWithoutFirstMatchAWaitOnSeveralTabsIsRefused() async throws {
        for condition in conditions {
            let fake = FakeSafari(tabCounts: [3, 3])
            let (error, _) = try await runWait(condition + ["--url", "example/2"], on: fake)
            guard case .ambiguousWindowMatch = error else { return XCTFail("\(condition): \(String(describing: error))") }
            XCTAssertTrue(polls(fake).isEmpty, "\(condition)\n\(fake.transcript)")
        }
    }

    // MARK: - --profile

    func testAProfileLeavesOutATabOfAnotherProfileWithTheSamePath() async throws {
        for condition in conditions {
            let fake = FakeSafari(tabCounts: [3, 3])
            fake.profiles = ["工作", "個人"]
            let (error, stderr) = try await runWait(condition + ["--url", "example/2", "--profile", "個人"], on: fake)
            assertTimedOut(error, fake, condition)
            XCTAssertGreaterThanOrEqual(polls(fake).count, 2, "\(condition)\n\(fake.transcript)")
            XCTAssertTrue(polls(fake).allSatisfy { $0.contains("window id 102") }, "\(condition)\n\(fake.transcript)")
            XCTAssertFalse(stderr.contains("w1.example"), "\(condition): a tab of another profile is named:\n\(stderr)")
        }
    }

    func testAWindowNumberCountsTheWindowsOfTheProfile() async throws {
        for condition in conditions {
            let fake = FakeSafari(tabCounts: [3, 3, 3])
            fake.profiles = ["個人", "工作", "個人"]
            let (error, _) = try await runWait(condition + ["--window", "2", "--profile", "個人"], on: fake)
            assertTimedOut(error, fake, condition)
            let reads = condition[0] == "--js" ? fake.javaScripts
                : fake.scripts.filter { $0.contains("get URL of tab ") && $0.contains("set _w to window id ") }
            XCTAssertGreaterThanOrEqual(reads.count, 2, "\(condition)\n\(fake.transcript)")
            XCTAssertTrue(reads.allSatisfy { $0.contains("window id 103") }, "\(condition)\n\(fake.transcript)")
        }
    }

    func testATabThatDisappearsNamesNoTabOfAnotherProfile() async throws {
        for condition in conditions {
            let fake = FakeSafari(tabCounts: [3, 3], failJSContaining: "window.ready")
            fake.profiles = ["工作", "個人"]
            let gone = SafariBrowserError.appleScriptFailed("execution error: Safari got an error: Can’t get window id 102. (-1728)")
            if condition[0] == "--for-url" { fake.windowURLReadError = gone }
            // `--js` reads the address first, and finds the tab: it goes while the condition is asked.
            let (error, stderr) = try await runWait(condition + ["--url", "example/2", "--profile", "個人"], on: fake) {
                if $0.contains("window.ready") { fake.windowURLReadError = gone }
            }
            switch error {
            case .anchoredTargetChanged(let target), .targetTabChanged(let target, _): XCTAssertTrue(target.contains("example/2"), target)
            default: XCTFail("\(condition): \(String(describing: error))")
            }
            if condition[0] == "--js" { XCTAssertEqual(fake.javaScripts.count, 1, fake.transcript) }
            let text = (error?.localizedDescription ?? "") + stderr
            XCTAssertFalse(text.contains("w1.example"), "\(condition): a tab of another profile is named:\n\(text)")
        }
    }

    func testAPatternThatOnlyAnotherProfileMatchesNamesNoneOfItsTabs() async throws {
        for condition in conditions {
            let fake = FakeSafari(tabCounts: [3, 3])
            fake.profiles = ["工作", "個人"]
            let (error, stderr) = try await runWait(condition + ["--url", "w1.example/2", "--profile", "個人"], on: fake)
            guard case .documentNotFound(_, let available) = error else { return XCTFail("\(condition): \(String(describing: error))") }
            XCTAssertFalse(available.joined().contains("w1.example"), "\(condition): \(available)")
            XCTAssertFalse(stderr.contains("https://w1.example"), "\(condition): \(stderr)")
            XCTAssertTrue(polls(fake).isEmpty, "\(condition)\n\(fake.transcript)")
        }
    }
}
