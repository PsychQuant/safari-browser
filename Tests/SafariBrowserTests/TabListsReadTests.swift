import Foundation
import XCTest
@testable import SafariBrowser

/// #265: `tabs` read a window's tabs with 1 + 2N AppleScript runs for N tabs (`count of tabs`, then
/// `name of tab i` and `URL of tab i` each in a run of its own; one `osascript` process or one daemon request
/// each), the per-tab shape #180 took out of the window enumeration. It now reads them in one run, with the
/// enumeration's guard, and the answer is a list read in AppleScript source form (#355).
///
/// No Safari is involved: a fake runner counts the runs and answers both the old reads and the new script from
/// one model of a window, the script is only compiled, and its reply shape runs through the real `osascript`
/// with literal values. How much faster `tabs` is on a real Safari is not measured here.
final class TabListsReadTests: XCTestCase, @unchecked Sendable {

    /// A window of `count` tabs as Safari would report it: titles with the surrounding whitespace the per-tab
    /// reads trimmed, and characters that separate nothing in source form.
    private struct Window {
        let ref: String
        let urls: [String]
        let titles: [String]
        init(ref: String, count: Int) {
            self.ref = ref
            urls = (1...count).map { "https://tabs.example/\($0)?q=\"x\"\\y" }
            titles = (1...count).map { "  Title \($0), {\"a\"}\u{1D}\u{1E}\n" }
        }
    }

    /// A runner that answers the window's reads the way Safari would, old and new, and counts every run.
    private func runner(for window: Window, runs: ExecSubprocessOutputTests.Output) -> DaemonRequestContext.AppleScriptRunner {
        return { script in
            runs.append(script + "\u{0}")
            if script.contains("get id of window 1") { return "42" }
            if FakeTabLists.windowRef(in: script) == window.ref {
                return FakeTabLists.sourceForm(urls: window.urls, titles: window.titles)
            }
            if script == FakeTabLists.countScript(window.ref) { return "\(window.urls.count)" }
            for tab in window.urls.indices {
                if script == FakeTabLists.nameScript(tab: tab + 1, window.ref) { return window.titles[tab] }
                if script == FakeTabLists.urlScript(tab: tab + 1, window.ref) { return window.urls[tab] }
            }
            throw SafariBrowserError.appleScriptFailed("unexpected script")
        }
    }

    private func scripts(_ runs: ExecSubprocessOutputTests.Output) -> [String] {
        runs.text.split(separator: "\u{0}", omittingEmptySubsequences: false).dropLast().map(String.init)
    }

    private func assertRows(_ rows: [SafariBridge.TabInfo], _ window: Window, windowID: Int?,
                            file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(rows.map(\.index), Array(1...window.urls.count), file: file, line: line)
        XCTAssertEqual(rows.map(\.title), window.titles.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) },
                       file: file, line: line)
        XCTAssertEqual(rows.map(\.url), window.urls, file: file, line: line)
        XCTAssertTrue(rows.allSatisfy { $0.windowID == windowID }, file: file, line: line)
    }

    func testAWindowWithManyTabsIsReadInOneRun() async throws {
        let window = Window(ref: "window id 42", count: 50)
        let runs = ExecSubprocessOutputTests.Output()
        let context = DaemonRequestContext(probe: { _ in .clear }, environment: [:])
        let rows = try await DaemonRequestContext.$current.withValue(context) {
            try await DaemonRequestContext.$appleScriptRunner.withValue(runner(for: window, runs: runs)) {
                try await SafariBridge.listTabs(in: .init(windowIndex: 3, tabIndexInWindow: nil, windowID: 42), probeDialog: false)
            }
        }
        XCTAssertEqual(scripts(runs).count, 1, "50 tabs took \(scripts(runs).count) runs")
        XCTAssertEqual(scripts(runs).first, SafariBridge.tabListsScript(windowRef: "window id 42"))
        assertRows(rows, window, windowID: 42)
    }

    /// `tabs` with no flag reads the front window's id, then its tabs: two runs whatever the tab count.
    func testTheFrontWindowIsReadInTwoRunsWhateverItsTabCount() async throws {
        for count in [1, 7, 109] {
            let window = Window(ref: "window id 42", count: count)
            let runs = ExecSubprocessOutputTests.Output()
            let rows = try await DaemonRequestContext.$appleScriptRunner.withValue(runner(for: window, runs: runs)) {
                try await SafariBridge.listTabs(probeDialog: false)
            }
            XCTAssertEqual(scripts(runs).count, 2, "\(count) tabs")
            assertRows(rows, window, windowID: 42)
        }
    }

    /// The rows are the ones the per-tab reads gave: the same model answered through `FakeTabLists.perTab`
    /// (which builds the answer from the old reads) and directly give the same titles, URLs and indices.
    func testTheRowsAreTheOnesThePerTabReadsGave() async throws {
        let window = Window(ref: "window 3", count: 5)
        let direct = try await DaemonRequestContext.$appleScriptRunner.withValue(runner(for: window, runs: .init())) {
            try await SafariBridge.listTabs(in: .init(windowIndex: 3, tabIndexInWindow: nil, windowID: nil), probeDialog: false)
        }
        let model = runner(for: window, runs: .init())
        let perTab = try await DaemonRequestContext.$appleScriptRunner.withValue(FakeTabLists.perTab({ script in
            XCTAssertNil(FakeTabLists.windowRef(in: script), "the per-tab path must not see the new script")
            return try await model(script)
        })) {
            try await SafariBridge.listTabs(in: .init(windowIndex: 3, tabIndexInWindow: nil, windowID: nil), probeDialog: false)
        }
        assertRows(direct, window, windowID: nil)
        assertRows(perTab, window, windowID: nil)
    }

    // MARK: - the answer

    func testMissingValueReadsAsEmptyAndNoTabsAsNoRows() throws {
        let rows = try SafariBridge.decodeTabLists(#"{{"https://a.example/", missing value}, {missing value, " B "}}"#,
                                                   windowRef: "window id 7", windowID: 7)
        XCTAssertEqual(rows.map(\.url), ["https://a.example/", ""])
        XCTAssertEqual(rows.map(\.title), ["", "B"])
        XCTAssertEqual(rows.map(\.index), [1, 2])
        XCTAssertEqual(try SafariBridge.decodeTabLists("{{}, {}}", windowRef: "front window", windowID: nil).count, 0)
    }

    func testAnAnswerTheScriptCannotProduceFailsAndTheErrorDoesNotQuoteIt() {
        let secret = "https://secret.example/?token=SECRET"
        let answers = [
            "", "0", "3", "{}", "{{}}", "{{}, {}, {}}", "{\"\(secret)\", \"t\"}", "{{\"\(secret)\"}, {}}",
            "{{\"\(secret)\"}, {7}}", "{{7}, {\"\(secret)\"}}", "{{\"\(secret)\"}, {\"t\"}", "missing value",
        ]
        for answer in answers {
            XCTAssertThrowsError(try SafariBridge.decodeTabLists(answer, windowRef: "window id 4711", windowID: 4711),
                                 answer.debugDescription) { error in
                guard case SafariBrowserError.appleScriptFailed(let message) = error else {
                    return XCTFail("expected appleScriptFailed, got \(error)")
                }
                XCTAssertTrue(message.contains("window id 4711"), message)
                XCTAssertFalse(message.contains("SECRET"), message)
                XCTAssertFalse(message.contains("secret.example"), message)
                XCTAssertFalse(SafariBridge.isObjectNotFound(message), message)
            }
        }
    }

    /// The reply shape, `{urls, names}`, built from literals of every kind the script returns and run through the
    /// real `osascript -s s` and through the daemon's conversion.
    func testTheReplyShapeRunByOsascriptDecodesToTheSameRows() throws {
        let script = """
            set u to {"https://a.example/?q=\\"x\\"\\\\y", missing value, "https://b.example/x" & (character id 29) & "y"}
            set n to {"  A {\\"b\\"}, c" & (character id 30) & "d" & linefeed, "", missing value}
            return {u, n}
            """
        let text = try AppleScriptSourceFormRenderTests.osascriptSourceForm(script)
        let rows = try SafariBridge.decodeTabLists(text, windowRef: "window id 1", windowID: 1)
        XCTAssertEqual(rows.map(\.url), ["https://a.example/?q=\"x\"\\y", "", "https://b.example/x\u{1D}y"])
        XCTAssertEqual(rows.map(\.title), ["A {\"b\"}, c\u{1E}d", "", ""])
        XCTAssertEqual(try AppleScriptSourceFormRenderTests.renderedSourceForm(script), text,
                       "the daemon's conversion and osascript must agree")
        let empty = try AppleScriptSourceFormRenderTests.osascriptSourceForm("return {{}, {}}")
        XCTAssertEqual(try SafariBridge.decodeTabLists(empty, windowRef: "front window", windowID: nil).count, 0)
    }

    // MARK: - the script

    func testTheScriptCompilesForEveryWindowReference() {
        for ref in ["window id 4711", "window 3", "front window"] {
            var error: NSDictionary?
            let ok = NSAppleScript(source: SafariBridge.tabListsScript(windowRef: ref))?.compileAndReturnError(&error) ?? false
            XCTAssertTrue(ok, "tabListsScript(\(ref)) does not compile: \(String(describing: error))")
        }
    }

    /// The batched read and its guard are the window enumeration's (#180 verify R2), line for line, with the
    /// window reference in place of `window id winID` (#379), or of `window w` in the enumeration's branch
    /// for a window without an id: both lists checked against the tab count, the URLs read again and
    /// compared case-sensitively, two attempts, then one tab at a time.
    func testTheGuardIsTheWindowEnumerationsLineForLine() throws {
        /// Every block from `set stable to false` to the `end if` that closes its per-tab fallback, without
        /// indentation.
        func guardBlocks(_ script: String) throws -> [[String]] {
            let all = script.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
            var blocks: [[String]] = []
            var cursor = all.startIndex
            while let start = all[cursor...].firstIndex(of: "set stable to false") {
                let fallback = try XCTUnwrap(all[start...].firstIndex(of: "if not stable then"))
                let end = try XCTUnwrap(all[fallback...].firstIndex(of: "end if"))
                blocks.append(Array(all[start...end]))
                cursor = end + 1
            }
            return blocks
        }
        let ref = "window id 4711"
        let enumeration = try guardBlocks(SafariBridge.listAllWindowsScript)
        let read = try XCTUnwrap(guardBlocks(SafariBridge.tabListsScript(windowRef: ref)).first)
        XCTAssertEqual(enumeration.count, 2, "the window read by position and the window read by its id")
        for block in enumeration {
            XCTAssertEqual(block.count, 22, block.joined(separator: "\n"))
            XCTAssertEqual(read, block.map {
                $0.replacingOccurrences(of: "window id winID", with: ref).replacingOccurrences(of: "window w", with: ref)
            })
        }
        XCTAssertTrue(read.contains("set urls2 to URL of every tab of \(ref)"), read.joined(separator: "\n"))
    }

    func testPerTabReadsAreOnlyTheFallbackAndThePageTextIsNeverJoined() throws {
        let s = SafariBridge.tabListsScript(windowRef: "window 3")
        let fallback = try XCTUnwrap(s.range(of: "if not stable then"))
        for needle in ["URL of tab t of window 3", "name of tab t of window 3"] {
            var found: [Range<String.Index>] = []
            var cursor = s.startIndex
            while let range = s.range(of: needle, range: cursor..<s.endIndex) {
                found.append(range)
                cursor = range.upperBound
            }
            XCTAssertEqual(found.count, 1, needle)
            XCTAssertTrue(found.allSatisfy { $0.lowerBound > fallback.lowerBound }, needle)
        }
        for needle in ["character id", "text item delimiters", " & "] {
            XCTAssertFalse(s.contains(needle), "the tab read must not contain `\(needle)`")
        }
        XCTAssertTrue(s.contains("if (count of windows) = 0 then return {{}, {}}"), s)
        XCTAssertTrue(s.hasSuffix("return {urls, names}\nend tell"), s)
    }
}
