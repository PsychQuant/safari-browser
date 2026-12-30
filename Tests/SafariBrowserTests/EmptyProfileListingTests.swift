import ArgumentParser
import Foundation
import XCTest
@testable import SafariBrowser

/// #373: under `--profile`, a listing that has no tab to name must not render as
/// `(no Safari documents are currently open)`, nor say that no window of the profile is open, when the profile's
/// windows are open and have no tabs (a freshly opened profile window can be a record with no tabs, #85).
final class EmptyProfileListingTests: XCTestCase, @unchecked Sendable {
    private static let noTab = "(no window of profile \"Work\" has a tab)"
    private static let oneWindow = "(the window has no tabs)"

    /// Safari window 1 is Home (id 101, one tab); windows 2 and 3 are Work (ids 303, 404) and have no tabs.
    private static let windows = [
        SafariBridge.WindowInfo(windowIndex: 1, currentTabIndex: 1,
                                tabs: [SafariBridge.TabInWindow(tabIndex: 1, url: "https://home.example/1", title: "t", isCurrent: true)],
                                profile: "Home", windowID: 101),
        SafariBridge.WindowInfo(windowIndex: 2, currentTabIndex: 1, tabs: [], profile: "Work", windowID: 303),
        SafariBridge.WindowInfo(windowIndex: 3, currentTabIndex: 1, tabs: [], profile: "Work", windowID: 404),
    ]

    private func miss(_ target: SafariBridge.TargetDocument, profile: String?,
                      in windows: [SafariBridge.WindowInfo] = windows,
                      file: StaticString = #filePath, line: UInt = #line) -> (pattern: String, entries: [String], message: String) {
        do {
            _ = try SafariBridge.pickNativeTarget(target, in: windows, profile: profile)
            XCTFail("\(target) must miss", file: file, line: line)
        } catch SafariBrowserError.documentNotFound(let pattern, let entries) {
            let message = SafariBrowserError.documentNotFound(pattern: pattern, availableDocuments: entries).localizedDescription
            return (pattern, entries, message.split(whereSeparator: \.isWhitespace).joined(separator: " "))
        } catch {
            XCTFail("\(target): \(error)", file: file, line: line)
        }
        return ("", [], "")
    }

    /// The resolver's misses that list the profile's tabs: a `--url` miss, `--document N` below 1, and a resolved tab
    /// whose window is gone, with the profile given to the resolver or carried by the target.
    func testAProfileWhoseWindowsHaveNoTabsSaysSo() {
        let misses: [(SafariBridge.TargetDocument, String?)] = [
            (.urlMatch(.contains("nothing-matches")), "Work"),
            (.documentIndex(0), "Work"),
            (.resolvedTab(windowID: 202, tabInWindow: 1, rematch: nil, profile: nil), "Work"),
            (.resolvedTab(windowID: 202, tabInWindow: 1, rematch: nil, profile: "Work"), nil),
        ]
        for (target, profile) in misses {
            let found = miss(target, profile: profile)
            XCTAssertEqual(found.entries, [Self.noTab], "\(target)")
            XCTAssertFalse(found.message.contains("no Safari documents are currently open"), "\(target): \(found.message)")
            XCTAssertFalse(found.message.contains("is open)"), "\(target): \(found.message)")
            XCTAssertFalse(found.message.contains("home.example"), "\(target): \(found.message)")
            // The hint is the one a listing without entries already had: it describes no entry.
            XCTAssertFalse(found.message.contains("each entry above"), "\(target): \(found.message)")
            XCTAssertFalse(found.message.contains("Refine it against the URLs above"), "\(target): \(found.message)")
        }
    }

    /// A miss on one window's tab lists that window's tabs; when it has none the note is about that window.
    func testATabOfAWindowWithoutTabsSaysTheWindowHasNone() {
        let positional = miss(.windowTab(window: 1, tabInWindow: 1), profile: "Work")
        XCTAssertEqual(positional.pattern, "window 1 tab 1 (window has 0 tab(s))")
        XCTAssertEqual(positional.entries, [Self.oneWindow])
        let byID = miss(.windowID(303, tabInWindow: 1), profile: "Work")
        XCTAssertEqual(byID.pattern, "window id 303 tab 1")
        XCTAssertEqual(byID.entries, [Self.oneWindow])
        for found in [positional, byID] {
            XCTAssertFalse(found.message.contains("no Safari documents are currently open"), found.message)
            XCTAssertFalse(found.message.contains("each entry above"), found.message)
        }
    }

    /// Without `--profile` nothing changes: an empty listing stays empty.
    func testWithoutAProfileAnEmptyListingStaysEmpty() {
        let shells = Array(Self.windows.dropFirst())
        XCTAssertEqual(miss(.urlMatch(.contains("nothing-matches")), profile: nil, in: shells).entries, [])
        XCTAssertEqual(miss(.windowTab(window: 1, tabInWindow: 1), profile: nil, in: shells).entries, [])
        XCTAssertEqual(miss(.windowID(303, tabInWindow: 1), profile: nil, in: shells).entries, [])
    }

    /// A profile's window that has a tab is still listed as before.
    func testAProfileWithATabIsListedAsBefore() {
        let found = miss(.urlMatch(.contains("nothing-matches")), profile: "Home")
        XCTAssertEqual(found.entries, ["window 1 tab 1 (window id 101): https://home.example/1"])
    }

    /// The miss translation in `runTargetedAppleScript`: a tab that disappeared during the command. A window of the
    /// profile is open and has no tabs, so the listing does not say that no window of the profile is open; when
    /// none is open, it still does.
    func testTheMissTranslationTellsNoTabsFromNoWindow() async throws {
        let cases: [([FakeSafari.Window], String)] = [
            ([(101, "Home", ["https://home.example/1"]), (303, "Work", [])], Self.noTab),
            ([(101, "Home", ["https://home.example/1"])], "(no window of profile \"Work\" is open)"),
        ]
        for (windows, note) in cases {
            let fake = FakeSafari(windows: windows)
            do {
                _ = try await fake.drive {
                    try await SafariBridge.getCurrentTitle(target: .resolvedTab(windowID: 202, tabInWindow: 1, rematch: nil, profile: "Work"))
                }
                XCTFail("window 202 is not open")
            } catch SafariBrowserError.documentNotFound(_, let entries) {
                XCTAssertEqual(entries, [note])
            }
            XCTAssertEqual(fake.listings, 1, "one enumeration, as before")
        }
    }

    /// A pinned `--window N --profile P` whose window closes: the profile's other window is open and has no tabs.
    func testAPinnedMissUnderAProfileWhoseOtherWindowHasNoTabs() async throws {
        let fake = PinFakeSafari(windows: [
            (4711, "Home", ["https://home.example/1"]),
            (5822, "Work", []),
            (6933, "Work", ["https://work.example/b1"]),
        ])
        fake.closeAfterScripts = (1, 6933)
        let error = await fake.run(GetURL.self, ["--window", "2", "--profile", "Work"])
        guard case SafariBrowserError.documentNotFound(let pattern, let entries)? = error else {
            return XCTFail("expected a targeting miss, got \(String(describing: error))\n\(fake.transcript)")
        }
        XCTAssertEqual(pattern, "window 2 (window id 6933 at command start)")
        XCTAssertEqual(entries, [Self.noTab])
    }
}
