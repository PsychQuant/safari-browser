import XCTest
@testable import SafariBrowser

final class DownloadSelectionTests: XCTestCase {
    // spectra-scenario: download-selection / Deferred download presentation / Deferred download presentation
    func testEveryLimitMatchesFullStableOrdering() throws {
        let url = URL(fileURLWithPath: "/unused")
        var rows = [[String: Any]]()
        for i in 0..<400 {
            var row: [String: Any] = ["DownloadEntryPath": "/downloads/項目-\(i)", "DownloadEntryURL": "https://example.test/\(i)"]
            if !i.isMultiple(of: 5) { row["DownloadEntryDateAddedKey"] = Date(timeIntervalSince1970: Double(i * 31 % 23)) }
            rows.append(row)
        }
        let all = rows.compactMap { DownloadsCommand.parse($0) }.sorted {
            ($0.date ?? .distantPast) > ($1.date ?? .distantPast)
        }
        rows.append(["DownloadEntryPath": "  "])
        let data = try PropertyListSerialization.data(fromPropertyList: ["DownloadHistory": rows], format: .binary, options: 0)
        for limit in [1, 3, 50, 100, 101, 330, 400, Int.max] {
            let errors = JSCommandRoundTripTests.FDCapture(STDERR_FILENO)
            errors.start()
            let actual: [DownloadEntry]
            do { actual = try DownloadsCommand.entries(in: data, sourceURL: url, limit: limit) }
            catch { _ = errors.stop(); throw error }
            let message = errors.stop()
            XCTAssertTrue(message.contains("DownloadHistory[400]"))
            XCTAssertEqual(actual, Array(all.prefix(limit)))
        }
    }
}
