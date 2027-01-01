import Foundation
import XCTest
@testable import SafariBrowser

final class LocalValidationTests: XCTestCase {
    // spectra-scenario: local-record-validation / Efficient local record validation / Efficient local record validation
    func testDatesMatchCalendarAtExtremesAndInCommonRange() throws {
        let first = -62_135_596_800.0, end = 253_402_300_800.0
        let boundaries = [first, 0.0, end - 2 * 86_400, end]
        let seconds = boundaries.flatMap { t in [-86_400.0, -1, 0, 1, 86_400].map { t + $0 } }
            + [.infinity, -.infinity, .nan, 1_600_000_000]
        for name in ["UTC", "Pacific/Kiritimati", "Pacific/Pago_Pago", "Asia/Kathmandu", "America/New_York"] {
            let zone = try XCTUnwrap(TimeZone(identifier: name))
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = zone
            for instant in seconds {
                let date = Date(timeIntervalSince1970: instant)
                var expected: Date?
                if instant.isFinite && instant >= first && instant < end {
                    let parts = calendar.dateComponents([.era, .year], from: date)
                    if parts.era == 1, let year = parts.year, (1...9999).contains(year) { expected = date }
                }
                XCTAssertEqual(SchemaDiagnostics.representableDate(date, timeZone: zone), expected)
            }
        }
    }

    func testBlankCheckKeepsOriginalScalars() {
        for raw in ["", " \n\t", "\u{3000}\u{2003}", "  \u{301}", "  台灣 ", "\u{85}", "\u{200B}", "\u{2028}", "😀\n"] {
            let expected = raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : Data(raw.utf8)
            XCTAssertEqual(SchemaDiagnostics.requiredString(raw).map { Data($0.utf8) }, expected)
        }
        XCTAssertNil(SchemaDiagnostics.requiredString(123))
    }
}
