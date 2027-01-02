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
}
