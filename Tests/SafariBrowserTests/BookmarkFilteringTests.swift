import XCTest
@testable import SafariBrowser

final class BookmarkFilteringTests: XCTestCase {
    // spectra-scenario: bookmark-filtering / Avoid redundant bookmark filtering / Avoid redundant bookmark filtering
    func testPredicatesPreserveOrderDuplicatesAndRawStrings() {
        let one = BookmarkEntry(folder: "台灣/ABC", title: "Cafe\u{301}", url: "https://one.example", isReadingList: true)
        let two = BookmarkEntry(folder: "XYZ", title: "Other", url: "https://two.example/ABC", isReadingList: false)
        let rows = [one, two, one]
        let needles: [String?] = [nil, "", "aBc", "台", "café", "two.example", "absent"]
        for folder in needles {
            for search in needles {
                let expected = rows.filter { item in
                    let folderOK = folder.map { item.folder.lowercased().contains($0.lowercased()) } ?? true
                    let textOK = search.map { item.title.lowercased().contains($0.lowercased())
                        || item.url.lowercased().contains($0.lowercased()) } ?? true
                    return folderOK && textOK
                }
                XCTAssertEqual(BookmarksCommand.filtered(rows, folder: folder, search: search), expected)
            }
        }
        let unchanged = BookmarksCommand.filtered(rows, folder: nil, search: nil)
        rows.withUnsafeBufferPointer { original in
            unchanged.withUnsafeBufferPointer { result in
                XCTAssertEqual(original.baseAddress, result.baseAddress)
            }
        }
    }
}
