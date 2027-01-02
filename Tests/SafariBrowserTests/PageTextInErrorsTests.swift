import ArgumentParser
import XCTest
@testable import SafariBrowser

/// #581: a page chooses the text of what it throws, and the error of a command went to the terminal with it as it was. So
/// a page could move the cursor there, clear lines, or write lines that look like output of the tool.
final class PageTextInErrorsTests: XCTestCase, @unchecked Sendable {
    /// As the code of a page writes it, what it is, and how an error shows it: clear the screen, a line break, a window
    /// title, a C1 control, a character that turns the direction of the text, and a line separator.
    private static let inCode = #"\x1b[2Jno\nSaved\x1b]0;t\x07\x9b1m\u202e\u2028"#
    private static let raw = "\u{1B}[2Jno\nSaved\u{1B}]0;t\u{07}\u{9B}1m\u{202E}\u{2028}"
    private static let shown = #"\u{1B}[2Jno\nSaved\u{1B}]0;t\u{7}\u{9B}1m\u{202E}\u{2028}"#
    /// An ordinary message, with the characters that a string of JavaScript would escape.
    private static let ordinary = #"Can't find "a\b" – 找不到 👩‍👧 é"#

    private func says(_ error: (any Error)?) -> String { error.map { ($0 as? LocalizedError)?.errorDescription ?? "\($0)" } ?? "no error" }
    private func json(_ text: String) throws -> String { String(decoding: try JSONEncoder().encode(text), as: UTF8.self) }

    /// The error of a command that runs whole, against a page that runs what it is sent.
    private func failure(of args: [String], on page: FakePage) async -> String {
        do {
            try await DaemonRequestContext.$current.withValue(DaemonRequestContext(probe: { _ in .clear }, environment: [:])) {
                try await DaemonRequestContext.$appleScriptRunner.withValue({ $0 == SafariBridge.tabAnchorScript(windowID: 101) ? "101\u{1D}53" : try page.respond($0) }) {
                    var command = try XCTUnwrap(try SafariBrowser.parseAsRoot(args + ["--window-id", "101", "--tab-in-window", "53"]) as? AsyncParsableCommand)
                    try await command.run()
                }
            }
            return "no error"
        } catch { return says(error) }
    }

    // spectra-scenario: js-execution / A page throws control characters / the error of each kind of command
    func testWhatThePageThrowsIsShownWithoutControlCharacters() async throws {
        for args in [["js", "(function(){ throw new Error('\(Self.inCode)') })()"], ["js", "--large", "(function(){ throw new Error('\(Self.inCode)') })()"]] {
            let error = await failure(of: args, on: FakePage())
            XCTAssertEqual(error, "AppleScript error: JavaScript error: " + Self.shown, "\(args)")
        }
        for args in [["click", "#x"], ["click", "#x", "--mark-tab"], ["get", "text", "#x"], ["is", "exists", "#x"]] {
            let page = FakePage()
            _ = page.evaluate("var document = { title: '', querySelector: function() { throw '\(Self.inCode)'; } }; document.querySelectorAll = document.querySelector;")
            let error = await failure(of: args, on: page)
            XCTAssertTrue(error.hasSuffix("JavaScript error: " + Self.shown), "\(args): \(error.debugDescription)")
        }
    }

    /// The words of the program and the text of the page make one character, when that begins with an accent.
    func testAMessageThatBeginsWithAnAccentIsShown() async throws {
        for args in [["js", "(function(){ throw '\\u0301x\\ny' })()"], ["click", "#x"], ["click", "#x", "--mark-tab"]] {
            let page = FakePage()
            _ = page.evaluate("var document = { title: '', querySelector: function() { throw '\\u0301x\\ny'; } }; document.querySelectorAll = document.querySelector;")
            let error = await failure(of: args, on: page)
            XCTAssertTrue(error.unicodeScalars.reversed().starts(with: "JavaScript error: \u{301}x\\ny".unicodeScalars.reversed()), "\(args): \(error.debugDescription)")
        }
    }

    // spectra-scenario: js-execution / A page throws control characters / an ordinary message
    func testAnOrdinaryMessageIsWhatItWas() async throws {
        let page = FakePage()
        _ = page.evaluate("var said = \(try json(Self.ordinary));")
        for args in [["js", "(function(){ throw new Error(said) })()"], ["js", "--large", "(function(){ throw new Error(said) })()"]] {
            let error = await failure(of: args, on: page)
            XCTAssertEqual(error, "AppleScript error: JavaScript error: " + Self.ordinary, "\(args)")
        }
        // The hint is of the tool: it is found in the text as the page said it, and keeps its line breaks.
        let refused = "Refused to evaluate a string: 'unsafe-eval' \u{1B}[2J"
        let hint = try XCTUnwrap(JSWrapper.cspEvalHint(for: refused))
        XCTAssertTrue(hint.hasPrefix("\n\n"), hint.debugDescription)
        _ = page.evaluate("said = \(try json(refused));")
        for args in [["js", "(function(){ throw new Error(said) })()"], ["js", "--large", "(function(){ throw new Error(said) })()"]] {
            let error = await failure(of: args, on: page)
            XCTAssertEqual(error, #"AppleScript error: JavaScript error: Refused to evaluate a string: 'unsafe-eval' \u{1B}[2J"# + hint, "\(args)")
        }
    }

    // spectra-scenario: js-execution / A page throws control characters / a text that is shown twice
    func testATextThatIsShownTwiceIsEscapedOnce() {
        XCTAssertEqual(TerminalText.visible(Self.raw), Self.shown)
        XCTAssertEqual(TerminalText.visible(Self.shown), Self.shown)
        XCTAssertEqual(TerminalText.visible(Self.ordinary), Self.ordinary)
        for (raw, shown) in [("\u{7F}", #"\u{7F}"#), ("\u{0}", #"\u{0}"#), ("\u{1F}", #"\u{1F}"#), ("\u{80}", #"\u{80}"#), ("\u{9F}", #"\u{9F}"#), ("\t\r\n", #"\t\r\n"#), ("\u{2029}", #"\u{2029}"#),
                             ("\u{61C}", #"\u{61C}"#), ("\u{200E}\u{200F}", #"\u{200E}\u{200F}"#), ("\u{202A}", #"\u{202A}"#), ("\u{2066}\u{2069}", #"\u{2066}\u{2069}"#), (" \u{A0}\u{200B}\u{200D}", " \u{A0}\u{200B}\u{200D}")] {
            XCTAssertEqual(TerminalText.visible(raw), shown)
        }
        // Both ways to show a text agree on which characters are controls.
        for value in 0...UInt32(0x2FFF) {
            guard let scalar = UnicodeScalar(value), scalar != "\"", scalar != "\\" else { continue }
            XCTAssertEqual(TerminalText.visible(String(scalar)), TerminalText.escaped(String(scalar)), "\(value)")
        }
    }

    // spectra-scenario: js-execution / A page throws control characters / the texts of an element
    func testTheTextsOfAnElementAreShownWithoutControlCharacters() throws {
        let raw = try json(Self.raw)
        let resources = [
            #"{"error":"selector_invalid","reason":\#(raw)}"#, #"{"error":"has_no_src","tagName":\#(raw)}"#, #"{"error":"unsupported_element","tagName":\#(raw)}"#,
            #"{"error":\#(raw)}"#, #"{"kind":\#(raw)}"#, #"{"error":"ambiguous","matches":[{"attrs":\#(raw)}]}"#, #"{"error":"ambiguous","matches":[{"text":\#(raw)}]}"#,
        ]
        let bounds = [#"{"error":"selector_invalid","reason":\#(raw)}"#, #"{"error":"ambiguous","matches":[{"attrs":\#(raw),"text":\#(raw)}]}"#]
        var errors: [any Error] = []
        for answer in resources { XCTAssertThrowsError(try SafariBridge.parseElementResourceResponse(answer, selector: "#x"), answer) { errors.append($0) } }
        for answer in bounds { XCTAssertThrowsError(try SafariBridge.parseElementBoundsResponse(answer, selector: "#x"), answer) { errors.append($0) } }
        XCTAssertEqual(errors.count, resources.count + bounds.count)
        for error in errors {
            XCTAssertTrue(says(error).contains(Self.shown), says(error).debugDescription)
            XCTAssertFalse(says(error).unicodeScalars.contains("\u{1B}"), says(error).debugDescription)
        }
        // An address that cannot be parsed is the text of the attribute, as it stands there.
        XCTAssertEqual(RedactedURL("http://[\u{1B}[2J\u{202E}").text, #"http://[\u{1B}[2J\u{202E}"#)
        XCTAssertEqual(RedactedURL("https://a.example/b?c").text, "https://a.example/b?…")
        // What stands before its first colon is no scheme, and is not said to be one: it can be the start of a query (#474).
        let address = "x" + Self.raw + ":y"
        let scheme = says(SafariBrowserError.unsupportedURLScheme(url: RedactedURL(address), scheme: SaveImageCommand.extractSchemeFrom(address)))
        XCTAssertTrue(scheme.hasPrefix("The address has no scheme") && !scheme.contains("scheme \""), scheme.debugDescription)
        XCTAssertFalse(scheme.unicodeScalars.contains("\u{1B}"), scheme.debugDescription)
    }

    // spectra-scenario: js-execution / A page throws control characters / the titles of windows
    func testTheTitlesOfWindowsAreShownWithoutControlCharacters() {
        XCTAssertEqual(SafariBridge.shownTitles(["a" + Self.raw, "", "“b\\c”"]), "a" + Self.shown + " | (untitled) | “b\\c”")
    }

    // spectra-scenario: js-execution / A page throws control characters / a check of a script
    func testACheckShowsWhatThePageThrewOnce() async throws {
        struct Page: StepDispatcher {
            func dispatch(cmd: String, args: [String], sharedTargetArgs: [String]) async throws -> String {
                throw SafariBrowserError.appleScriptFailed("JavaScript error: " + TerminalText.visible(PageTextInErrorsTests.raw) + #" \ ""#)
            }
        }
        let steps = try ScriptInterpreter.parseScript(source: #"[{"cmd": "get url", "before": {"js": "f()", "equals": "a\\b"}}]"#, maxSteps: 2)
        let said = try await ScriptInterpreter(dispatcher: Page()).runSteps(steps, target: TargetOptions.parse([]))[0].errorMessage ?? ""
        XCTAssertTrue(said.contains("JavaScript error: " + Self.shown + #" \ \""#), said)
        XCTAssertTrue(said.contains(#"and not "a\\b""#), "what the script expects is quoted as before: \(said)")
    }

    // spectra-scenario: js-execution / A page throws control characters / upload and save-image
    func testUploadAndSaveImageShowWhatThePageThrewWithoutControlCharacters() async throws {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent("up-\(UUID().uuidString).txt").path
        try Data("abc".utf8).write(to: URL(fileURLWithPath: path))
        defer { try? FileManager.default.removeItem(atPath: path) }
        let page = FakePage()
        _ = page.evaluate("window.location = { href: 'https://w1.example/53' }")
        page.forced = { $0.contains("DataTransfer") ? "JS_FAILED:" + Self.raw : nil }
        let upload = await failure(of: ["upload", "--js", "input", path], on: page)
        XCTAssertTrue(upload.hasSuffix("JS file injection failed: JS_FAILED:" + Self.shown), upload.debugDescription)
        page.forced = { $0.contains("iframe") || $0.contains("contentDocument") ? "JS_FAILED:" + Self.raw : nil }
        let framed = await failure(of: ["upload", "--js", "input", path, "--frame", "iframe"], on: page)
        XCTAssertTrue(framed.hasSuffix("JS file injection failed: JS_FAILED:" + Self.shown), framed.debugDescription)
        // The name of the element is in small letters, the escape is not.
        page.forced = { $0.contains("contentDocument") ? "NOT_FRAME:\u{301}A\u{202E}B" : nil }
        let element = await failure(of: ["upload", "--js", "input", path, "--frame", "iframe"], on: page)
        XCTAssertTrue(Data(element.utf8).range(of: Data("<\u{301}a\\u{202E}b>".utf8)) != nil, element.debugDescription)

        let other = FakePage()
        var said = Self.raw + "."
        other.forced = { js in
            if js.contains("s.done ?") { return "true" }
            if js.contains("'E:' + s.error") { return "E:" + said }
            return js.contains("s.actualBytes : ") ? "0" : "started"
        }
        func download() async -> String {
            do {
                _ = try await DaemonRequestContext.$appleScriptRunner.withValue({ try other.respond($0) }) {
                    try await SafariBridge.fetchResourceWithCookies(url: "https://a.example/b.png", target: .frontWindow)
                }
                return "no error"
            } catch { return says(error) }
        }
        let failed = await download()
        XCTAssertTrue(failed.hasSuffix("Reason: " + Self.shown + "."), failed.debugDescription)
        said = "HTTP:403 " + said
        let refused = await download()
        XCTAssertTrue(refused.contains("HTTP 403") && refused.contains("Reason: HTTP:403 " + Self.shown + ".\n"), refused.debugDescription)
    }

    // spectra-scenario: js-execution / A page throws control characters / what a command prints
    func testWhatACommandPrintsStaysWhatThePageGave() async throws {
        for args in [["js", "'\(Self.inCode)'"], ["js", "--large", "'\(Self.inCode)'"]] {
            let out = JSCommandRoundTripTests.FDCapture(STDOUT_FILENO); out.start()
            let error = await failure(of: args, on: FakePage())
            let printed = out.stop()
            XCTAssertEqual(error, "no error")
            XCTAssertEqual(Array(printed.unicodeScalars), Array((Self.raw + "\n").unicodeScalars), "\(args): \(printed.debugDescription)")
        }
    }
}
