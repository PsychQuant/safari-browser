import ArgumentParser
import Foundation
import XCTest
@testable import SafariBrowser

/// #353 / #348: `close` closes the tab the resolution named, in one Apple event that names the window by its
/// id, and never makes another tab current on the way.
final class WindowLevelCloseTests: XCTestCase {

    private typealias Fake = WindowLevelFakeSafari

    /// Runs `close` with `args` and requires it to succeed with exactly one tab closed, by one close script,
    /// with no tab made current.
    @discardableResult
    private func closes(
        _ args: [String], windowID: Int, tab: Int, url: String,
        file: StaticString = #filePath, line: UInt = #line
    ) async -> Fake {
        let fake = Fake()
        let error = await fake.run(CloseCommand.self, args)
        XCTAssertNil(error, "close \(args): \(String(describing: error))\n\(fake.transcript)", file: file, line: line)
        XCTAssertEqual(fake.actions, [.closed(windowID: windowID, tab: tab, url: url)],
                       "close \(args)\n\(fake.transcript)", file: file, line: line)
        XCTAssertEqual(fake.scripts.filter { $0.contains("close ") }.count, 1,
                       "one close script:\n\(fake.transcript)", file: file, line: line)
        XCTAssertFalse(fake.scripts.contains { $0.contains("set current tab") },
                       "close must not switch tabs:\n\(fake.transcript)", file: file, line: line)
        return fake
    }

    // spec-example: navigation / which tab close closes
    func testWhichTabCloseCloses() async {
        await closes([], windowID: 4711, tab: 1, url: "https://home.example/1")
        await closes(["--window", "2"], windowID: 5822, tab: 1, url: "https://work.example/a1")

        // A background tab found by its URL: closed, and the tab the user was looking at stays current (#348).
        let byURL = await closes(["--url", "work.example/a2"], windowID: 5822, tab: 2, url: "https://work.example/a2")
        XCTAssertEqual(byURL.window(id: 5822)?.current, 1)
        XCTAssertEqual(byURL.window(id: 5822)?.tabs, ["https://work.example/a1"])
        XCTAssertTrue(byURL.scripts.last?.contains("set _t to tab 2 of window id 5822") == true, byURL.transcript)

        let byPosition = await closes(["--window-id", "4711", "--tab-in-window", "3"],
                                      windowID: 4711, tab: 3, url: "https://home.example/3")
        XCTAssertEqual(byPosition.window(id: 4711)?.current, 1)

        let byDocument = await closes(["--document", "5"], windowID: 5822, tab: 2, url: "https://work.example/a2")
        XCTAssertEqual(byDocument.window(id: 5822)?.current, 1)

        // The tab found by its URL shows something else by the time the close script runs: nothing closes.
        let moved = Fake()
        moved.after(script: 1) { $0[1].tabs[1] = "https://other.example/" }
        let error = await moved.run(CloseCommand.self, ["--url", "work.example/a2"])
        guard case SafariBrowserError.targetChangedBeforeActing? = error else {
            return XCTFail("expected targetChangedBeforeActing, got \(String(describing: error))\n\(moved.transcript)")
        }
        XCTAssertEqual(moved.actions, [])
        XCTAssertEqual(moved.window(id: 5822)?.current, 1)
        XCTAssertEqual(moved.scripts.count, 2, "one enumeration, one close script, no second resolution:\n\(moved.transcript)")
    }

    // spec-example: navigation / one behind the current tab
    func testATabBehindTheCurrentOneIsClosedWhereItIs() async {
        let fake = Fake(windows: [.init(id: 4711, profile: "個人", tabs: ["https://own.example/1", "https://own.example/2"])])
        let error = await fake.run(CloseCommand.self, ["--url", "own.example/2"])
        XCTAssertNil(error)
        XCTAssertEqual(fake.actions, [.closed(windowID: 4711, tab: 2, url: "https://own.example/2")])
        XCTAssertEqual(fake.window(id: 4711)?.current, 1)
        XCTAssertFalse(fake.scripts.contains { $0.contains("set current tab") }, fake.transcript)
    }

    /// The scenario of #348 as the old code handled it: the user's current tab was changed and then
    /// "the current tab" was closed. With a tab closing to the left in between, that was another tab.
    func testATabThatSlidIntoThePositionIsNotClosed() async {
        let fake = Fake()
        // After the enumeration, tab 1 of window id 5822 closes, so position 1 now shows a2 and position 2 is gone.
        fake.after(script: 1) { $0[1].tabs.removeFirst() }
        let error = await fake.run(CloseCommand.self, ["--url", "work.example/a2"])
        guard case SafariBrowserError.documentNotFound? = error else {
            return XCTFail("tab 2 is gone: expected documentNotFound, got \(String(describing: error))\n\(fake.transcript)")
        }
        XCTAssertEqual(fake.closed, [], "nothing may close when the position no longer holds the tab")
    }

    // spec-example: document-targeting / close with each targeting flag
    func testCloseWithEachTargetingFlag() async {
        await closes(["--url", "work.example/a2"], windowID: 5822, tab: 2, url: "https://work.example/a2")
        await closes(["--document", "4"], windowID: 5822, tab: 1, url: "https://work.example/a1")
        await closes(["--tab", "6"], windowID: 6933, tab: 1, url: "https://work.example/b1")
        await closes(["--window", "3"], windowID: 6933, tab: 1, url: "https://work.example/b1")
        await closes(["--window-id", "4711", "--tab-in-window", "3"], windowID: 4711, tab: 3, url: "https://home.example/3")
    }

    // spec-example: document-targeting / window-level commands with a window id
    func testWindowLevelCommandsWithAWindowID() async {
        let current = await closes(["--window-id", "5822"], windowID: 5822, tab: 1, url: "https://work.example/a1")
        XCTAssertTrue(current.scripts.last?.contains("close current tab of window id 5822") == true, current.transcript)
        XCTAssertFalse(current.scripts.contains(where: Fake.namesAPosition), current.transcript)

        let second = await closes(["--window-id", "5822", "--tab-in-window", "2"],
                                  windowID: 5822, tab: 2, url: "https://work.example/a2")
        XCTAssertEqual(second.window(id: 5822)?.current, 1)
        XCTAssertTrue(second.scripts.last?.contains("set _t to tab 2 of window id 5822") == true, second.transcript)
        XCTAssertFalse(second.scripts.last?.contains("SB_TARGET_CHANGED") == true, "a position is not checked by URL")
        XCTAssertFalse(second.scripts.contains(where: Fake.namesAPosition), second.transcript)

        for args in [["--window-id", "9999"], ["--window-id", "5822", "--tab-in-window", "9"],
                     ["--window-id", "4711", "--profile", "Work"]] {
            let fake = Fake()
            let error = await fake.run(CloseCommand.self, args)
            guard case SafariBrowserError.documentNotFound? = error else {
                XCTFail("close \(args): expected documentNotFound, got \(String(describing: error))\n\(fake.transcript)")
                continue
            }
            XCTAssertEqual(fake.actions, [], "close \(args) must close nothing")
        }
    }

    func testCloseInAWindowThatHasNoTabSaysSoAndClosesNothing() async {
        var windows = Fake.threeWindows
        windows[1].tabs = []
        let fake = Fake(windows: windows)
        let error = await fake.run(CloseCommand.self, ["--window-id", "5822"])
        guard case SafariBrowserError.appleScriptFailed(let message)? = error else {
            return XCTFail("expected the no-tabs error, got \(String(describing: error))\n\(fake.transcript)")
        }
        XCTAssertTrue(message.contains("window id 5822 has no tabs — nothing to close"), message)
        XCTAssertEqual(fake.actions, [])
    }

    // spectra-scenario: document-targeting / A dialog keeps the tab / what close says
    func testCloseFailsWhenSafariKeepsTheTab() async throws {
        for (args, tab) in [(["--window-id", "5822"], 1), (["--window-id", "5822", "--tab-in-window", "2"], 2), (["--url", "work.example/a2"], 2)] {
            let fake = Fake()
            fake.keepsTabs = true
            let error = await fake.run(CloseCommand.self, args)
            XCTAssertEqual((error as? TabStaysOpen)?.place, .init(window: 5822, tab: tab), "\(args): \(String(describing: error))")
            let text = (error as? LocalizedError)?.errorDescription ?? ""
            XCTAssertTrue(text.contains("not known that Safari closed tab \(tab) of window id 5822") && text.contains("safari-browser dialog list --window-id 5822"), text)
            XCTAssertEqual(fake.scripts.filter { $0.contains("return _place & ") }.count, 1, "it is not closed a second time")
        }
    }

    // spectra-scenario: document-targeting / A dialog keeps the tab / how long it is waited for
    func testTheCloseScriptAsksWhetherTheTabIsGone() throws {
        for (reference, tab) in [("window id 5822", nil), ("window id 5822", 2), ("window 2", nil), ("front window", 1)] as [(String, Int?)] {
            let script = SafariBridge.closeTabScript(windowReference: reference, tab: tab, guardClause: nil)
            let own = try XCTUnwrap(script.range(of: "set _own to id of \(reference)")), before = try XCTUnwrap(script.range(of: "set _before to count of tabs of \(reference)"))
            let close = try XCTUnwrap(script.range(of: tab == nil ? "close current tab of" : "close _t")), asks = try XCTUnwrap(script.range(of: "repeat 20 times"))
            XCTAssertTrue(own.lowerBound < close.lowerBound && before.lowerBound < close.lowerBound && close.lowerBound < asks.lowerBound, script)
            // By its id: when the window has closed, another one is at its position.
            XCTAssertFalse(script[asks.lowerBound...].contains(reference), script)
            var problem: NSDictionary?
            XCTAssertTrue(NSAppleScript(source: script)?.compileAndReturnError(&problem) == true, "\(String(describing: problem))")
        }
    }

    // spectra-scenario: document-targeting / A dialog keeps the tab / what counts as closed
    func testWhatTheCloseScriptTakesForClosed() throws {
        let lines = SafariBridge.closeTabScript(windowReference: "window id 5822", tab: 2, guardClause: nil).components(separatedBy: "\n")
        let start = try XCTUnwrap(lines.firstIndex(of: "if _own is missing value then return _place")), end = try XCTUnwrap(lines.firstIndex(of: "return _place & \",open\""))
        // Every question has a time of its own, and one that is not answered in it is the last one.
        let question = try XCTUnwrap(lines.firstIndex { $0.contains("count of tabs of window id _own") })
        XCTAssertEqual([lines[question - 1], lines[question + 1]], ["with timeout of 1 second", "end timeout"])
        XCTAssertTrue(lines.contains("if _n is -1712 then exit repeat"))
        // The very lines, with a question of our own in place of the one to Safari.
        let asks = lines[start...end].joined(separator: "\n").replacingOccurrences(of: "(count of tabs of window id _own)", with: "(my asked())").replacingOccurrences(of: "delay 0.05", with: "")
        for (own, answer, closed) in [("1", "return 1", true), ("1", "return 2", false), ("1", "return 3", false), ("1", "error \"gone\" number -1728", true), ("1", "error \"gone\" number -1719", true),
                                      ("1", "error \"busy\" number -1712", false), ("1", "error \"no connection\" number -609", false), ("missing value", "error \"never asked\" number -1", true)] {
            var problem: NSDictionary?
            let script = NSAppleScript(source: "on asked()\n\(answer)\nend asked\non run\nset _place to \"5822,2\"\nset _own to \(own)\nset _before to 2\n\(asks)\nend run")
            XCTAssertEqual(script?.executeAndReturnError(&problem).stringValue, closed ? "5822,2" : "5822,2,open", "\(own), \(answer): \(String(describing: problem))")
        }
    }

    // spectra-scenario: document-targeting / A dialog keeps the tab / the tab that was opened behind
    func testATabThatMayStillCloseLeavesNoPositionBehind() async throws {
        let file = NSTemporaryDirectory() + "sb-tabs-\(UUID().uuidString).json"
        defer { for path in [file, file + ".lock"] { try? FileManager.default.removeItem(atPath: path) } }
        for (noted, left) in [(1, 1), (2, nil), (3, nil)] as [(Int, Int?)] {
            await BackgroundTabs.$file.withValue(file) {
                _ = BackgroundTabs.add(.init(window: 4711, tab: 3)); _ = BackgroundTabs.add(.init(window: 5822, tab: noted))
                let fake = Fake(); fake.keepsTabs = true
                _ = await fake.run(CloseCommand.self, ["--window-id", "5822", "--tab-in-window", "2"])
                XCTAssertEqual(BackgroundTabs.entries().map(\.tab), [3, left], "noted \(noted)")
                BackgroundTabs.unsure(nil)
                XCTAssertEqual(BackgroundTabs.entries().map(\.tab), [nil, nil], "it is not known which tab it was")
            }
        }
    }

    /// The zero-tab check stays in front of the close in the form that names a tab too (#93).
    func testTheTabFormKeepsBothChecksInFrontOfTheClose() throws {
        let script = SafariBridge.closeTabScript(
            windowReference: "window id 5822", tab: 2,
            guardClause: SafariBridge.tabGuardClause(named: .urlMatch(.contains("a2")), matchedURL: "https://work.example/a2", firstMatch: false))
        let noWindows = try XCTUnwrap(script.range(of: "if (count of windows) = 0 then"))
        let noTabs = try XCTUnwrap(script.range(of: "if (count of tabs of window id 5822) = 0 then"))
        let bind = try XCTUnwrap(script.range(of: "set _t to tab 2 of window id 5822"))
        let check = try XCTUnwrap(script.range(of: "SB_TARGET_CHANGED"))
        let close = try XCTUnwrap(script.range(of: "close _t"))
        XCTAssertTrue(noWindows.lowerBound < noTabs.lowerBound)
        XCTAssertTrue(noTabs.lowerBound < bind.lowerBound)
        XCTAssertTrue(bind.lowerBound < check.lowerBound)
        XCTAssertTrue(check.lowerBound < close.lowerBound)
        XCTAssertFalse(script.contains("set current tab"))
        // Without a tab it closes the one that the window shows, and looks at no other.
        let current = SafariBridge.closeTabScript(windowReference: "window id 5822", tab: nil, guardClause: nil)
        XCTAssertTrue(current.contains("close current tab of window id 5822"), current)
        XCTAssertFalse(current.contains("set _t to") || current.contains("SB_TAB_GONE"), current)
    }
}
