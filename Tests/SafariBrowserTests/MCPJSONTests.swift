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
                     #"[1,2,3,4,5,6,7,8,9,9223372036854775807]"#] {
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
        // Each NUL takes six encoded bytes per representation. A near-limit
        // payload must still be considered by the final encoder.
        let near = Data(repeating: 0, count: MCPSession.maximumFrameBytes / 12 - 1024)
        let small = MCPSession.toolResult(.init(stdout:near,exitCode:0))
        XCTAssertEqual(small["structuredContent"]?["capture_complete"],.bool(true))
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
