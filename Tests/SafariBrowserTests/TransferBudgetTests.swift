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

    // spectra-scenario: save-image / A --with-cookies fetch and its time limit / the page says it is done just after the limit
    func testAFinishedFetchIsUsedWhenItsReplyArrivesAfterTheDeadline() async throws {
        var time = 0.0, calls = 0
        let result = try await CookieFetch.poll(url: "https://fixture.example/", seconds: 30, started: 0, now: { time },
            sleep: { time += Double($0) / 1e9 }) {
            calls += 1
            if calls == 1 { time = 29.85; return "wait" }
            time += 0.1
            return #"I1:{"bytes":3,"length":26,"error":null}"#
        }
        XCTAssertEqual(result, .init(bytes: 3, length: 26, error: nil))
        XCTAssertEqual(calls, 2)
        XCTAssertEqual(time, 30.05, accuracy: 0.000001)
    }

    // spectra-scenario: save-image / A --with-cookies fetch and its time limit / the page is still waiting at the limit
    func testNoPollIsSentAfterTheDeadlineAndTheLimitIsNamedAsGiven() async {
        for (seconds, text) in [(30.0, "30"), (1.0, "1"), (0.25, "0.25"), (2.5, "2.5")] {
            var time = 0.0, calls = 0
            do {
                _ = try await CookieFetch.poll(url: "https://fixture.example/", seconds: seconds, started: 0, now: { time },
                    sleep: { _ in XCTFail("no wait after the deadline") }) {
                    calls += 1
                    time = seconds + 0.05
                    return "wait"
                }
                XCTFail("the page never finished")
            } catch SafariBrowserError.downloadFailed(_, _, let reason) {
                XCTAssertEqual(reason, "fetch did not complete within \(text) seconds")
            } catch { XCTFail("\(error)") }
            XCTAssertEqual(calls, 1)
        }
    }

    // spectra-scenario: save-pdf / the address comes with the answer that the read is done / addresses in the answer
    func testCompletionCannotInjectSourceDetails() throws {
        for address in ["https://a.example/x?a=1", "https://a.example/x#tail", "https://user@a.example/x", "invalid"] {
            let reply = try JSONEncoder().encode(["ok:1:4:none",address])
            XCTAssertThrowsError(try TabPDFReader.splitStatus("PDF1:" + String(decoding:reply,as:UTF8.self)))
        }
        XCTAssertThrowsError(try TabPDFReader.splitStatus("PDF1:[]"))
    }
}
