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
            let own = try XCTUnwrap(script.range(of: "set _own to " + (reference == "window id 5822" ? "5822\n" : "id of \(reference)\n"))), before = try XCTUnwrap(script.range(of: "set _urls to URL of every tab of \(reference)"))
            let close = try XCTUnwrap(script.range(of: tab == nil ? "close current tab of" : "close _t")), asks = try XCTUnwrap(script.range(of: "repeat 20 times"))
            XCTAssertTrue(own.lowerBound < close.lowerBound && before.lowerBound < close.lowerBound && close.lowerBound < asks.lowerBound, script)
            let mutations = script.split(separator: "\n").filter { $0.trimmingCharacters(in: .whitespaces).hasPrefix("close ") }
            XCTAssertEqual(mutations.count, 1)
            XCTAssertTrue(script.contains(SafariBridge.closeObservation))
            XCTAssertFalse(script.contains("System Events") || script.contains("AXPress") || script.contains("keystroke"))
            // By its id: when the window has closed, another one is at its position.
            XCTAssertFalse(script[asks.lowerBound...].contains(reference), script)
            var problem: NSDictionary?
            XCTAssertTrue(NSAppleScript(source: script)?.compileAndReturnError(&problem) == true, "\(String(describing: problem))")
        }
    }

    // spectra-scenario: document-targeting / A dialog keeps the tab / what counts as closed
    @MainActor
    func testWhatTheCloseScriptTakesForClosed() throws {
        // Exercise the production loop without Safari, real delays or interaction with a panel.
        let asks = SafariBridge.closeObservation
            .replacingOccurrences(of: "count of tabs of window id _own", with: "my asked()")
            .replacingOccurrences(of: "URL of every tab of window id _own", with: "my remainingURLs()")
            .replacingOccurrences(of: "delay 0.05", with: "")
        XCTAssertFalse(asks.contains("window id"))
        XCTAssertEqual(asks.components(separatedBy: "with timeout of 1 second").count, 3)
        func check(_ count: String, _ urls: String, _ said: String, before: String = #"{"A","B"}"#, listed: Bool = true,
                   slot: Int = 2, polls: Int = 1, line: UInt = #line) {
            let source = """
                property attempts : 0
                on asked()
                set attempts to attempts + 1
                \(count)
                end asked
                on remainingURLs()
                \(urls)
                end remainingURLs
                on observeClose()
                set _place to "5822,\(slot)"
                set _urls to \(before)
                set _before to count of _urls
                set _mine to item \(slot) of _urls
                set _listed to \(listed)
                \(asks)
                end observeClose
                on run
                set replyText to my observeClose()
                return replyText & "," & attempts
                end run
                """
            var problem: NSDictionary?
            let answer = NSAppleScript(source: source)?.runOfflineFixture(&problem).stringValue
            XCTAssertEqual(answer, "5822,\(slot),\(said),\(polls)", "\(count), \(urls): \(String(describing: problem))", line: line)
        }
        check("return 1", #"return {"A"}"#, "closed")
        check("return 1", #"return {"B"}"#, "changed", polls: 20) // another tab closed, and this one is there
        check("return 1", #"return {"B"}"#, "closed", slot: 1)
        check("return 1", #"return {"b"}"#, "closed") // case counts
        // One of two with the same address: Safari says no more than that there is one left.
        check("return 1", #"return {"B"}"#, "closed", before: #"{"B","B"}"#)
        check("return 2", #"return {"B","B"}"#, "changed", before: #"{"A","B","B"}"#, polls: 20)
        // Tabs without an address, this one or another.
        check("return 1", #"return {missing value}"#, "closed", before: #"{missing value,"B"}"#)
        check("return 1", #"return {"A"}"#, "closed", before: #"{"A",missing value}"#)
        check("return 1", #"return {"A"}"#, "closed", before: #"{"A",""}"#)
        check("return 1", #"return {missing value}"#, "changed", before: #"{"A",missing value}"#, polls: 20)
        // What the others do meanwhile says nothing about this one.
        check("return 1", #"return {"A2"}"#, "closed")
        check("return 2", #"return {"C","A"}"#, "closed", before: #"{"A","B","C"}"#)
        check("return 1", #"return {"A"}"#, "closed", before: #"{"A","B","C"}"#)
        // The addresses could not be read before: only the number of tabs is left.
        check("return 1", #"return {"B"}"#, "closed", listed: false)
        check("return 2", "return {}", "open", listed: false, polls: 20)
        // The last tab, with and without its window.
        check("return 0", "error number -1728", "closed", before: #"{"A"}"#, slot: 1)
        check("return 2", "return {}", "open", polls: 20)
        check("return 3", "return {}", "changed", polls: 20)
        check("if attempts < 3 then return 2\nreturn 1", #"return {"A"}"#, "closed", polls: 3)
        for (code, said, polls) in [(-1719, "closed", 1), (-1728, "closed", 1), (-1712, "open", 1), (-609, "open", 20), (-1743, "open", 20)] {
            check("error \"read failed\" number \(code)", "return {}", said, polls: polls)
        }
        // A tab that is missing while the addresses are read is not a missing window.
        for (code, polls) in [(-1719, 20), (-1728, 20), (-609, 20), (-1712, 1)] {
            check("return 1", "error \"read failed\" number \(code)", "changed", polls: polls)
        }
    }

    // spectra-scenario: document-targeting / A dialog keeps the tab / an answer that proves nothing
    func testNoUnverifiedReplyBecomesSuccessOrASecondClose() async throws {
        for reply in ["", "OK", "5822,2", "4711,2,closed", "5822,1,closed", "5822,2,open"] {
            let fake = Fake()
            fake.closeReply = reply
            let error = await fake.run(CloseCommand.self, ["--url", "work.example/a2"])
            let failure = try XCTUnwrap(error as? TabStaysOpen, reply)
            XCTAssertNotEqual(CloseCommand.exitCode(for: failure).rawValue, 0)
            XCTAssertEqual(failure.place, .init(window: 5822, tab: 2))
            XCTAssertEqual(fake.closed.count, 1)
            XCTAssertEqual(fake.scripts.count, 2, fake.transcript)
            XCTAssertFalse(fake.transcript.contains("System Events") || fake.transcript.contains("AXPress"))
        }
    }

    func testLostCloseResponsesRemainUnconfirmed() async throws {
        let failures: [any Error] = [
            SafariBrowserError.processTimedOut(command: "osascript", seconds: 30),
            SafariBrowserError.appleScriptFailed("timeout (-1712)"),
            SafariBrowserError.appleScriptFailed("lost connection (-609)"),
            DaemonClient.Error.requestOutcomeUnknown("lost response"),
        ]
        for failure in failures {
            let fake = Fake()
            fake.closeError = failure
            let error = await fake.run(CloseCommand.self, ["--url", "work.example/a2"])
            XCTAssertEqual((error as? TabStaysOpen)?.place, .init(window: 5822, tab: 2))
            XCTAssertEqual(fake.closed.count, 1)
            XCTAssertEqual(fake.scripts.count, 2)
        }
    }

    /// It is closed as before, and nobody can say what became of it.
    func testAWindowWithoutAnIDIsNotAskedAbout() throws {
        let script = SafariBridge.closeTabScript(windowReference: "window 1", tab: nil, guardClause: nil)
        let close = try XCTUnwrap(script.range(of: "\nclose current tab")), out = try XCTUnwrap(script.range(of: "if _own is missing value then return \"unasked\""))
        XCTAssertLessThan(close.lowerBound, out.lowerBound)
        XCTAssertLessThan(out.lowerBound, try XCTUnwrap(script.range(of: "repeat 20 times")).lowerBound)
        XCTAssertNil(try SafariBridge.confirmedClose("unasked\n", windowID: nil, tab: 2))
        XCTAssertThrowsError(try SafariBridge.confirmedClose("unasked", windowID: 5822, tab: 2))
    }

    /// What is read of the addresses, run on a list in their place.
    @MainActor
    func testAnAddressThatCannotBeReadDoesNotStopTheClose() throws {
        let script = SafariBridge.closeTabScript(windowReference: "window id 5822", tab: 2, guardClause: nil)
        let start = try XCTUnwrap(script.range(of: "set _listed to false")), end = try XCTUnwrap(script.range(of: "\nclose _t"))
        for (urls, listed) in [(#"{"A","B"}"#, true), (#"{"A",missing value}"#, true), (#"{"A"}"#, false), (#"{"A","B","C"}"#, false), ("my fails()", false)] {
            let source = "on fails()\nerror number -1728\nend fails\non run\nset _slot to 2\nset _before to 2\n"
                + script[start.lowerBound..<end.lowerBound].replacingOccurrences(of: "URL of every tab of window id 5822", with: urls) + "\nreturn _listed\nend run"
            var problem: NSDictionary?
            XCTAssertEqual(NSAppleScript(source: source)?.runOfflineFixture(&problem).booleanValue, listed, "\(urls) \(String(describing: problem))")
        }
    }

    /// One of two tabs with the same address, which `--first-match` is for.
    func testOneOfTwoTabsWithTheSameAddressIsClosed() async {
        var windows = Fake.threeWindows; windows[1].tabs = ["https://work.example/a", "https://work.example/a"]
        let fake = Fake(windows: windows)
        let error = await fake.run(CloseCommand.self, ["--url", "work.example/a", "--first-match"])
        XCTAssertNil(error, fake.transcript); XCTAssertEqual(fake.closed.count, 1); XCTAssertEqual(fake.window(id: 5822)?.tabs.count, 1)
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

    // spectra-scenario: document-targeting / A dialog keeps the tab / which notes are lost
    func testAChangedListCanInvalidateAnEarlierNoteOnlyInThatWindow() async {
        let file = NSTemporaryDirectory() + "sb-tabs-\(UUID().uuidString).json"
        defer { for path in [file, file + ".lock"] { try? FileManager.default.removeItem(atPath: path) } }
        await BackgroundTabs.$file.withValue(file) {
            _ = BackgroundTabs.add(.init(window: 4711, tab: 3))
            _ = BackgroundTabs.add(.init(window: 5822, tab: 1))
            let fake = Fake()
            fake.closeReply = "5822,2,changed"
            let error = await fake.run(CloseCommand.self, ["--window-id", "5822", "--tab-in-window", "2"])
            XCTAssertEqual((error as? TabStaysOpen)?.place, .init(window: 5822, tab: 2))
            XCTAssertEqual(BackgroundTabs.entries().map(\.tab), [3, nil])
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
