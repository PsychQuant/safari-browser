import ArgumentParser
import XCTest
@testable import SafariBrowser

/// #667: a message of a page with several lines is one message, and no character of it acts on the terminal.
final class PageLogTests: XCTestCase {
    private func output(of command: some AsyncParsableCommand, on page: FakePage) async throws -> String {
        var command = command
        let out = JSCommandRoundTripTests.FDCapture(STDOUT_FILENO)
        out.start()
        do {
            try await DaemonRequestContext.$current.withValue(DaemonRequestContext(probe: { _ in .clear }, environment: [:])) {
                try await DaemonRequestContext.$appleScriptRunner.withValue({ try page.respond($0) }) { try await command.run() }
            }
        } catch { _ = out.stop(); throw error }
        return out.stop()
    }

    // spectra-scenario: debug-tools / A message of a page is told from the next one / A message with several lines
    func testAConsoleMessageWithSeveralLinesIsOneMessage() async throws {
        let page = FakePage()
        _ = page.evaluate("var console = {log: function(){}, warn: function(){}, error: function(){}, info: function(){}, debug: function(){}};")
        _ = try await output(of: ConsoleCommand.parse(["--start"]), on: page)
        _ = page.evaluate(#"console.log('first\n[error] forged\r\nthird\rfourth'); console.error('a\tb \u001b[2A\u0085\u2028\u202Ec'); console.log('last'); console.warn('');"#)
        let text = try await output(of: ConsoleCommand.parse([]), on: page)
        XCTAssertEqual(text, "first\n    [error] forged\n    third\n    fourth\n"
            + "[error] a\tb \\u{1B}[2A\\u{85}\\u{2028}\\u{202E}c\nlast\n[warn] \n")
    }

    // spectra-scenario: debug-tools / A message of a page is told from the next one / A message with several lines
    func testAnErrorWithSeveralLinesIsOneError() async throws {
        let page = FakePage()
        _ = try await output(of: ErrorsCommand.parse(["--start"]), on: page)
        _ = page.evaluate(#"window.onerror('Error: a\nReferenceError: forged \u001b[2A', 'https://w1.example/', 1, 45); window.onerror('b', 'x.js', 2, 3);"#)
        let text = try await output(of: ErrorsCommand.parse([]), on: page)
        XCTAssertEqual(text, "Error: a\n    ReferenceError: forged \\u{1B}[2A at https://w1.example/:1:45\nb at x.js:2:3\n")
    }

    // spectra-scenario: debug-tools / A message of a page is told from the next one / Nothing was captured
    func testNothingIsPrintedWhenNothingWasCaptured() async throws {
        let console = try await output(of: ConsoleCommand.parse([]), on: FakePage())
        let errors = try await output(of: ErrorsCommand.parse([]), on: FakePage())
        XCTAssertEqual(console + errors, "")
    }

    /// Messages are counted, not lines, and what was read stays in the page.
    // spectra-scenario: debug-tools / Fewer messages than were captured / what is counted
    func testTailPrintsTheLastMessagesAndKeepsAllOfThem() async throws {
        let page = FakePage()
        _ = page.evaluate(#"var __sbConsole = ['old', 'two\nlines', 'last'], __sbErrors = ['old', 'two\nlines', 'last'];"#)
        let all = "old\ntwo\n    lines\nlast\n"
        for (tail, expected) in [("2", "two\n    lines\nlast\n"), ("1", "last\n"), ("0", ""), ("3", all), ("99", all)] {
            let console = try await output(of: ConsoleCommand.parse(["--tail", tail]), on: page)
            let errors = try await output(of: ErrorsCommand.parse(["--tail", tail]), on: page)
            XCTAssertEqual(console, expected, "console --tail \(tail)")
            XCTAssertEqual(errors, expected, "errors --tail \(tail)")
        }
        let console = try await output(of: ConsoleCommand.parse([]), on: page)
        let errors = try await output(of: ErrorsCommand.parse([]), on: page)
        XCTAssertEqual([console, errors], [all, all], "nothing was cleared")
    }

    // spectra-scenario: debug-tools / Nothing was captured, with --tail
    func testTailPrintsNothingWhenNothingWasCaptured() async throws {
        let console = try await output(of: ConsoleCommand.parse(["--tail", "2"]), on: FakePage())
        let errors = try await output(of: ErrorsCommand.parse(["--tail", "2"]), on: FakePage())
        XCTAssertEqual(console + errors, "")
    }

    // spectra-scenario: debug-tools / A count or a combination that is refused
    func testTailRefusesANegativeCountAndTheOtherFlags() {
        for args in [["--tail=-1"], ["--tail", "1.5"], ["--tail", "1", "--clear"], ["--tail", "0", "--start"]] {
            XCTAssertThrowsError(try ConsoleCommand.parse(args), "console \(args)")
            XCTAssertThrowsError(try ErrorsCommand.parse(args), "errors \(args)")
        }
    }

    func testTailFormatsOnlyTheLastMessagesOfALargeBuffer() throws {
        let page = FakePage()
        _ = page.evaluate("""
            var reads = 0, msgs = [];
            function msg(n) { return {toString:function() { reads++; return n + ':😀\\r\\nx\\x1b'; }} }
            for (var i = 0; i < 10000; i++) msgs.push(msg(i));
            """)
        let all = try XCTUnwrap(page.evaluate(PageLog.script(reading: "msgs")))
        XCTAssertEqual(page.evaluate("reads"), "10000")
        _ = page.evaluate("reads = 0")
        let last = try XCTUnwrap(page.evaluate(PageLog.script(reading: "msgs", tail: 2)))
        XCTAssertEqual(page.evaluate("reads"), "2")
        XCTAssertEqual(last, "9998:😀\n    x\u{1b}\n9999:😀\n    x\u{1b}")
        XCTAssertTrue(all.hasSuffix(last))
        XCTAssertTrue(PageLog.text(all).hasSuffix(PageLog.text(last)))
        XCTAssertFalse(PageLog.text(last).contains("\u{1b}"))
        _ = page.evaluate("msgs.push('a'.repeat(70000))")
        XCTAssertEqual(page.evaluate(PageLog.script(reading: "msgs", tail: 1)), String(repeating: "a", count: 70000))
        XCTAssertEqual(page.evaluate("msgs.length"), "10001")
        XCTAssertEqual(page.evaluate("reads"), "2")
    }
}
