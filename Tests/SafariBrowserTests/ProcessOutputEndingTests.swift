import Foundation
import XCTest
@testable import SafariBrowser

final class ProcessOutputEndingTests: XCTestCase {
    // spectra-scenario: subprocess-output / Subprocess output suffix handling / Subprocess output suffix handling
    func testSuffixMatchesThePreviousRegex() {
        let endings = ["", "\n", "\r", "\u{b}", "\u{c}", "\u{85}", "\u{2028}", "\u{2029}", "x", "\u{301}"]
        for a in endings {
            for b in endings {
                for c in endings {
                    let input = "台灣👩‍💻" + a + b + c
                    let expected = input.replacingOccurrences(of: "\\n$", with: "", options: .regularExpression)
                    let actual = SafariBridge.decodedProcessOutput(Data(input.utf8))
                    XCTAssertEqual(Data(actual.utf8), Data(expected.utf8), input.debugDescription)
                }
            }
        }
        for bytes: [UInt8] in [[], [10], [10, 10], [255], [255, 10], [255, 10, 10]] {
            XCTAssertEqual(SafariBridge.decodedProcessOutput(Data(bytes)), "")
        }
    }

    func testTrailingNewlinesInAnActualProcess() async throws {
        let result = try await SafariBridge.runProcessWithTimeout("/usr/bin/printf", ["abc\\n\\n\\n"], timeout: 5)
        XCTAssertEqual(result, "abc\n")
    }
}
