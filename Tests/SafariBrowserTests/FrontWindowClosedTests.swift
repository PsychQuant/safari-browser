import ArgumentParser
import Foundation
import XCTest
@testable import SafariBrowser

/// #367: `tabs` and `tab <N>` with no flag read the front window's id once and address the window by it, so a front
/// window that closes during the command is reported as closed (a targeting miss naming the id read), not as a raw
/// -1728 (`tabs`) or as an invalid tab number (`tab <N>`).
final class FrontWindowClosedTests: XCTestCase, @unchecked Sendable {
    private final class Sent: @unchecked Sendable {
        private let lock = NSLock()
        private var scripts: [String] = []
        func append(_ script: String) { lock.withLock { scripts.append(script) } }
        var all: [String] { lock.withLock { scripts } }
    }

    /// Runs `command` over `fake`, recording every script sent in `sent`. `realSet` answers a `set current tab` on a
    /// window that is gone with -10006, as a real Safari does (measured, #356), instead of the fake's -1728.
    /// `refuseSwitch` makes every `set current tab` fail as a tab past the end does.
    private func run<C: AsyncParsableCommand>(_ type: C.Type, _ args: [String], on fake: FakeSafari, sent: Sent = Sent(),
                                              realSet: Bool = false, refuseSwitch: Bool = false) async throws {
        var command = try C.parse(args)
        let context = DaemonRequestContext(probe: { _ in .clear }, environment: [:])
        try await DaemonRequestContext.$current.withValue(context) {
            try await WindowDialogObservation.$provider.withValue({ WindowDialogObservation.unavailable(reason: "test") }) {
                // #265: `readTabs` sends one script; `perTab` answers it from the fake's per-tab reads, which are recorded.
                try await DaemonRequestContext.$appleScriptRunner.withValue(FakeTabLists.perTab { script in
                    sent.append(script)
                    if refuseSwitch && script.contains("set current tab of") {
                        throw SafariBrowserError.appleScriptFailed("execution error: Can’t get tab 9. Invalid index. (-1719)")
                    }
                    do {
                        return try fake.respond(script)
                    } catch SafariBrowserError.appleScriptFailed(let message)
                        where realSet && script.contains("set current tab of") && message.contains("(-1728)") {
                        throw SafariBrowserError.appleScriptFailed(
                            "execution error: Safari got an error: Can’t set window to tab. (-10006)")
                    }
                }) {
                    try await command.run()
                }
            }
        }
    }

    // MARK: tabs

    func testTabsWithNoFlagReportsAFrontWindowThatClosedBeforeItsTabsWereRead() async throws {
        let fake = FakeSafari(windows: FakeSafari.workIsTwoAndThree)
        fake.closesOnRead = 101
        do {
            try await run(TabsCommand.self, [], on: fake)
            XCTFail("the front window, 101, closed")
        } catch SafariBrowserError.documentNotFound(let pattern, let entries) {
            XCTAssertEqual(pattern, "window id 101 (front window), closed during the command")
            XCTAssertFalse(entries.joined().contains("work.example"), "\(entries)")
        }
    }

    /// The front window was the last one open: no tabs, exit 0, as the scenario "No tabs open" says.
    func testTabsWithNoFlagWhenTheLastWindowClosesPrintsNothing() async throws {
        let fake = FakeSafari(windows: [(101, "Home", ["https://home.example/1"])])
        fake.closesOnRead = 101
        try await run(TabsCommand.self, [], on: fake)
    }

    func testTabsWithNoFlagReadsTheFrontWindowByTheIDItRead() async throws {
        let fake = FakeSafari(windows: FakeSafari.workIsTwoAndThree)
        let sent = Sent()
        try await run(TabsCommand.self, [], on: fake, sent: sent)
        let reads = sent.all.filter { $0.contains("count of tabs of") }
        XCTAssertEqual(reads.count, 1, sent.all.joined(separator: "\n---\n"))
        XCTAssertTrue(reads[0].contains("count of tabs of window id 101"), reads[0])
    }

    /// An error that is not object-not-found is no evidence that the window closed: it reaches the caller as it is.
    func testTabsWithNoFlagPassesOtherReadErrorsThrough() async throws {
        let readError = SafariBrowserError.processTimedOut(command: "osascript", seconds: 3)
        let fake = FakeSafari(windows: FakeSafari.workIsTwoAndThree)
        fake.closesOnRead = 101
        fake.readError = readError
        do {
            try await run(TabsCommand.self, [], on: fake)
            XCTFail("the read failed")
        } catch let error as SafariBrowserError {
            XCTAssertEqual("\(error)", "\(readError)")
        }
        XCTAssertEqual(fake.listings, 0)
    }

    // MARK: tab <N>

    func testTabWithNoFlagReportsAFrontWindowThatClosedAsClosed() async throws {
        for realSet in [false, true] {
            let fake = FakeSafari(windows: FakeSafari.workIsTwoAndThree)
            fake.closesAfterIDRead = 101
            let sent = Sent()
            do {
                try await run(TabSwitchCommand.self, ["1"], on: fake, sent: sent, realSet: realSet)
                XCTFail("realSet \(realSet): the front window, 101, closed")
            } catch SafariBrowserError.invalidTabIndex(let index) {
                XCTFail("realSet \(realSet): reported as invalid tab index \(index)")
            } catch SafariBrowserError.documentNotFound(let pattern, let entries) {
                XCTAssertEqual(pattern, "window id 101 (front window), closed during the command", "realSet \(realSet)")
                XCTAssertFalse(entries.joined().contains("work.example"), "realSet \(realSet): \(entries)")
            }
            // The window now in front (303) is not switched in 101's place.
            let switches = sent.all.filter { $0.contains("set current tab of") }
            XCTAssertEqual(switches.count, 1, sent.all.joined(separator: "\n---\n"))
            XCTAssertTrue(switches[0].contains("window id 101"), switches[0])
            XCTAssertFalse(switches[0].contains("front window"), switches[0])
        }
    }

    func testTabWithNoFlagSwitchesTheFrontWindowByTheIDItRead() async throws {
        let fake = FakeSafari(windows: FakeSafari.workIsTwoAndThree)
        let sent = Sent()
        try await run(TabSwitchCommand.self, ["1"], on: fake, sent: sent)
        let switches = sent.all.filter { $0.contains("set current tab of") }
        XCTAssertEqual(switches.count, 1, sent.all.joined(separator: "\n---\n"))
        XCTAssertTrue(switches[0].contains("set current tab of window id 101 to tab 1 of window id 101"), switches[0])
    }

    /// A bad tab number in a front window that is still open is still an invalid tab index.
    func testTabWithNoFlagAndATabOutOfRangeIsStillAnInvalidTabIndex() async throws {
        let fake = FakeSafari(windows: FakeSafari.workIsTwoAndThree)
        do {
            try await run(TabSwitchCommand.self, ["9"], on: fake, refuseSwitch: true)
            XCTFail("window 101 has one tab")
        } catch SafariBrowserError.invalidTabIndex(let index) {
            XCTAssertEqual(index, 9)
        }
        XCTAssertEqual(fake.listings, 1)
    }

    /// No window is open: no id is read, and the command keeps addressing `front window`, as before.
    func testTabWithNoFlagAndNoWindowKeepsTheFrontWindowReference() async throws {
        let fake = FakeSafari(windows: [])
        let sent = Sent()
        try await run(TabSwitchCommand.self, ["1"], on: fake, sent: sent)
        let switches = sent.all.filter { $0.contains("set current tab of") }
        XCTAssertEqual(switches.count, 1, sent.all.joined(separator: "\n---\n"))
        XCTAssertTrue(switches[0].contains("set current tab of front window"), switches[0])
    }
}
