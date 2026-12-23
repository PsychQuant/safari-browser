import XCTest
@testable import SafariBrowser

/// #369: text-mode `documents` and `tabs` print page-controlled text (tab titles, and in
/// `documents` the profile parsed from the window name) escaped the way the local-data
/// commands escape theirs, so a page cannot print a line or a column that looks like a real
/// row. `--json` keeps the text as Safari returned it.
final class ListingTextEscapingTests: XCTestCase {
    /// Every line break the issue names, the enumeration separators of #355, a TAB, and a
    /// forged `documents` row and `tabs` row after them.
    private let forged = "Real\n[9] * w1.t1  https://evil.test — Fake\r\u{85}\u{2028}\u{2029}\u{1D}\u{1E}\t9\tFake\thttps://evil.test"

    private func hasControlOrLineBreak(_ text: String) -> Bool {
        text.unicodeScalars.contains {
            $0.value < 32 || (127...159).contains($0.value) || [0x2028, 0x2029].contains($0.value)
        }
    }

    func testDocumentsTitleCannotStartALineOrAColumn() {
        let documents = [
            SafariBridge.DocumentInfo(index: 1, window: 1, tabInWindow: 1, title: forged,
                                      url: "https://real.test/", isCurrent: true),
        ]
        let lines = DocumentsCommand.formatText(documents)
        XCTAssertEqual(lines.count, 1)
        let line = lines[0]
        XCTAssertFalse(hasControlOrLineBreak(line), line)
        XCTAssertEqual(line.components(separatedBy: " — ").count, 2, line)
        XCTAssertFalse(line.contains("  https://evil.test"), line)
        XCTAssertTrue(line.hasPrefix("[1] * w1.t1  https://real.test/ — Real\\n[9] * w1.t1"), line)
        XCTAssertTrue(line.contains("\\r\\u{85}\\u{2028}\\u{2029}\\u{1D}\\u{1E}\\t9\\tFake"), line)
    }

    /// A default-profile window's name is its page title, so the `[profile]` column is page text
    /// too (#364): a title holding ` — ` claims a profile.
    func testDocumentsProfileFromAWindowNameCannotStartALineOrAColumn() throws {
        let windows = try SafariBridge.decodeWindowEnumeration(
            #"{{1, 7, "Fake]  https://evil.test\#n[9] * w1.t1  [Work — Real", 1, {"https://real.test/"}, {"Real"}}}"#)
        let documents = SafariBridge.flattenWindowsToDocuments(windows)
        let profile = try XCTUnwrap(documents.first?.profile)
        XCTAssertTrue(profile.contains("\n"), "fixture must reach the formatter with a raw line break")
        let lines = DocumentsCommand.formatText(documents)
        XCTAssertEqual(lines.count, 1)
        XCTAssertFalse(hasControlOrLineBreak(lines[0]), lines[0])
        XCTAssertFalse(lines[0].contains("  https://evil.test"), lines[0])
        XCTAssertTrue(lines[0].hasSuffix("  https://real.test/ — Real"), lines[0])
    }

    func testTabsTitleCannotStartALineOrAColumn() {
        let tabs = [SafariBridge.TabInfo(index: 1, title: forged, url: "https://real.test/", windowID: 71)]
        let lines = TabsCommand.formatText(tabs, observation: .unavailable(reason: "disabled"))
        XCTAssertEqual(lines.count, 1)
        let line = lines[0]
        let fields = line.components(separatedBy: "\t")
        XCTAssertEqual(fields.count, 3, line)
        // The row's own TABs separate its fields; no field holds a control or a line break.
        for field in fields { XCTAssertFalse(hasControlOrLineBreak(field), line) }
        XCTAssertEqual(fields[0], "1")
        XCTAssertEqual(fields[2], "https://real.test/")
        XCTAssertTrue(fields[1].hasPrefix("Real\\n[9] * w1.t1"), line)
        XCTAssertTrue(fields[1].hasSuffix("\\t9\\tFake\\thttps://evil.test"), line)
    }

    func testOrdinaryTitlesPrintAsBefore() {
        let documents = [
            SafariBridge.DocumentInfo(index: 1, window: 1, tabInWindow: 1, title: "台灣 😀 café",
                                      url: "https://a.test/", isCurrent: true, profile: "工作"),
        ]
        XCTAssertEqual(DocumentsCommand.formatText(documents), ["[1] * w1.t1  [工作]  https://a.test/ — 台灣 😀 café"])
        let tabs = [SafariBridge.TabInfo(index: 2, title: "Project — Q1  draft", url: "https://a.test/")]
        XCTAssertEqual(TabsCommand.formatText(tabs, observation: .unavailable(reason: "disabled")),
                       ["2\tProject — Q1  draft\thttps://a.test/"])
    }

    // spectra-scenario: window-enumeration / a title that holds a forged record / the row of documents --json
    func testJSONKeepsTitlesAndProfilesUnchanged() {
        let documents = [
            SafariBridge.DocumentInfo(index: 1, window: 1, tabInWindow: 1, title: forged,
                                      url: "https://real.test/", isCurrent: true, profile: forged, windowID: 7),
        ]
        let observation = WindowDialogObservation.unavailable(reason: "disabled")
        let rows = DocumentsCommand.jsonRows(documents, observation: observation)
        XCTAssertEqual(rows[0]["title"] as? String, forged)
        XCTAssertEqual(rows[0]["profile"] as? String, forged)
        XCTAssertEqual(rows.count, 1)
        XCTAssertEqual(rows[0].keys.sorted(), ["blocking_dialog", "index", "is_current", "profile", "tab_in_window", "title", "url", "visibility", "window", "window_id"])
        let tabs = [SafariBridge.TabInfo(index: 1, title: forged, url: "https://real.test/", windowID: 7)]
        XCTAssertEqual(TabsCommand.jsonRows(tabs, observation: observation)[0]["title"] as? String, forged)
    }
}
