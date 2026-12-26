import Foundation
import XCTest
@testable import SafariBrowser

/// #374: the hint of a `--profile` that matches no open window must know which listed entries carry a window id
/// from text the tool wrote, not from text a page can shape. The bracketed profile of an entry is parsed from the
/// window name, which for a window without a profile prefix is the page title.
final class ProfileMissHintLabelTests: XCTestCase {
    private static func window(_ index: Int, profile: String?, id: Int?) -> SafariBridge.WindowInfo {
        SafariBridge.WindowInfo(
            windowIndex: index, currentTabIndex: 1,
            tabs: [SafariBridge.TabInWindow(tabIndex: 1, url: "https://w\(index).example/1", title: "t", isCurrent: true)],
            profile: profile, windowID: id)
    }

    private func miss(in windows: [SafariBridge.WindowInfo],
                      file: StaticString = #filePath, line: UInt = #line) -> (entries: [String], hint: String) {
        do {
            _ = try SafariBridge.pickNativeTarget(.frontWindow, in: windows, profile: "Wrok")
            XCTFail("no window of the profile is open", file: file, line: line)
        } catch SafariBrowserError.documentNotFound(let pattern, let entries) {
            XCTAssertEqual(pattern, "(profile: \"Wrok\")", file: file, line: line)
            let text = SafariBrowserError.documentNotFound(pattern: pattern, availableDocuments: entries).localizedDescription
            return (entries, text.split(whereSeparator: \.isWhitespace).joined(separator: " "))
        } catch {
            XCTFail("\(error)", file: file, line: line)
        }
        return ([], "")
    }

    /// The id note is written before the bracketed profile, from numbers alone.
    func testTheIDNoteComesBeforeTheBracketedProfile() {
        let found = miss(in: [Self.window(1, profile: "Home", id: 101), Self.window(2, profile: nil, id: nil)])
        XCTAssertEqual(found.entries, [
            "window 1 (window id 101) [Home]: https://w1.example/1",
            "window 2 (no window id) [(no profile)]: https://w2.example/1",
        ])
    }

    /// A profile name that spells an id label: no entry has an id, so the hint must not offer `--window-id W`.
    // spectra-scenario: document-targeting / a profile name that spells an id label does not change the hint
    func testAProfileNameThatSpellsAnIDLabelDoesNotAddAnID() {
        let forged = "x] (window id 999): y"
        let found = miss(in: [Self.window(1, profile: forged, id: nil)])
        XCTAssertEqual(found.entries, ["window 1 (no window id) [\(forged)]: https://w1.example/1"])
        XCTAssertFalse(found.hint.contains("--window-id"), found.hint)
        XCTAssertFalse(found.hint.contains("lasts only while it is open"), found.hint)
        XCTAssertTrue(found.hint.contains("target a listed window with --window N without --profile"), found.hint)
    }

    /// The other direction: a profile name that spells `(no window id)` on an entry that has an id does not make
    /// the hint describe entries without one.
    func testAProfileNameThatSpellsNoWindowIDDoesNotRemoveTheID() {
        let forged = "x] (no window id): y"
        let found = miss(in: [Self.window(1, profile: forged, id: 101)])
        XCTAssertEqual(found.entries, ["window 1 (window id 101) [\(forged)]: https://w1.example/1"])
        XCTAssertTrue(found.hint.contains("use --window-id W with the id its entry names"), found.hint)
        XCTAssertFalse(found.hint.contains("(no window id) is targeted"), found.hint)
        XCTAssertFalse(found.hint.contains("carry no window id"), found.hint)
    }

    /// A profile name holding a line separator: the hint keeps both ways to retarget, each for its kind of entry.
    func testAProfileNameWithALineSeparatorKeepsBothWaysToRetarget() {
        for separator in ["\u{2028}", "\u{2029}", "\u{0085}", "\r", "\n", "\r\n"] {
            let name = separator.unicodeScalars.map { "U+" + String($0.value, radix: 16) }.joined(separator: " ")
            let mixed = miss(in: [Self.window(1, profile: "Ho\(separator)me", id: 101),
                                  Self.window(2, profile: "Wo\(separator)rk", id: nil)])
            XCTAssertTrue(mixed.hint.contains("To target a listed window whose entry names its id, use --window-id W with that id"),
                          "\(name): \(mixed.hint)")
            XCTAssertTrue(mixed.hint.contains("An entry that says (no window id) is targeted with --window N without --profile"),
                          "\(name): \(mixed.hint)")
            let ids = miss(in: [Self.window(1, profile: "Ho\(separator)me", id: 101)])
            XCTAssertTrue(ids.hint.contains("use --window-id W with the id its entry names"), "\(name): \(ids.hint)")
            XCTAssertFalse(ids.hint.contains("(no window id)"), "\(name): \(ids.hint)")
            let none = miss(in: [Self.window(2, profile: "Wo\(separator)rk", id: nil)])
            XCTAssertTrue(none.hint.contains("target a listed window with --window N without --profile"), "\(name): \(none.hint)")
            XCTAssertFalse(none.hint.contains("--window-id"), "\(name): \(none.hint)")
        }
    }
}
