import ArgumentParser
import Foundation
import XCTest
@testable import SafariBrowser

/// #371: the positional hint names `--tab-in-window M` only where an entry names a tab. The entries of a window
/// number out of range and of `--document N` beyond the last tab name windows, and `tabs`, which rejects
/// `--tab-in-window`, prints the hint of a window number that is not open.
final class WindowLevelMissHintTests: XCTestCase, @unchecked Sendable {
    private static func tab(_ index: Int, _ url: String, current: Bool) -> SafariBridge.TabInWindow {
        SafariBridge.TabInWindow(tabIndex: index, url: url, title: "t", isCurrent: current)
    }

    /// Safari window 1 is Home (id 101); windows 2 and 3 are Work (ids 303, 404).
    private static let windows = [
        SafariBridge.WindowInfo(windowIndex: 1, currentTabIndex: 1, tabs: [tab(1, "https://home.example/1", current: true)],
                                profile: "Home", windowID: 101),
        SafariBridge.WindowInfo(windowIndex: 2, currentTabIndex: 1,
                                tabs: [tab(1, "https://work.example/a1", current: true), tab(2, "https://work.example/a2", current: false)],
                                profile: "Work", windowID: 303),
        SafariBridge.WindowInfo(windowIndex: 3, currentTabIndex: 1, tabs: [tab(1, "https://work.example/b1", current: true)],
                                profile: "Work", windowID: 404),
    ]

    private func flat(_ text: String) -> String { text.split(whereSeparator: \.isWhitespace).joined(separator: " ") }

    private func miss(_ target: SafariBridge.TargetDocument, profile: String? = nil,
                      file: StaticString = #filePath, line: UInt = #line) -> (entries: [String], message: String) {
        do {
            _ = try SafariBridge.pickNativeTarget(target, in: Self.windows, profile: profile)
            XCTFail("\(target) must miss", file: file, line: line)
        } catch SafariBrowserError.documentNotFound(let pattern, let entries) {
            return (entries, flat(SafariBrowserError.documentNotFound(pattern: pattern, availableDocuments: entries).localizedDescription))
        } catch {
            XCTFail("\(target): \(error)", file: file, line: line)
        }
        return ([], "")
    }

    /// A window number out of range lists windows: the hint asks for `--window N` and names no tab flag.
    func testAWindowOutOfRangeAsksForAWindowOnly() {
        for target in [SafariBridge.TargetDocument.windowIndex(9), .windowTab(window: 9, tabInWindow: 1)] {
            let found = miss(target)
            XCTAssertEqual(found.entries, ["window 1: https://home.example/1", "window 2: https://work.example/a1",
                                           "window 3: https://work.example/b1"], "\(target)")
            XCTAssertTrue(found.message.contains("each entry above names a window, not a tab — target one with --window N"),
                          "\(target): \(found.message)")
            XCTAssertFalse(found.message.contains("--tab-in-window"), "\(target): \(found.message)")
            XCTAssertFalse(found.message.contains("each entry above shows its own coordinates"), "\(target): \(found.message)")
            XCTAssertFalse(found.message.contains("--document"), "\(target): \(found.message)")
        }
    }

    /// Under `--profile` these listings are labelled by the profile's own ordinal, which `--window N` takes there.
    func testAWindowOutOfRangeUnderAProfileAsksForAWindowOnly() throws {
        let found = miss(.windowIndex(9), profile: "Work")
        XCTAssertEqual(found.entries, ["window 1 (Safari window 2): https://work.example/a1",
                                       "window 2 (Safari window 3): https://work.example/b1"])
        XCTAssertTrue(found.message.contains("target one with --window N, the number after `window` in its entry"), found.message)
        XCTAssertTrue(found.message.contains("With --profile, N counts only that profile's windows"), found.message)
        XCTAssertFalse(found.message.contains("--tab-in-window"), found.message)
        // Copied as the hint says, with --profile still set, the number selects the window its entry shows.
        XCTAssertEqual(try SafariBridge.pickNativeTarget(.windowIndex(2), in: Self.windows, profile: "Work").windowIndex, 3)
    }

    /// `--document N` beyond the last tab lists windows too, and still says how `--document N` counts.
    func testADocumentOutOfRangeAsksForAWindowOnly() {
        let found = miss(.documentIndex(99))
        XCTAssertTrue(found.message.contains("each entry above names a window, not a tab — target one with --window N"), found.message)
        XCTAssertFalse(found.message.contains("--tab-in-window"), found.message)
        XCTAssertTrue(found.message.contains("can differ from the [N] shown above"), found.message)
    }

    /// Entries that name tabs keep the hint they had.
    func testATabOutOfRangeStillAsksForAWindowAndATab() {
        let found = miss(.windowTab(window: 2, tabInWindow: 99))
        XCTAssertEqual(found.entries, ["window 2 tab 1: https://work.example/a1", "window 2 tab 2: https://work.example/a2"])
        XCTAssertTrue(found.message.contains("each entry above shows its own coordinates — target one with --window N --tab-in-window M."),
                      found.message)
    }

    /// A listing that holds both kinds of entry (no producer builds one today) names the tab flag only for the
    /// entries that name a tab.
    func testAListingWithBothKindsOfEntryNamesTheTabFlagConditionally() {
        let hint = flat(SafariBrowserError.targetingHint(
            for: "window 9", listing: ["window 1: https://a.example/", "window 2 tab 1: https://b.example/"]))
        XCTAssertTrue(hint.contains("target one with --window N, adding --tab-in-window M where the entry names a tab"), hint)
    }

    /// A positional miss with no entry at all: a pattern that names a window only is told about `--window N` alone;
    /// one that names a tab, or a document, keeps the hint it had.
    func testANotesOnlyListingFollowsThePattern() {
        for listing in [[], ["(no such window)"]] {
            let window = flat(SafariBrowserError.targetingHint(for: "window 5", listing: listing))
            XCTAssertTrue(window.contains("no tab is listed above"), window)
            XCTAssertTrue(window.contains("then target a window with --window N."), window)
            XCTAssertFalse(window.contains("--tab-in-window"), window)
            for pattern in ["window 5 tab 2 (window has 0 tab(s))", "document 3"] {
                let other = flat(SafariBrowserError.targetingHint(for: pattern, listing: listing))
                XCTAssertTrue(other.contains("then target one with --window N --tab-in-window M."), "\(pattern): \(other)")
            }
        }
    }

    // MARK: `tabs` rejects --tab-in-window, so its misses do not name it

    private func tabsMiss(_ args: [String], on fake: FakeSafari,
                          file: StaticString = #filePath, line: UInt = #line) async -> String {
        do {
            let command = try TabsCommand.parse(args)
            try await fake.drive { try await command.run() }
            XCTFail("\(args) must miss", file: file, line: line)
        } catch let error as SafariBrowserError {
            guard case .documentNotFound = error else {
                XCTFail("\(args): \(error)", file: file, line: line)
                return ""
            }
            return flat(error.localizedDescription)
        } catch {
            XCTFail("\(args): \(error)", file: file, line: line)
        }
        return ""
    }

    func testTabsWithAWindowNumberThatIsNotOpenNamesOnlyFlagsTabsAccepts() async {
        let message = await tabsMiss(["--window", "9"], on: FakeSafari(windows: FakeSafari.workIsTwoAndThree))
        XCTAssertTrue(message.contains("target one with --window N"), message)
        XCTAssertFalse(message.contains("--tab-in-window"), message)
    }

    func testTabsWithAWindowNumberUnderAProfileThatIsNotOpenNamesOnlyFlagsTabsAccepts() async {
        let message = await tabsMiss(["--window", "9", "--profile", "Work"], on: FakeSafari(windows: FakeSafari.workIsTwoAndThree))
        XCTAssertTrue(message.contains("window 1 (Safari window 2): https://work.example/a1"), message)
        XCTAssertTrue(message.contains("target one with --window N"), message)
        XCTAssertFalse(message.contains("--tab-in-window"), message)
    }

    func testTabsWithAWindowNumberAndNoWindowNamesOnlyFlagsTabsAccepts() async {
        let message = await tabsMiss(["--window", "1"], on: FakeSafari(windows: []))
        XCTAssertTrue(message.contains("then target a window with --window N."), message)
        XCTAssertFalse(message.contains("--tab-in-window"), message)
    }
}
