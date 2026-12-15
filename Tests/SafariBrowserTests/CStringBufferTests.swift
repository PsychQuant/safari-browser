import Foundation
import XCTest
@testable import SafariBrowser

/// `String(nulTerminated:)` (#393) reads the buffers `mkdtemp`, `mkstemp`, `fcntl(F_GETPATH)` and `strerror_r`
/// fill. It has to give what `String(cString:)` gave for the same array, so each case is also compared with
/// the pointer form of that initializer, which reads the same bytes up to the same NUL.
final class CStringBufferTests: XCTestCase {
    private func viaPointer(_ buffer: [CChar]) -> String {
        buffer.withUnsafeBufferPointer { String(cString: $0.baseAddress!) }
    }

    private func buffer(_ bytes: [UInt8]) -> [CChar] { bytes.map { CChar(bitPattern: $0) } }

    func testAPathInAZeroedBufferStopsAtItsEnd() {
        var filled = [CChar](repeating: 0, count: Int(MAXPATHLEN))
        for (index, byte) in "/private/tmp/out.pdf".utf8.enumerated() { filled[index] = CChar(bitPattern: byte) }
        XCTAssertEqual(String(nulTerminated: filled), "/private/tmp/out.pdf")
        XCTAssertEqual(String(nulTerminated: filled), viaPointer(filled))
    }

    func testBytesAboveASCIIComeBackAsTheSameText() {
        let path = "/tmp/暫存 é ü/safari-browser-save-pdf-a1B2c3"
        let template = Array(path.utf8CString)
        XCTAssertTrue(template.contains { $0 < 0 }, "the fixture has no byte above 0x7F")
        XCTAssertEqual(String(nulTerminated: template), path)
        XCTAssertEqual(String(nulTerminated: template), viaPointer(template))
    }

    func testOnlyTheBytesBeforeTheFirstNULAreRead() {
        let leftover = buffer(Array("Broken pipe".utf8) + [0] + Array("stale".utf8) + [0, 0x41])
        XCTAssertEqual(String(nulTerminated: leftover), "Broken pipe")
        XCTAssertEqual(String(nulTerminated: leftover), viaPointer(leftover))
    }

    func testABufferThatStartsWithNULIsEmpty() {
        XCTAssertEqual(String(nulTerminated: [0]), "")
        XCTAssertEqual(String(nulTerminated: [0, 0x41, 0]), "")
    }

    func testBytesThatAreNotUTF8AreRepairedAsBefore() {
        let damaged = buffer([0x61, 0xFF, 0x62, 0x00])
        XCTAssertEqual(String(nulTerminated: damaged), "a\u{FFFD}b")
        XCTAssertEqual(String(nulTerminated: damaged), viaPointer(damaged))
        // The first two bytes of a three-byte character, then the end.
        let cut = buffer([0x61, 0xE6, 0x9A, 0x00])
        XCTAssertEqual(String(nulTerminated: cut), viaPointer(cut))
    }
}
