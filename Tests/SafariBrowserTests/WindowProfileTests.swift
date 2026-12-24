import XCTest
@testable import SafariBrowser

/// #364: the profile of a window is what is left of its name without the title of its current tab. Safari writes
/// `<profile> — <title>` for a window of a named profile (checked on Safari 27.4, by comparison only). Whether one of
/// the default profile has the title alone was not checked.
final class WindowProfileTests: XCTestCase {

    private func profile(_ name: String?, _ titles: [String], current: Int = 1) throws -> String? {
        let text = FakeEnumeration.sourceForm([
            .init(id: 7, name: name, currentTab: current, tabs: titles.map { (url: "https://a.example/", title: $0) }),
        ])
        return try XCTUnwrap(SafariBridge.decodeWindowEnumeration(text).first).profile
    }

    // spectra-scenario: window-enumeration / A title does not decide the profile / names and titles
    func testTheProfileIsWhatTheNameHasBeforeTheTitle() throws {
        for (name, title, expected) in [
            ("Work — Inbox", "Work — Inbox", nil),
            ("Work — Inbox", "Inbox", "Work"),
            ("Work — Project — Q1", "Project — Q1", "Work"),
            ("Work — Home — x", "Home — x", "Work"),
            ("Work — \u{301}x — y", "\u{301}x — y", "Work"),
            ("Work — \u{20DD}", "\u{20DD}", "Work"),
            ("Work — ", "", "Work"),
            ("Just a title", "Just a title", nil),
            ("", "", nil),
            (" — x", "x", nil),
        ] as [(String, String, String?)] {
            XCTAssertEqual(try profile(name, [title]), expected, "\(name.debugDescription) \(title.debugDescription)")
        }
    }

    // spectra-scenario: window-enumeration / A title does not decide the profile / the name and the title do not fit
    func testANameThatDoesNotFitTheTitleIsReadAsBeforeUnlessTheTitleLooksLikeAProfile() throws {
        for (name, titles, current, expected) in [
            ("Work — (1) Inbox", ["Inbox"], 1, "Work"),
            ("Work — a", ["Work — b"], 1, nil),
            ("Work — Inbox", ["Inbox"], 2, "Work"),
            ("Work — Inbox", [], 1, "Work"),
            ("Work — \u{301}x", ["y"], 1, "Work"),
            ("No separator", ["y"], 1, nil),
            ("Work — Cafe\u{301}", ["Café"], 1, "Work"),
            (" — x", ["y"], 1, nil),
            ("Work — b", ["Work — \u{301}x"], 1, nil),
        ] as [(String, [String], Int, String?)] {
            XCTAssertEqual(try profile(name, titles, current: current), expected, "\(name.debugDescription) \(titles)")
        }
        XCTAssertNil(try profile(nil, ["Work — b"]))
    }

    // spectra-scenario: window-enumeration / A title does not decide the profile / the window is not a candidate
    func testAPageOfTheDefaultProfileCannotPutItsWindowIntoAnotherProfile() async throws {
        let windows = FakeEnumeration.sourceForm([
            .init(id: 1, name: "Work — Inbox", tabs: [(url: "https://page.example/a", title: "Work — Inbox")]),
            .init(id: 2, name: "Work — Inbox", tabs: [(url: "https://page.example/b", title: "Inbox")]),
        ])
        let decoded = try SafariBridge.decodeWindowEnumeration(windows)
        XCTAssertEqual(decoded.map(\.profile), [nil, "Work"])
        let resolved = try await DaemonRequestContext.$appleScriptRunner.withValue({ _ in windows }) {
            try await SafariBridge.resolveNativeTarget(from: .urlMatch(.contains("page.example")), profile: "Work", probeDialog: false)
        }
        XCTAssertEqual(resolved.windowID, 2)
    }

    // spectra-scenario: document-listing / a title cannot print a row in text mode / a title that looks like a profile
    func testDocumentsPrintsNoProfileThatOnlyTheTitleNames() async throws {
        let windows = FakeEnumeration.sourceForm([
            .init(id: 1, name: "Work — Inbox", tabs: [(url: "https://page.example/a", title: "Work — Inbox")]),
            .init(id: 2, name: "Work — Inbox", tabs: [(url: "https://page.example/b", title: "Inbox")]),
        ])
        let out = JSCommandRoundTripTests.FDCapture(STDOUT_FILENO)
        out.start()
        do {
            try await DaemonRequestContext.$current.withValue(DaemonRequestContext(probe: { _ in .clear }, environment: [:])) {
                try await WindowDialogObservation.$provider.withValue({ .unavailable(reason: "test") }) {
                    try await DaemonRequestContext.$appleScriptRunner.withValue({ _ in windows }) { try await DocumentsCommand.parse([]).run() }
                }
            }
        } catch { _ = out.stop(); throw error }
        let lines = out.stop().split(separator: "\n")
        XCTAssertEqual(lines.map { $0.contains("[Work]") }, [false, true], "\(lines)")
    }

    /// The script itself, run by `osascript`, with Safari's answers in place of its reads. Each answer list is used from
    /// the front, and its last one again; the titles go on when the tabs are counted again. The name "!" is a window that is gone (-1728), and an empty list one without tabs.
    private func enumerate(names: [String], current: [Int], titles: [[String]], byPosition: Bool = false) async throws -> (window: SafariBridge.WindowInfo, nameReads: Int, counts: Int) {
        func list(_ values: [String]) -> String { "{" + values.joined(separator: ", ") + "}" }
        func text(_ value: String) -> String { "\"" + value + "\"" }
        var script = SafariBridge.listAllWindowsScript
        for (read, answer) in [
            ("tell application \"Safari\"\n", "tell me\n"), ("count of windows", "1"), ("id of window w", byPosition ? "missing value" : "7"),
        ] + ["window w", "window id winID"].flatMap({ ref in [
            ("URL of every tab of \(ref)", "my takeURLs()"), ("name of every tab of \(ref)", "my takeTitles()"),
            ("URL of tab t of \(ref)", "\"\""), ("name of tab t of \(ref)", "\"\""),
            ("count of tabs of \(ref)", "my tabsNow()"), ("index of current tab of \(ref)", "my takeIndex()"), ("name of \(ref)", "my takeName()"),
        ] }) {
            XCTAssertTrue(script.contains(read), read)
            script = script.replacingOccurrences(of: read, with: answer)
        }
        script = """
            property nameList : \(list(names.map(text)))
            property indexList : \(list(current.map(String.init)))
            property titleLists : \(list(titles.map { list($0.map(text)) }))
            property nameReads : 0
            property tabCounts : 0
            on takeName()
                set nameReads to nameReads + 1
                set answer to item 1 of nameList
                if (count of nameList) > 1 then set nameList to rest of nameList
                if answer is "!" then error "Can’t get window id 7." number -1728
                return answer
            end takeName
            on takeIndex()
                set answer to item 1 of indexList
                if (count of indexList) > 1 then set indexList to rest of indexList
                return answer
            end takeIndex
            on tabsNow()
                set tabCounts to tabCounts + 1
                if tabCounts > 1 and (count of titleLists) > 1 then set titleLists to rest of titleLists
                return count of item 1 of titleLists
            end tabsNow
            on takeURLs()
                set answer to {}
                repeat (count of item 1 of titleLists) times
                    set end of answer to "https://a.example/"
                end repeat
                return answer
            end takeURLs
            on takeTitles()
                return item 1 of titleLists
            end takeTitles

            """ + script.replacingOccurrences(of: "return output", with: "return {output, nameReads, tabCounts}")
        let out = try await SafariBridge.runShell("/usr/bin/osascript", ["-s", "s", "-e", script], timeout: 20)
        let reply = out.trimmingCharacters(in: .whitespacesAndNewlines)
        let cut = try XCTUnwrap(reply.range(of: "}, ", options: .backwards), reply)
        let window = try XCTUnwrap(SafariBridge.decodeWindowEnumeration(String(reply[reply.index(after: reply.startIndex)..<reply.index(after: cut.lowerBound)])).first)
        let numbers = reply[cut.upperBound...].dropLast().split(separator: ",").compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }
        return (window, try XCTUnwrap(numbers.first, reply), try XCTUnwrap(numbers.last, reply))
    }

    // spectra-scenario: window-enumeration / A title does not decide the profile / the title or the tab changes while it is read
    func testTheWindowIsReadAgainWhenItsNameChangedMeanwhile() async throws {
        for byPosition in [false, true] {
            // Nothing changes: two reads of the name.
            var got = try await enumerate(names: ["Work — Inbox"], current: [1], titles: [["Inbox", "b"]], byPosition: byPosition)
            XCTAssertEqual([got.window.profile, got.window.tabs.first?.title], ["Work", "Inbox"])
            XCTAssertEqual(got.nameReads, 2)
            // The new title is the end of the old one, which would leave `Work — Inbox` as the profile.
            got = try await enumerate(names: ["Work — Inbox — Gmail", "Work — Gmail"], current: [1], titles: [["Gmail"]], byPosition: byPosition)
            XCTAssertEqual(got.window.profile, "Work")
            // A counter in a title with a separator, which would leave no profile.
            got = try await enumerate(names: ["Work — Mail (1) — Inbox", "Work — Mail (2) — Inbox"], current: [1], titles: [["Mail (2) — Inbox"]], byPosition: byPosition)
            XCTAssertEqual(got.window.profile, "Work")
            // A page of the default profile: `Work — x` becomes `x`.
            got = try await enumerate(names: ["Work — x", "x"], current: [1], titles: [["x"]], byPosition: byPosition)
            XCTAssertNil(got.window.profile)
            // The person goes from a page titled `Work — a` to the next tab, in the default profile.
            got = try await enumerate(names: ["Work — a", "b"], current: [2], titles: [["Work — a", "b"]], byPosition: byPosition)
            XCTAssertNil(got.window.profile)
            XCTAssertEqual(got.window.currentTabIndex, 2)
            // Only a capital letter differs.
            got = try await enumerate(names: ["Work — mail — Inbox", "Work — Mail — Inbox"], current: [1], titles: [["Mail — Inbox"]], byPosition: byPosition)
            XCTAssertEqual(got.window.profile, "Work")
            // A tab was closed as well: the second reading counts the tabs again.
            got = try await enumerate(names: ["Work — a", "Work — b"], current: [1], titles: [["a", "b"], ["b"]], byPosition: byPosition)
            XCTAssertEqual(got.window.tabs.map(\.title), ["b"])
            XCTAssertEqual(got.window.profile, "Work")
        }
    }

    // spectra-scenario: window-enumeration / A title does not decide the profile / the current tab is moved
    /// The person drags the current tab one place on: its name stays, and the title at its old place is another tab's.
    func testTheWindowIsReadAgainWhenTheCurrentTabWasMoved() async throws {
        for byPosition in [false, true] {
            let got = try await enumerate(names: ["Work — Inbox — Gmail"], current: [1, 2], titles: [["Gmail", "Inbox — Gmail"]], byPosition: byPosition)
            XCTAssertEqual(got.window.profile, "Work")
            XCTAssertEqual(got.window.currentTabIndex, 2)
            XCTAssertEqual(got.nameReads, 4)
        }
    }

    // spectra-scenario: window-enumeration / A title does not decide the profile / the window closes while it is read again
    func testWhatWasReadStaysWhenTheWindowIsGone() async throws {
        for byPosition in [false, true] {
            // Gone at the second look at the name, at the start of the second reading, and at its end; then without tabs.
            // The title says which reading was kept: the last complete one.
            for (names, titles, kept) in [
                (["Work — a", "!"], [["a"]], "a"), (["Work — a", "Work — b", "!"], [["a"], ["b"]], "a"),
                (["Work — a", "Work — b", "Work — c", "!"], [["a"], ["c"]], "c"), (["Work — a", "Work — b"], [["a"], []], "a"),
            ] as [([String], [[String]], String)] {
                let got = try await enumerate(names: names, current: [1], titles: titles, byPosition: byPosition)
                XCTAssertEqual(got.window.tabs.map(\.title), [kept], "\(names)")
                XCTAssertEqual(got.window.profile, "Work", "\(names)")
            }
            // Nothing was read yet: the listing fails as before, with Safari's own words.
            do {
                _ = try await enumerate(names: ["!"], current: [1], titles: [["a"]], byPosition: byPosition)
                XCTFail("a window that cannot be read fails the listing")
            } catch { XCTAssertTrue("\(error)".contains("Can’t get window id 7. (-1728)"), "\(error)") }
        }
    }

    // spectra-scenario: window-enumeration / one reading and the next / names and counts
    /// A title that never stands still ends after three readings, and the rule for a name that does not fit counts.
    func testATitleThatNeverStandsStillIsReadThreeTimes() async throws {
        for byPosition in [false, true] {
            let still = try await enumerate(names: ["Work — Inbox"], current: [1], titles: [["Inbox"]], byPosition: byPosition)
            XCTAssertEqual([still.nameReads, still.counts], [2, 1])
            let again = try await enumerate(names: ["Work — a", "Work — b"], current: [1], titles: [["b"]], byPosition: byPosition)
            XCTAssertEqual([again.nameReads, again.counts], [4, 2])
            let got = try await enumerate(names: (1...9).map { "Work — (\($0)) Inbox" }, current: [1], titles: [["Inbox"]], byPosition: byPosition)
            XCTAssertEqual([got.nameReads, got.counts], [6, 3], "no count follows the last reading")
            XCTAssertEqual(got.window.profile, "Work")
        }
    }
}
