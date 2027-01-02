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
    }

    // spectra-scenario: persistent-daemon / The last lines of the log / which lines
    func testWhichLinesAreTheLast() throws {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: path) }
        for (log, count, expected) in [("first\n\nlast\n", 0, ""), ("first\n\nlast\n", 1, "last\n"), ("first\n\nlast\n", 2, "\nlast\n"),
                                       ("first\n\nlast", 1, "last"), ("first\n\nlast", Int.max, "first\n\nlast"), ("", 1, "")] {
            try Data(log.utf8).write(to: path)
            XCTAssertEqual(try LogTail.read(path: path.path, count: count), expected, "\(count) of \(log.debugDescription)")
        }
    }

    // spectra-scenario: persistent-daemon / The last lines of the log / values that are refused
    func testTailTakesAWholeNumberFromZero() throws {
        for value in ["-1", "9223372036854775808", "1.5", "x"] {
            for arguments in [["--tail", value], ["--tail=\(value)"]] {
                XCTAssertThrowsError(try DaemonLogsCommand.parse(arguments), value)
            }
        }
        for value in [0, 50, Int.max] { XCTAssertEqual(try DaemonLogsCommand.parse(["--tail", "\(value)"]).tail, value) }
    }

    // spectra-scenario: persistent-daemon / The last lines of the log / the log grows and is replaced
    func testTailFollowsTheCurrentLogAfterAppendAndRotation() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        let path = folder.appendingPathComponent("current")
        let old = folder.appendingPathComponent("old")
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
    }

    // spectra-scenario: persistent-daemon / The last lines of the log / a link at the place of the log
    func testTailReadsThroughALinkAsTheWholeReadDoes() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("elsewhere"), link = folder.appendingPathComponent("link")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: file)
        // The daemon writes through the link too.
        let writer = try XCTUnwrap(DaemonLogFile(path: link.path))
        writer.write("one\n")
        writer.write("two\n")
        XCTAssertEqual(try LogTail.read(path: link.path, count: 1), "two\n")
        // A file of somebody else, which the whole read prints as well.
        XCTAssertEqual(try LogTail.read(path: "/etc/hosts", count: .max), try String(contentsOfFile: "/etc/hosts", encoding: .utf8))
    }

    // spectra-scenario: persistent-daemon / The last lines of the log / not a regular file
    func testTailRefusesWhatIsNotARegularFileAlsoBehindALink() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        let pipe = folder.appendingPathComponent("pipe")
        XCTAssertEqual(mkfifo(pipe.path, 0o600), 0)
        for (index, target) in [folder.path, pipe.path, "/dev/null"].enumerated() {
            XCTAssertThrowsError(try LogTail.read(path: target, count: 1), target)
            let link = folder.appendingPathComponent("link\(index)")
            try FileManager.default.createSymbolicLink(atPath: link.path, withDestinationPath: target)
            XCTAssertThrowsError(try LogTail.read(path: link.path, count: 1), "a link to \(target)")
        }
    }

    // spectra-scenario: persistent-daemon / The last lines of the log / bytes that are not valid UTF-8
    func testTailFailsOnlyForBytesInTheLinesItPrints() throws {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: path) }
        try (Data([0xFF, 0x0A]) + Data("two\n".utf8)).write(to: path)
        XCTAssertEqual(try LogTail.read(path: path.path, count: 1), "two\n")
        XCTAssertThrowsError(try LogTail.read(path: path.path, count: 2))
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
