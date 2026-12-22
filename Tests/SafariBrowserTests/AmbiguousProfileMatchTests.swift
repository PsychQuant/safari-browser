import Foundation
import XCTest
@testable import SafariBrowser

/// #370: under `--profile`, `ambiguousWindowMatch` lists Safari's own window numbers, which `--window N` does not
/// take with `--profile`. Each candidate names its window's id and the advice points at
/// `--window-id W --tab-in-window M`, as the `documentNotFound` listings do (#362).
final class AmbiguousProfileMatchTests: XCTestCase {
    private static func tab(_ index: Int, _ url: String, current: Bool) -> SafariBridge.TabInWindow {
        SafariBridge.TabInWindow(tabIndex: index, url: url, title: "t", isCurrent: current)
    }

    /// Safari window 1 is Home (id 101); windows 2 and 3 are Work (ids 303, 404), each with a plaud tab.
    private static func windows(workIDs: (Int?, Int?) = (303, 404)) -> [SafariBridge.WindowInfo] {
        [SafariBridge.WindowInfo(windowIndex: 1, currentTabIndex: 1,
                                 tabs: [tab(1, "https://web.plaud.ai/file/home", current: true)],
                                 profile: "Home", windowID: 101),
         SafariBridge.WindowInfo(windowIndex: 2, currentTabIndex: 1,
                                 tabs: [tab(1, "https://work.example/a1", current: true),
                                        tab(2, "https://web.plaud.ai/file/a", current: false)],
                                 profile: "Work", windowID: workIDs.0),
         SafariBridge.WindowInfo(windowIndex: 3, currentTabIndex: 1,
                                 tabs: [tab(1, "https://web.plaud.ai/file/b", current: true)],
                                 profile: "Work", windowID: workIDs.1)]
    }

    private func ambiguity(profile: String?, in windows: [SafariBridge.WindowInfo],
                           file: StaticString = #filePath, line: UInt = #line)
        -> (matches: [(windowIndex: Int, tabIndex: Int, url: String)], windowIDs: [Int?]?, text: String)
    {
        do {
            _ = try SafariBridge.pickNativeTarget(.urlMatch(.contains("plaud")), in: windows, profile: profile)
            XCTFail("two tabs match", file: file, line: line)
        } catch let error as SafariBrowserError {
            guard case .ambiguousWindowMatch(_, let matches, let windowIDs) = error else {
                XCTFail("expected ambiguousWindowMatch, got \(error)", file: file, line: line)
                return ([], nil, "")
            }
            let text = (error.errorDescription ?? "").split(whereSeparator: \.isWhitespace).joined(separator: " ")
            return (matches, windowIDs, text)
        } catch {
            XCTFail("\(error)", file: file, line: line)
        }
        return ([], nil, "")
    }

    /// Under `--profile` every candidate names its window's id, and the advice is `--window-id W --tab-in-window M`.
    func testCandidatesUnderProfileNameTheirWindowIDs() {
        let found = ambiguity(profile: "Work", in: Self.windows())
        XCTAssertEqual(found.matches.map(\.windowIndex), [2, 3])
        XCTAssertEqual(found.windowIDs, [303, 404])
        XCTAssertTrue(found.text.contains("[window 2 tab 2 (window id 303)] https://web.plaud.ai/file/a"), found.text)
        XCTAssertTrue(found.text.contains("[window 3 tab 1 (window id 404)] https://web.plaud.ai/file/b"), found.text)
        XCTAssertTrue(found.text.contains("Use --window-id W --tab-in-window M, with the window id and tab number listed above"),
                      found.text)
        XCTAssertFalse(found.text.contains("whatever number is listed"), found.text)
        XCTAssertFalse(found.text.contains("Use --window N --tab-in-window M"), found.text)
        // The Home window's plaud tab is not a candidate under --profile Work.
        XCTAssertFalse(found.text.contains("file/home"), found.text)
    }

    /// Candidates whose records carry no window id are marked so, and the advice drops `--profile` instead.
    func testCandidatesWithoutIDsUnderProfileAdviseWindowWithoutProfile() {
        let found = ambiguity(profile: "Work", in: Self.windows(workIDs: (nil, nil)))
        XCTAssertEqual(found.windowIDs, [nil, nil])
        XCTAssertTrue(found.text.contains("[window 2 tab 2 (no window id)] https://web.plaud.ai/file/a"), found.text)
        XCTAssertTrue(found.text.contains("Use --window N --tab-in-window M without --profile"), found.text)
        XCTAssertFalse(found.text.contains("Use --window-id W"), found.text)
    }

    /// One candidate with an id and one without: each kind gets its own way out.
    func testMixedCandidatesUnderProfileNameBothWays() {
        let found = ambiguity(profile: "Work", in: Self.windows(workIDs: (303, nil)))
        XCTAssertEqual(found.windowIDs, [303, nil])
        XCTAssertTrue(found.text.contains("[window 2 tab 2 (window id 303)]"), found.text)
        XCTAssertTrue(found.text.contains("[window 3 tab 1 (no window id)]"), found.text)
        XCTAssertTrue(found.text.contains("Target a candidate that names a window id with --window-id W --tab-in-window M"),
                      found.text)
        XCTAssertTrue(found.text.contains("one marked (no window id) with --window N --tab-in-window M without --profile"),
                      found.text)
    }

    /// Without `--profile` the candidates and the advice are what they were.
    func testCandidatesWithoutProfileAreUnchanged() {
        let found = ambiguity(profile: nil, in: Self.windows())
        XCTAssertNil(found.windowIDs)
        XCTAssertEqual(found.matches.map(\.windowIndex), [1, 2, 3])
        XCTAssertTrue(found.text.contains("[window 1 tab 1] https://web.plaud.ai/file/home"), found.text)
        XCTAssertFalse(found.text.contains("window id"), found.text)
        XCTAssertTrue(found.text.contains(
            "Use --window N --tab-in-window M, with the window and tab numbers listed above, to target a specific tab by position"),
            found.text)
    }

    /// `--first-match` still recovers from the ambiguity under `--profile`.
    func testFirstMatchStillRecoversUnderProfile() throws {
        let resolved = try SafariBridge.resolveNativeTargetInWindows(
            .urlMatch(.contains("plaud")), windows: Self.windows(), firstMatch: true, warnWriter: { _ in }, profile: "Work")
        XCTAssertEqual(resolved.windowIndex, 2)
    }
}
