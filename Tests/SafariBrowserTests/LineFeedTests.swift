import Foundation
import XCTest
@testable import SafariBrowser

final class LineFeedTests: XCTestCase {
    // spectra-scenario: line-framing / Bounded line feed search / Bounded line feed search
    func testEverySliceMatchesDataIncludingNonzeroStartIndices() {
        for length in [0, 1, 8, 15, 16, 63, 129] {
            var input = Data(repeating: 0, count: length)
            for i in stride(from: 0, to: length, by: 11) { input[i] = 10 }
            for start in 0...length {
                for end in start...length {
                    let slice = input[start..<end]
                    XCTAssertEqual(slice.firstLineFeedIndex, slice.firstIndex(of: 10))
                }
            }
        }
    }

    func testLongBinaryPayloadWithOnlyAFinalLF() {
        var data = Data(repeating: 0xff, count: 1_048_576)
        XCTAssertNil(data.firstLineFeedIndex)
        data.append(10)
        XCTAssertEqual(data.dropFirst(7).firstLineFeedIndex, 1_048_576)
    }
}
