import XCTest
@testable import SafariBrowser

/// #364: the profile of a window is what is left of its name without the title of its current tab. Safari writes
/// `<profile> — <title>` for a window of a named profile and `<title>` for one of the default profile (the first was
/// checked on Safari 27.4, by comparison only).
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
            try await SafariBridge.resolveNativeTarget(from: .urlMatch(.contains("page.example")), profile: "Work")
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
                try await DaemonRequestContext.$appleScriptRunner.withValue({ _ in windows }) { try await DocumentsCommand.parse([]).run() }
            }
        } catch { _ = out.stop(); throw error }
        let lines = out.stop().split(separator: "\n")
        XCTAssertEqual(lines.map { $0.contains("[Work]") }, [false, true], "\(lines)")
    }
}
