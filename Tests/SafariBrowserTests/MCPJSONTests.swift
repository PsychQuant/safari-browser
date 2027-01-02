import Foundation
import XCTest
@testable import SafariBrowser

final class MCPJSONTests: XCTestCase {
    func testScalarTypesAndNestedRoundTripRemainDistinct() throws {
        let source = #"{"n":null,"b":true,"i":9223372036854775807,"d":1.5,"s":"line\n\u0000","a":[false,2]}"#
        let value = try JSONValue.decode(Data(source.utf8))
        XCTAssertEqual(value["n"], .null)
        XCTAssertEqual(value["b"], .bool(true))
        XCTAssertEqual(value["i"], .int(Int64.max))
        XCTAssertEqual(value["d"], .double(1.5))
        XCTAssertEqual(value["s"], .string("line\n\0"))
        XCTAssertNil(value["b"]?.intValue)
        XCTAssertEqual(try JSONValue.decode(value.encoded()), value)
        XCTAssertFalse(try value.encoded().contains(10), "wire encoding has no literal newline")
    }
    func testTextArraysAndNonzeroSliceOffsetsPreserveTypes() throws {
        for text in [#"[",]","a\"b","😀","\\","x","y","z","0"]"#,
                     #"["0","1","2","3","4","5","6",null,true,5,2.7,["z"],{"s":"v"}]"#,
                     #"[1,2,3,4,5,6,7,8,9,9223372036854775807]"#,
                     #"[[],["a"],["a",["b",1],"c"],{"o":["x",{"y":[]}]}]"#] {
            let data = Data(text.utf8)
            let input = (Data([0,1,2]) + data).dropFirst(3)
            let value = try JSONValue.decode(input)
            XCTAssertEqual(try value.encoded(),data)
        }
        XCTAssertThrowsError(try JSONValue.decode(Data("xx[\"abc\", ]".utf8).dropFirst(2)))
    }

    func testOversizePreflightOnlyRejectsCertainFailures() throws {
        let binary = Data(repeating:255,count:2*1024*1024)
        let printable = Data(repeating:97,count:2*1024*1024)
        let escaped = Data(repeating:0,count:1024*1024)
        for data in [binary, printable] {
            let fields = MCPSession.toolResult(.init(stdout:data,exitCode:0))
            XCTAssertEqual(fields["structuredContent"]?["capture_complete"],.bool(true))
        }
        // At the limit: what is refused before the encoding would not have fit
        // after it either. The size is what the encoder makes of the text, which
        // is sent twice, so the text alone may take half of a frame.
        let limit = MCPSession.maximumFrameBytes / 2
        func encodedSize(_ data: Data) throws -> Int {
            let text = String(data: data, encoding: .utf8) ?? data.base64EncodedString()
            return try JSONValue.string(text).encoded().count - 2
        }
        let controls = String(String.UnicodeScalarView((0..<32).compactMap(Unicode.Scalar.init)))
        let cases: [(name: String, unit: Data, filler: UInt8, countedInFull: Bool)] = [
            ("NUL", Data([0]), 97, true),
            ("control characters", Data(controls.utf8), 97, true),
            ("quotes and backslashes", Data(#""\"#.utf8), 97, true),
            ("not ASCII", Data("\u{e9}\u{4e2d}\u{1f600}\u{7f}\u{2028}\u{feff}x".utf8), 97, true),
            ("binary", Data([128, 128, 128]), 128, true),
            // The encoder escapes a slash, the early check does not count that.
            ("slashes", Data("/".utf8), 97, false),
            ("binary that is slashes in base64", Data([255, 255, 255]), 255, false)
        ]
        for (name, unit, filler, countedInFull) in cases {
            let size = try encodedSize(unit)
            let body = Data(repeatElement(unit, count: limit / size).joined())
            let full = body + Data(repeating: filler, count: limit % size)
            XCTAssertEqual(try encodedSize(full), limit, name)
            for data in [full.dropLast(), full, full + [filler]] {
                let encoded = try encodedSize(data)
                // The split is between two units, never inside a character.
                let half = limit / size / 2 * unit.count
                for (out, err) in [(data, Data()), (data.dropFirst(half), data.prefix(half))] {
                    let fields = MCPSession.toolResult(.init(stdout: out, stderr: err, exitCode: 0))
                    let refused = fields["structuredContent"]?["capture_complete"] == .bool(false)
                    XCTAssertEqual(refused, countedInFull && encoded > limit, "\(name), \(data.count) bytes")
                    if encoded > limit, !refused {
                        XCTAssertGreaterThan(try JSONValue.object(fields).encoded().count, MCPSession.maximumFrameBytes, name)
                    }
                }
            }
        }
        let fields = MCPSession.toolResult(.init(stderr:escaped,exitCode:0))
        XCTAssertEqual(fields["structuredContent"]?["capture_complete"],.bool(false))
        XCTAssertEqual(fields["isError"],.bool(true))
        XCTAssertLessThan(try JSONValue.object(fields).encoded().count,1024)
    }

    func testInvalidJSONAndNonFiniteOutputFail() {
        for source in ["{", "[1,]", "NaN", "{\"x\":Infinity}"] {
            XCTAssertThrowsError(try JSONValue.decode(Data(source.utf8)))
        }
        XCTAssertThrowsError(try JSONValue.double(.nan).encoded())
    }
}
