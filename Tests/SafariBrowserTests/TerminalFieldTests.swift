import XCTest
@testable import SafariBrowser

final class TerminalFieldTests: XCTestCase {
    // spectra-scenario: terminal-text / Unbounded terminal field output / Unbounded terminal field output
    func testUnboundedOutputMatchesLargeEnoughLimit() {
        let samples = ["", "example", " \t  a  b — ←\"\\\r\n ",
                       "\u{1b}[2A\u{85}\u{2028}\u{2029}\u{202e}\u{2069}",
                       "👩‍💻台灣\u{301}\\\u{301}", String(repeating: "a  😁\n\t", count: 500)]
        for input in samples {
            for local in [true, false] {
                for fold in [true, false] {
                    for keep in [true, false] {
                        let actual = TerminalText.escaped(input, localField: local, foldDialogWhitespace: fold, keepsBackslashes: keep)
                        let expected = TerminalText.escaped(input, limit: 100_000, localField: local,
                                                            foldDialogWhitespace: fold, keepsBackslashes: keep)
                        XCTAssertTrue(actual.utf8.elementsEqual(expected.utf8))
                    }
                }
            }
        }
    }
}
