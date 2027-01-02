import XCTest
@testable import SafariBrowser

final class TransferBudgetTests: XCTestCase {
    func testEverySplitOfSmallBinaryPayloads() throws {
        for size in 0...16 {
            let data = Data((0..<size).map { UInt8(($0 * 137) % 256) })
            for header in ["", "data:image/png;base64,"] {
                let text = header + data.base64EncodedString()
                for width in 1...9 {
                    var stream = Base64Transfer(expected: size, dataURL: !header.isEmpty)
                    for i in stride(from: 0, to: text.count, by: width) {
                        try stream.append(String(text.dropFirst(i).prefix(width)))
                    }
                    XCTAssertEqual(try stream.finish(), data)
                }
            }
        }
    }

    func testRejectsMissingSegmentsAndPaddingInTheMiddle() {
        for pieces in [["YQ==","YQ=="],["YQ"],["!!!!"],["Y==="],["YWJj"]] {
            XCTAssertThrowsError(try {
                var stream = Base64Transfer(expected: 2, dataURL: false)
                for chunk in pieces { try stream.append(chunk) }
                return try stream.finish()
            }())
        }
    }

    func testSlowReadConsumesPollBudget() async throws {
        var time = 0.0, calls = 0
        do {
            _ = try await CookieFetch.poll(url:"https://fixture.example/", seconds:0.25, started:0, now:{time},
                sleep:{time += Double($0)/1e9}) {
                calls += 1; time += 0.16
                return "wait"
            }
            XCTFail("No completed fetch")
        } catch SafariBrowserError.downloadFailed {
            XCTAssertEqual(calls,1)
            XCTAssertEqual(time,0.25,accuracy:0.000001)
        }
    }

    func testCompletionCannotInjectSourceDetails() throws {
        for address in ["https://a.example/x?a=1", "https://a.example/x#tail", "https://user@a.example/x", "invalid"] {
            let reply = try JSONEncoder().encode(["ok:1:4:none",address])
            XCTAssertThrowsError(try TabPDFReader.splitStatus("PDF1:" + String(decoding:reply,as:UTF8.self)))
        }
        XCTAssertThrowsError(try TabPDFReader.splitStatus("PDF1:[]"))
    }
}
