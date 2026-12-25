import XCTest
@testable import SafariBrowser

/// #180 (b): `listAllWindowsScript` read every tab's URL and name with two
/// Apple events per tab — ~218 events for 109 tabs, 2.6–4.9 s standalone.
/// `URL of every tab of window w` / `name of every tab of window w` return
/// the same values in two events per window (0.5–1.0 s, identical output).
/// These tests pin the batched shape structurally, the same way
/// `ZeroTabWindowGuardTests` pins the 0-tab guard and the wire format —
/// live execution stays E2E-only.
final class WindowEnumerationBatchingTests: XCTestCase {

    func testEnumerationReadsTabURLsAndNamesInBatchesPerWindow() {
        let s = SafariBridge.listAllWindowsScript
        // #379: the batched reads name the window by the id read first.
        XCTAssertTrue(s.contains("URL of every tab of window id winID"),
                      "hot path must read all URLs of a window in one Apple event")
        XCTAssertTrue(s.contains("name of every tab of window id winID"),
                      "hot path must read all names of a window in one Apple event")
    }

    func testPerTabReadsSurviveOnlyInsideTheErrorFallback() throws {
        // The batched reads keep a per-tab fallback (a tab mid-load or a
        // ghost tab could make the whole-window read raise). That fallback
        // must be the ONLY place per-tab reads remain: any occurrence before
        // the fallback would mean the hot path is still O(tabs). #379: this
        // holds in both reading branches, the window read by its id and the
        // window read by position because Safari answered `missing value`
        // for its id.
        let s = SafariBridge.listAllWindowsScript
        let byID = try lines(s, from: "else if tabCount > 0 then", to: "else")
        let positional = try lines(s, from: "if tabCount > 0 and winID is missing value then",
                                   to: "else if tabCount > 0 then")
        let branches = [("window id winID", byID), ("window w", positional)]
        for (ref, branch) in branches {
            let onError = try XCTUnwrap(branch.firstIndex(of: "if not stable then"),
                                        "\(ref): batched reads need a fallback to the per-tab loop")
            XCTAssertTrue(branch.contains("set urls to URL of every tab of \(ref)"), ref)
            for needle in ["URL of tab t of \(ref)", "name of tab t of \(ref)"] {
                XCTAssertEqual(s.components(separatedBy: needle).count - 1, 1,
                               "expected exactly one fallback read of `\(needle)`")
                let at = try XCTUnwrap(branch.firstIndex { $0.contains(needle) }, needle)
                XCTAssertGreaterThan(at, onError, "`\(needle)` appears before the fallback — hot path is still per-tab")
            }
        }
    }

    func testBatchedReadFallsBackWhenListLengthDisagreesWithTabCount() {
        // A tab closed between `count of tabs` and `every tab` shortens the
        // list; indexing `item t` past its end would raise mid-enumeration.
        // The script must detect the mismatch and refill per tab (which then
        // fails on the exact tab, as it did before #180) rather than trust
        // a list that no longer lines up with `tabCount`.
        let s = SafariBridge.listAllWindowsScript
        XCTAssertTrue(s.contains("count of urls"), "no length check against tabCount for the batched URL list")
        XCTAssertTrue(s.contains("count of names"), "no length check against tabCount for the batched name list")
    }

    func testEmissionStillComesFromASingleSiteOverTheLists() {
        // The fallback must refill the SAME lists, not add a second emission
        // loop — ZeroTabWindowGuardTests pins exactly two emission sites
        // (window record + shell record) as the script↔decoder contract.
        // #355: the window record carries the batched lists themselves; no
        // per-tab loop builds anything out of a tab's URL or name.
        let s = SafariBridge.listAllWindowsScript
        let emissions = s.components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { $0.hasPrefix("set end of output to {w,") }
        // #379: three sites — the window read by id, the window read by
        // position (its id was `missing value`), and the shell record.
        XCTAssertEqual(emissions.count, 3)
        XCTAssertEqual(emissions.filter { $0 == "set end of output to {w, winID, winName, currentIdx, urls, names}" }.count, 2,
                       "both window records must carry the URL and name lists: \(emissions)")
        XCTAssertTrue(emissions.contains("set end of output to {w, winID, winName, currentIdx, urls, names}"),
                      "the window record must carry the batched URL and name lists: \(emissions)")
        XCTAssertFalse(s.contains("item t of urls") || s.contains("item t of names"),
                       "#355: no per-tab step may read a tab's URL or name out of the lists")
    }

    func testThePageTextIsNeverJoinedOrTouchedCharacterByCharacter() {
        // #355: titles, window names and URLs travel only as AppleScript text
        // values inside the returned list. No separator characters, no
        // concatenation into an output string, no per-character handler.
        let s = SafariBridge.listAllWindowsScript
        for needle in ["character id", "text item delimiters", "& GS &", "& RS", "ignoring diacriticals", "set output to output"] {
            XCTAssertFalse(s.contains(needle), "the enumeration script must not contain `\(needle)`")
        }
        XCTAssertTrue(s.contains("set output to {}"), "the result is a list that starts empty (no windows → {})")
        XCTAssertTrue(s.contains("return output"))
        XCTAssertFalse(s.contains("return \"\""), "no windows must be `{}`, not an empty text")
    }

    func testBatchedURLsAreReReadSoAReorderCannotPairAURLWithAnotherTabsTitle() {
        // Verify R2: URLs and names come from two Apple events. A same-count
        // change between them (close one tab, open another; drag a tab) passes
        // a length check but pairs a URL with a different tab's title. The URL
        // list is read again after the names and must match the first read.
        let s = SafariBridge.listAllWindowsScript
        XCTAssertTrue(s.contains("set urls2 to URL of every tab of window id winID"), s)
        XCTAssertTrue(s.contains("urls = urls2"), "the re-read must be compared with the first read")
        XCTAssertTrue(s.contains("considering case"), "URL comparison must be case-sensitive")
    }

    /// The statements between `start` and the first later line equal to `end`, trimmed, one per line.
    private func lines(_ s: String, from start: String, to end: String) throws -> [String] {
        let all = s.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        let first = try XCTUnwrap(all.firstIndex(of: start), "missing `\(start)`")
        let last = try XCTUnwrap(all[(first + 1)...].firstIndex(of: end), "missing `\(end)` after `\(start)`")
        return Array(all[(first + 1)..<last])
    }

    func testTheWindowIDIsReadFirstAndTheIDBranchNeverNamesTheWindowByPosition() throws {
        // #379 item 1: read by position, a window raised between two reads
        // paired one window's id with another's name (its profile) or tabs.
        // The id comes first; inside the loop, before the reading branches,
        // `window w` is used only to read the id and, for a window whose id
        // could not be read, its tab count.
        let s = SafariBridge.listAllWindowsScript
        let loop = s.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        let start = try XCTUnwrap(loop.firstIndex(of: "repeat with w from 1 to windowCount"))
        let firstRead = try XCTUnwrap(loop[start...].firstIndex { !$0.hasPrefix("--") && $0.contains(" of window ") })
        XCTAssertEqual(loop[firstRead], "set winID to id of window w",
                       "the first read in the loop must be the window's id")
        XCTAssertTrue(s.contains("set tabCount to count of tabs of window id winID"), s)

        let idBranch = try lines(s, from: "else if tabCount > 0 then", to: "else")
        XCTAssertFalse(idBranch.isEmpty)
        for line in idBranch where !line.hasPrefix("--") {
            XCTAssertFalse(line.contains("window w"),
                           "the window-id branch must name the window by its id, not its position: \(line)")
        }
        XCTAssertTrue(idBranch.contains("set winName to name of window id winID"), idBranch.joined(separator: "\n"))
        XCTAssertTrue(idBranch.contains("set currentIdx to index of current tab of window id winID"),
                      idBranch.joined(separator: "\n"))
    }

    func testAWindowWithoutAnIDIsReadByPositionWithTheSameBatchedGuard() throws {
        // #379 item 1: a window whose id Safari answered as `missing value`
        // has no id to name it by. That branch, and only it, reads by
        // position, and it reads as before #379: the batched reads and the
        // guard of the window read by its id, line for line, with `window w`
        // in place of `window id winID` (window-enumeration spec,
        // requirement 1).
        let s = SafariBridge.listAllWindowsScript
        let positional = try lines(s, from: "if tabCount > 0 and winID is missing value then",
                                   to: "else if tabCount > 0 then")
        let byID = try lines(s, from: "else if tabCount > 0 then", to: "else")
        XCTAssertEqual(positional.filter { !$0.hasPrefix("--") }.prefix(5),
                       ["set got to missing value", "repeat with reading from 1 to 3", "try", "set winName to name of window w", "set currentIdx to index of current tab of window w"],
                       "the current tab is read inside the guard (#85), after the name (#364)")
        XCTAssertFalse(positional.contains { $0.contains("window id") }, positional.joined(separator: "\n"))
        func guardBlock(_ branch: [String]) throws -> [String] {
            let start = try XCTUnwrap(branch.firstIndex(of: "set stable to false"))
            let fallback = try XCTUnwrap(branch[start...].firstIndex(of: "if not stable then"))
            let end = try XCTUnwrap(branch[fallback...].firstIndex(of: "end if"))
            return Array(branch[start...end])
        }
        let positionalGuard = try guardBlock(positional)
        XCTAssertEqual(positionalGuard.count, 22, positionalGuard.joined(separator: "\n"))
        XCTAssertEqual(positionalGuard,
                       try guardBlock(byID).map { $0.replacingOccurrences(of: "window id winID", with: "window w") })
    }

    func testAWindowWithTabsWhoseIDReadRaisedIsReadAgainWithoutTry() throws {
        // #379 item 1: the first id read sits in `try` so a 0-tab ghost window
        // cannot fail the enumeration. A window with tabs reads its id again
        // outside `try`, so a read that raises still fails the enumeration as
        // before #379 instead of quietly falling back to positions; an id
        // read that way recounts the tabs by the id, so the count and the
        // tabs come from one window. Wrapping any of these lines in `try`
        // changes the lines and fails this test.
        let s = SafariBridge.listAllWindowsScript
        let guarded = try lines(s, from: "if tabCount > 0 then", to: "end if")
        XCTAssertEqual(guarded, [
            "if winID is missing value then",
            "set winID to id of window w",
            "if winID is not missing value then set tabCount to count of tabs of window id winID",
        ])
    }

    func testTheShellRecordReadsTheNameByTheIDWhenItHasOne() throws {
        // #379 item 1: a 0-tab window with an id reads its name, and so its
        // profile, by the id; only a window without one reads it by position.
        let s = SafariBridge.listAllWindowsScript
        XCTAssertEqual(s.components(separatedBy: "set winName to name of window id winID").count - 1, 2,
                       "the window read by id and the shell record both read the name by the id")
        XCTAssertEqual(s.components(separatedBy: "set winName to name of window w").count - 1, 2,
                       "only the positional window and the id-less shell record read the name by position")
    }

    func testTheEnumerationScriptCompiles() {
        // Compile only (no Safari is asked for anything): catches a record
        // literal or `set end of` that AppleScript would reject.
        var error: NSDictionary?
        let ok = NSAppleScript(source: SafariBridge.listAllWindowsScript)?.compileAndReturnError(&error) ?? false
        XCTAssertTrue(ok, "listAllWindowsScript does not compile: \(String(describing: error))")
    }
}
