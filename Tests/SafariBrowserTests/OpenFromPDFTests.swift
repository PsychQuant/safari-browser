import JavaScriptCore
import XCTest
@testable import SafariBrowser

/// #322: `open` on a tab that shows a PDF looks whether the document really changed.
final class OpenFromPDFTests: XCTestCase, @unchecked Sendable {
    /// A tab whose documents run the JavaScript of `open` for real. `follows` says what becomes of the navigation;
    /// `failing` is the number of reads that fail before one is answered (nil: all of them).
    private final class Tab: @unchecked Sendable {
        enum Follows { case never, after(reads: Int, URL) }
        /// What the PDF's document does with the mark.
        enum Mark: String {
            case kept = ""
            case fixed = "Object.defineProperty(window, '__sbLeftPDF', {value: 0});"
            case throwsWhenSet = "Object.defineProperty(window, '__sbLeftPDF', {set: function () { throw new Error('no'); }});"
        }
        private var document: JSContext
        private let follows: Follows, failing: Int?, readTakes: TimeInterval
        private(set) var sent: [String] = []
        private(set) var clock: TimeInterval = 0
        private(set) var reads = 0
        /// The address the page was sent to; nothing replaces the document before there is one.
        private(set) var went: String?

        init(_ url: String, type: String = "application/pdf", _ follows: Follows = .never, failing: Int? = 0, mark: Mark = .kept,
             readTakes: TimeInterval = 0, brokenURL: Bool = false) {
            document = Self.document(url, type: type)
            document.evaluateScript(mark.rawValue)
            if brokenURL { document.evaluateScript("URL = function () { throw new TypeError('no'); };") }
            self.readTakes = readTakes
            self.follows = follows; self.failing = failing
        }

        private static func document(_ url: String, type: String) -> JSContext {
            let context = JSContext()!
            context.evaluateScript("""
                var window = this, document = { contentType: '\(type)' }, went = null, at = '\(url)';
                var location = { get href() { return at; }, set href(u) { went = u; } };
                function URL(u, base) { this.href = u.replace(/^(https:\\/\\/)([^\\/]*)/, function(m, s, h) { return s + h.toLowerCase().replace(/:443$/, ''); }); }
                """)
            return context
        }

        func advance(_ seconds: TimeInterval) { clock += seconds }

        func respond(_ script: String) throws -> String {
            sent.append(script)
            let js = script.components(separatedBy: "do JavaScript \"").last!.components(separatedBy: "\" in tab").first!
                .replacingOccurrences(of: "\\\"", with: "\"").replacingOccurrences(of: "\\\\", with: "\\")
            if script.contains("location.href=url") {
                let answer = document.evaluateScript(js)!.toString()!
                went = document.evaluateScript("went").flatMap { $0.isNull ? nil : $0.toString() }
                return answer
            }
            reads += 1
            clock += readTakes
            if failing.map({ reads <= $0 }) ?? true { throw SafariBrowserError.processTimedOut(command: "x", seconds: 1) }
            if case .after(let n, let url) = follows, reads > n, went != nil { document = Self.document(url.absoluteString, type: "text/html") }
            return document.evaluateScript(js)!.toString()
        }
    }

    private func open(_ url: String, _ tab: Tab) async throws -> String {
        let printed = ExecSubprocessOutputTests.Output()
        let wait = SafariBridge.PDFReadBack(now: { tab.clock }, sleep: { tab.advance($0) })
        try await SafariBridge.$pdfReadBack.withValue(wait) {
            try await DaemonRequestContext.$appleScriptRunner.withValue({ try tab.respond($0) }) {
                try await SafariBridge.openURL(url, target: .resolvedTab(windowID: 7, tabInWindow: 2, rematch: nil, profile: nil),
                                               warnWriter: { printed.append($0) })
            }
        }
        return printed.text
    }

    // spectra-scenario: navigation / A tab that shows a PDF keeps its document / the old document answers
    func testADocumentThatDidNotChangeIsReported() async throws {
        let tab = Tab("https://conf.example/program.pdf?token=SECRET")
        let printed = try await open("https://conf.example/news", tab)
        XCTAssertEqual(tab.went, "https://conf.example/news")
        XCTAssertEqual(printed, """
            Warning: after 5 s the tab still runs the PDF it showed before (https://conf.example/program.pdf?…), \
            although Safari may already give it the new address. The new page may only be slow to answer; if it does \
            not appear, open it with `--new-tab`. Until then `js` and the other commands act on the PDF.\n
            """)
        XCTAssertEqual(tab.reads, 20, "one every 0.25 s, the last one just before 5 s")
        XCTAssertEqual(tab.clock, 4.95, accuracy: 0.001)
        XCTAssertTrue(tab.sent.allSatisfy { $0.contains("tab 2 of window id 7") }, "every read is of the tab that was navigated")
    }

    // spectra-scenario: navigation / A tab that shows a PDF goes to the page / a redirect is not a failure
    func testAnyOtherDocumentEndsTheWaitQuietly() async throws {
        // Another address than the one asked for, and the address of the PDF itself.
        for there in ["https://login.example/", "https://conf.example/p.pdf"] {
            let tab = Tab("https://conf.example/p.pdf", .after(reads: 2, URL(string: there)!), failing: 1)
            let printed = try await open("https://conf.example/news", tab)
            XCTAssertEqual(printed, "", there)
            XCTAssertEqual(tab.went, "https://conf.example/news", "the change follows from this navigation")
            XCTAssertEqual(tab.reads, 3)
        }
    }

    // spectra-scenario: navigation / A tab that shows a PDF cannot be asked / no answer, no mark
    func testADocumentThatCannotBeReadOrMarkedIsNotCalledOld() async throws {
        for (tab, why) in [(Tab("https://conf.example/p.pdf", failing: nil), "it did not answer within 5 s"),
                           (Tab("https://conf.example/p.pdf", mark: .fixed), "the PDF could not be marked"),
                           (Tab("https://conf.example/p.pdf", mark: .throwsWhenSet), "the PDF could not be marked")] {
            let printed = try await open("https://conf.example/news", tab)
            XCTAssertEqual(tab.went, "https://conf.example/news")
            XCTAssertEqual(printed, """
                Note: whether the new page replaced the PDF in the tab could not be checked: \(why). \
                Look at `location.href` with `js` before relying on it.\n
                """)
        }
    }

    // spectra-scenario: navigation / A tab that shows a PDF goes to the page / other pages are not read back
    func testAPageThatIsNotAPDFAndAnotherPlaceInThePDFAreNotReadBack() async throws {
        for (tab, url) in [(Tab("https://conf.example/", type: "text/html"), "https://conf.example/news"),
                           (Tab("https://conf.example/p.pdf"), "https://conf.example/p.pdf#page=2"),
                           (Tab("https://conf.example/p.pdf#page=1"), "https://CONF.example:443/p.pdf#page=2")] {
            let printed = try await open(url, tab)
            XCTAssertEqual(printed, "")
            XCTAssertEqual(tab.went, url)
            XCTAssertEqual(tab.sent.count, 1, url)
        }
    }

    /// The same address without a fragment loads the file again, so a new document is expected.
    func testTheSameAddressIsReadBack() async throws {
        for old in ["https://conf.example/p.pdf", "https://conf.example/p.pdf#page=1"] {
            let printed = try await open("https://conf.example/p.pdf", Tab(old))
            XCTAssertTrue(printed.hasPrefix("Warning: after 5 s"), printed)
        }
    }

    /// The navigation is done when the wait begins: ending it early is not an error of the command.
    func testACancelledWaitDoesNotFailTheCommand() async throws {
        let tab = Tab("https://conf.example/p.pdf")
        let sleeps = ExecSubprocessOutputTests.Output()
        let wait = SafariBridge.PDFReadBack(now: { tab.clock }, sleep: { sleeps.append("\($0)"); throw CancellationError() })
        try await SafariBridge.$pdfReadBack.withValue(wait) {
            try await DaemonRequestContext.$appleScriptRunner.withValue({ try tab.respond($0) }) {
                try await SafariBridge.openURL("https://conf.example/news", target: .windowID(7, tabInWindow: 2), warnWriter: { XCTFail($0) })
            }
        }
        XCTAssertEqual(tab.reads, 0)
        XCTAssertEqual(sleeps.text, "0.25", "the wait had begun")
    }

    /// A last read that ends after the 5 seconds is not followed by another pause.
    func testNothingIsWaitedForAfterTheEnd() async throws {
        let tab = Tab("https://conf.example/p.pdf", readTakes: 0.9)
        let printed = try await open("https://conf.example/news", tab)
        XCTAssertTrue(printed.hasPrefix("Warning: after 5 s"), printed)
        XCTAssertEqual(tab.clock, 5.75, accuracy: 0.001, "five times a pause of 0.25 s and a read of 0.9 s")
    }

    /// An answer that comes more than a second after the 5 seconds says nothing about them.
    func testAnAnswerThatComesTooLateIsNotUsed() async throws {
        let printed = try await open("https://conf.example/news", Tab("https://conf.example/p.pdf", readTakes: 3))
        XCTAssertTrue(printed.hasPrefix("Note: whether the new page replaced the PDF"), printed)
    }

    /// When the page cannot say whether the new address is another place in the PDF, the document is read back.
    func testAnAddressThatThePageCannotResolveIsReadBack() async throws {
        let tab = Tab("https://conf.example/p.pdf", brokenURL: true)
        let printed = try await open("https://conf.example/p.pdf#page=2", tab)
        XCTAssertTrue(printed.hasPrefix("Warning: after 5 s"), printed)
        XCTAssertEqual(tab.went, "https://conf.example/p.pdf#page=2")
    }

    /// `do JavaScript` that answers nothing leaves its variable undefined; `delay 0` does the same without Safari.
    func testANavigationThatAnswersNothingGivesAnEmptyText() throws {
        let script = SafariBridge.navigationScript(url: "https://a.example/\"x\\y'", docRef: "tab 2 of window id 7", mark: "m")
        var error: NSDictionary?
        XCTAssertTrue(NSAppleScript(source: "tell application \"Safari\"\n\(script)\nend tell\n")!.compileAndReturnError(&error), "\(error ?? [:])")
        let lines = script.components(separatedBy: "\n").map { line in
            line.contains("do JavaScript") ? "set _left to delay 0" : line.contains("set URL") ? "error \"not reached\"" : line
        }
        let answer = NSAppleScript(source: lines.joined(separator: "\n") + "\nreturn _left\n")!.executeAndReturnError(&error)
        XCTAssertNil(error)
        XCTAssertEqual(answer.stringValue, "")
    }
}
