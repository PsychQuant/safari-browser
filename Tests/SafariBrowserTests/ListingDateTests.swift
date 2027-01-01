import XCTest
@testable import SafariBrowser

final class ListingDateTests: XCTestCase {
    // spectra-scenario: listing-dates / Per-listing date formatting / Per-listing date formatting
    func testRepeatedDatesMissingDatesAndSeparateTimeZones() throws {
        let epoch = Date(timeIntervalSince1970: 0)
        let pdfs = [epoch, nil, epoch, nil].enumerated().map { i, date in
            TemporaryPDF(folder: "docs", name: "item-\(i).pdf", url: URL(fileURLWithPath: "/unused"), size: 9, date: date)
        }
        for (hours, stamp) in [(8, "1970-01-01 08:00"), (-5, "1969-12-31 19:00"), (0, "1970-01-01 00:00")] {
            let zone = try XCTUnwrap(TimeZone(secondsFromGMT: hours * 3600))
            let rows = PDFCacheFormat.temporaryListing(pdfs, limit: 3, timeZone: zone).rows
            XCTAssertEqual(rows, [
                "[1]  \(stamp)  item-0.pdf  docs  9 B",
                "[2]  (no date)  item-1.pdf  docs  9 B",
                "[3]  \(stamp)  item-2.pdf  docs  9 B"
            ])
        }
        let data = try PDFCacheFormat.temporaryListingJSON(pdfs, limit: 3)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [[String: Any]])
        let reference = ISO8601DateFormatter()
        reference.timeZone = .current
        XCTAssertEqual(json.count, 3)
        XCTAssertEqual(json.compactMap { $0["modified"] as? String }, Array(repeating: reference.string(from: epoch), count: 2))
        XCTAssertTrue(json[1]["modified"] is NSNull)
    }
}
