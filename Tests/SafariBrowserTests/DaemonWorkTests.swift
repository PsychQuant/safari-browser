import XCTest
@testable import SafariBrowser

final class DaemonWorkTests: XCTestCase {
    func testTailMatchesOriginalBytesAcrossBlocks() throws {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:path) }
        for rows in [[], ["first"], ["first","","最後👩‍💻"], [String(repeating:"a", count:65536), "終"] ] as [[String]] {
            for ending in ["","\n"] {
                let text = rows.joined(separator:"\n") + ending
                try Data(text.utf8).write(to:path)
                for limit in [0,1,2,Int.max] {
                    var lines = text.split(separator:"\n",omittingEmptySubsequences:false)
                    if text.hasSuffix("\n") { lines.removeLast() }
                    let expected = limit == 0 ? "" : lines.suffix(limit).joined(separator:"\n") + ending
                    let got = try LogTail.read(path:path.path, count:limit, blockSize:7)
                    XCTAssertEqual(Data(got.utf8), Data(expected.utf8))
                }
            }
        }
        XCTAssertThrowsError(try DaemonLogsCommand.parse(["--tail","-1"]))
    }

    func testTailFollowsTheCurrentLogAfterAppendAndRotation() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        let path = folder.appendingPathComponent("current")
        let old = folder.appendingPathComponent("old")
        let link = folder.appendingPathComponent("link")
        try Data("one\n".utf8).write(to: path)
        let writer = try FileHandle(forWritingTo: path)
        defer { try? writer.close() }
        try writer.seekToEnd()
        XCTAssertEqual(try LogTail.read(path: path.path, count: 1), "one\n")
        try writer.write(contentsOf: Data("second😀\n".utf8))
        XCTAssertEqual(try LogTail.read(path: path.path, count: 1, blockSize: 3), "second😀\n")
        try FileManager.default.moveItem(at: path, to: old)
        try Data("new".utf8).write(to: path)
        try writer.write(contentsOf: Data("old writer\n".utf8))
        XCTAssertEqual(try LogTail.read(path: path.path, count: 1), "new")
        XCTAssertEqual(try LogTail.read(path: old.path, count: 1), "old writer\n")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: old)
        XCTAssertThrowsError(try LogTail.read(path: link.path, count: 1))
        XCTAssertThrowsError(try LogTail.read(path: folder.path, count: 1))
        try Data([0xFF]).write(to: path)
        XCTAssertThrowsError(try LogTail.read(path: path.path, count: 1))
    }

    func testExecAndMalformedDataStayRedacted() throws {
        let raw = Data(#"{"results":"[{\"status\":\"ok\",\"value\":\"CANARY\"}]"}"#.utf8)
        for data in [raw, Data("CANARY".utf8)] {
            let line = DaemonLog.formatRequest(timestamp:Date(), requestToken:UUID(), method:"exec.runScript",
                requestId:2, durationMs:0, params:Data("CANARY".utf8), result:data, logFull:false, errorLog:nil)
            XCTAssertFalse(line.contains("CANARY"))
            XCTAssertTrue(line.contains("redacted"))
        }
    }

    func testTimestampReuseAndPrivacy() throws {
        let date = Date(timeIntervalSince1970:1700000000.123)
        let entry = DaemonLog.formatRequest(timestamp:date, requestToken:UUID(), method:"applescript.execute",
            requestId:1, durationMs:2, params:Data(#"{"source":"CANARY"}"#.utf8),
            result:Data(#"{"output":"https://example.test/?CANARY"}"#.utf8), logFull:false, errorLog:nil)
        let obj = try XCTUnwrap(JSONSerialization.jsonObject(with:Data(entry.utf8)) as? [String:Any])
        XCTAssertEqual(obj["ts"] as? String,"2023-11-14T22:13:20.123Z")
        XCTAssertFalse(entry.contains("CANARY"))
        XCTAssertNotNil(obj["params"] as? [String:Any])
        XCTAssertNotNil(obj["result"] as? [String:Any])
    }
}
