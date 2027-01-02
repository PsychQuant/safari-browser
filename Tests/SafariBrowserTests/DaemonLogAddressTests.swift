import Foundation
import XCTest
@testable import SafariBrowser

/// #230: the log of the daemon stays on disk and is what people attach to a report. An address keeps its scheme, host
/// and path there, and nothing of what can be a credential.
final class DaemonLogAddressTests: XCTestCase {

    private func logged(_ result: String, full: Bool = false) throws -> String {
        let data = DaemonLog.truncateResult(resultJSON: try JSONSerialization.data(withJSONObject: ["output": result]), logFull: full, method: "applescript.execute")
        return try XCTUnwrap((JSONSerialization.jsonObject(with: data) as? [String: Any])?["output"] as? String)
    }

    // spectra-scenario: persistent-daemon / An address in the log has no query / what the result of a request keeps
    func testAnAddressInAResultLosesWhatCanBeACredential() throws {
        for (result, expected) in [
            ("https://h.example/p?sig=SECRET", "https://h.example/p?…"),
            ("https://h.example/p#token=SECRET", "https://h.example/p#…"),
            ("https://me:SECRET@h.example/p", "https://…@h.example/p"),
            ("https://h.example/a;jsessionid=SECRET/b", "https://h.example/a;…/b"),
            ("data:text/html,SECRET", "data:…"),
            ("data:text/html,<p title='a'>SECRET</p>", "data:…"),
            (#"data:text/html,<input value="SECRET"> SECRET"#, "data:…"),
            ("data:text/html,SECRET\nend", "data:…\nend"),
            ("javascript:go('SECRET')", "javascript:…"),
            (#"JavaScript:go("a","SECRET")"#, "JavaScript:…"),
            ("javascript: go('SECRET')", "javascript:…"),
            (#"javascript:"SECRET""#, "javascript:…"),
            // A single quote does not make it text: it can begin what the address holds.
            ("{data:'SECRET', id: 7}", "{data:…"),
            // Right behind other text: another address, or a line break as JSON writes it.
            (#"https://a.example/x,javascript:login('SECRET')"#, #"https://a.example/x,javascript:…"#),
            (#"url(https://a.example/i.png),url(data:text/plain,SECRET)"#, #"url(https://a.example/i.png),url(data:…"#),
            (#"{"a":"x\ndata:text/plain,SECRET"}"#, #"{"a":"x\ndata:…"#),
            (#"{"a":"https:\/\/a.example\/?k=SECRET\u000adata:text/plain,SECRET"}"#, #"{"a":"https:\/\/a.example\/?…data:…"#),
            (#"1data:text/plain,SECRET"#, #"1data:…"#),
            (#"https://h.example/metadata:x and x-data:y, my.data:z"#, #"https://h.example/metadata:x and x-data:y, my.data:z"#),
            (#"{"javascript:", "https://b.example/"}"#, #"{"javascript:", "https://b.example/"}"#),
            (#"{"data:text/html,<a href=\"x\">SECRET</a>", "https://b.example/"}"#, #"{"data:…", "https://b.example/"}"#),
            ("<a href=https://h.example/p?x=SECRET>text</a>", "<a href=https://h.example/p?…>text</a>"),
            ("https://h.example/p?x=SECRET<br>text", "https://h.example/p?…<br>text"),
            (#"x:\\srv\share?SECRET rest"#, #"x:\\srv\share?… rest"#),
            ("https://h.example/" + String(repeating: "d", count: 200) + "/report.pdf", "https://h.example/" + String(repeating: "d", count: 200) + "/report.pdf"),
            ("Can't open https://h.example/p?page=SECRET (-1728)", "Can't open https://h.example/p?… (-1728)"),
            (#"{{1, 7, "w", 1, {"https://a.example/x?k=SECRET", "https://b.example/"}, {"A", "B"}}}"#, #"{{1, 7, "w", 1, {"https://a.example/x?…", "https://b.example/"}, {"A", "B"}}}"#),
            (#"{"next":"https:\/\/h.example\/p?sig=SECRET","n":1}"#, #"{"next":"https:\/\/h.example\/p?…","n":1}"#),
            ("see https://h.example/p?a=SECRET and http://i.example/?b=SECRET\nend", "see https://h.example/p?… and http://i.example/?…\nend"),
            ("https://h.example/p?a=SECRET\u{1D}hello", "https://h.example/p?…\\x1Dhello"),
            // White space that is not ASCII ends an address, and U+007F does.
            ("https://h.example/p?a=SECRET\u{3000}hello", "https://h.example/p?…\u{3000}hello"),
            ("https://h.example/p?a=SECRET\u{A0}hello", "https://h.example/p?…\u{A0}hello"),
            ("https://h.example/p?a=SECRET\u{7F}hello", "https://h.example/p?…\\x7Fhello"),
            ("plain text, 3:4, data: none, C:\\x", "plain text, 3:4, data: none, C:\\x"),
            ("https://h.example/p", "https://h.example/p"),
        ] { XCTAssertEqual(try logged(result), expected, result) }
        XCTAssertEqual(try logged("https://h.example/p?sig=SECRET", full: true), "https://h.example/p?sig=SECRET")
    }

    // spectra-scenario: persistent-daemon / An address in the log has no query / the message of a failed request
    func testTheMessageOfAFailedRequestLosesTheQuery() throws {
        let result = ["status": "error", "errorKind": "executeFailed", "message": "Can't open https://h.example/p?page=SECRET (-1728)"]
        let data = DaemonLog.truncateResult(resultJSON: try JSONSerialization.data(withJSONObject: result), logFull: false, method: "applescript.execute")
        XCTAssertEqual(try JSONSerialization.jsonObject(with: data) as? [String: String],
                       ["status": "error", "errorKind": "executeFailed", "message": "Can't open https://h.example/p?… (-1728)"])
    }

    /// The limit of 256 bytes comes last: a credential that it would cut in two is not known for one any more.
    // spectra-scenario: persistent-daemon / An address in the log has no query / an address at the limit
    func testTheAddressIsShortenedBeforeTheResultIsCut() throws {
        let line = String(repeating: "x", count: 230) + " https://me:SECRET" + String(repeating: "S", count: 60) + "@h.example/p"
        let text = try logged(line)
        XCTAssertFalse(text.contains("SECRET"), text)
        XCTAssertTrue(text.contains("https://…@"), text)
        XCTAssertEqual(try logged("https://h.example/p?a=" + String(repeating: "SECRET", count: 200_000)), "https://h.example/p?…")
        // Only the start of a long result is looked at, and that does not end within an address either.
        for start in [65_505, 65_520, 65_530] {
            let query = "https://a.example/?q=" + String(repeating: "x", count: start - 21)
            let far = try logged(query + " https://me:SECRETSECRET@b.example/ " + String(repeating: "y", count: 1000))
            XCTAssertEqual(far, "https://a.example/?… https://…@b.example/…(truncated)", "\(start)")
        }
    }

    // spectra-scenario: persistent-daemon / An address in the log has no query / a large result that is read back in pieces
    func testALaterPieceOfALargeResultIsLoggedAsItsSize() throws {
        let slot = ResultSlot.make(), size = ResultSlot.chunkSize
        let page = FakePage()
        let tail = "f.pdf?X-Amz-Signature=SECRET"
        _ = page.evaluate(slot.storeScript("'x'.repeat(\(size)) + '\(tail)'"))
        let total = size + tail.utf16.count
        for remove in [false, true] {
            let raw = try XCTUnwrap(page.evaluate(slot.readScript(offset: size, total: total, removeAfterRead: remove)))
            // Earlier daemons read the prefix with Int.init before sanitizing a later piece.
            XCTAssertEqual(Int(raw.prefix(while: { $0 != ":" })), total)
            XCTAssertEqual(try logged(raw), "<redacted \(raw.utf8.count) bytes>")
            XCTAssertEqual(page.has(slot.key), !remove)
        }
        for text in ["f.pdf?X-Amz-Signature=SECRET", "\u{301}?sig=SECRET", "SECRET"] {
            let piece = "\(size + text.utf16.count):\(text)\u{1E}"
            XCTAssertEqual(try logged(piece), "<redacted \(piece.utf8.count) bytes>", text)
        }
        XCTAssertEqual(try logged("\(size):https://h.example/p?sig=SECRET\u{1E}"), "\(size):https://h.example/p?…\\x1E", "the first piece begins with the result")
        XCTAssertEqual(try logged("\(size + 5): lines"), "\(size + 5): lines", "text that is no piece")
        // What `documents --json` asks of the tabs in front has the same form when a window has a large id.
        XCTAssertTrue(PageVisibility.script([(size + 1, 2)]).contains(#"":" & _v & (character id 29) & _u & (character id 30)"#), "the form of the answer")
        for state in ["visible", "hidden"] {
            XCTAssertEqual(try logged("\(size + 1):\(state)\u{1D}https://h.example/p?sig=SECRET\u{1E}"), "\(size + 1):\(state)\\x1Dhttps://h.example/p?…\\x1E")
        }
    }

    // spectra-scenario: persistent-daemon / An address in the log has no query / the target of a request
    func testAnAddressInTheTargetOfAnExecRequestIsShortened() throws {
        let params = Data(#"{"steps":[],"targetArgs":["--url-exact","https://h.example/p?sig=SECRET"]}"#.utf8)
        let shown = String(decoding: DaemonLog.redactParams(method: "exec.runScript", paramsJSON: params, logFull: false), as: UTF8.self)
        XCTAssertFalse(shown.contains("SECRET"), shown)
        XCTAssertTrue(shown.contains("--url-exact") && shown.contains("h.example"), shown)
    }

    // spectra-scenario: persistent-daemon / An address in the log has no query / a request through the socket
    func testTheLineThatTheDaemonWritesHasNoQuery() async throws {
        final class Lines: @unchecked Sendable { let lock = NSLock(); var text = "" }
        let lines = Lines(), folder = "/tmp/sb-\(UUID().uuidString.prefix(8))"
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(atPath: folder) }
        let server = DaemonServer.Instance()
        await server.setLogWriter({ line in lines.lock.withLock { lines.text += line } }, logFull: false)
        await server.register("applescript.execute") { _ in try JSONSerialization.data(withJSONObject: ["output": "https://h.example/p?sig=SECRET"]) }
        try await server.start(socketPath: folder + "/s")
        let fd = try TestUnixSocket.connect(path: folder + "/s")
        try TestUnixSocket.writeLine(fd: fd, line: #"{"method":"applescript.execute","params":{"source":"x"},"requestId":1}"#)
        let answer = try TestUnixSocket.readLine(fd: fd)
        close(fd)
        await server.stop()
        let log = lines.lock.withLock { lines.text }
        XCTAssertTrue(answer.contains("SECRET"), "the caller gets the whole address")
        XCTAssertTrue(log.contains("request_response_prepared") && log.contains("h.example"), log)
        XCTAssertFalse(log.contains("SECRET"), log)
    }
}
