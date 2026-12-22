import XCTest
@testable import SafariBrowser

/// #322: `open` on a tab that shows a PDF looks whether the document really changed.
final class OpenFromPDFTests: XCTestCase, @unchecked Sendable {
    /// Answers the navigation with the document it left, then each read of `location.href` with the next answer
    /// (the last one repeats).
    private final class Safari: @unchecked Sendable {
        let lock = NSLock()
        var left: String, answers: [String], sent: [String] = []
        init(left: String, answers: [String] = []) { self.left = left; self.answers = answers }
        var reads: Int { lock.withLock { sent.filter { $0.contains("SBLOC:") }.count } }
        func respond(_ script: String) throws -> String {
            try lock.withLock {
                sent.append(script)
                if script.contains("window.location.href=") { return left }
                guard script.contains("SBLOC:") else { return "" }
                let answer = answers.count > 1 ? answers.removeFirst() : answers.first ?? ""
                if answer == "error" { throw SafariBrowserError.processTimedOut(command: "x", seconds: 1) }
                return answer
            }
        }
    }

    private func open(_ url: String, _ safari: Safari) async throws -> String {
        let printed = ExecSubprocessOutputTests.Output()
        try await SafariBridge.$pdfReadBack.withValue(.init(budget: 0.2, interval: 0.01)) {
            try await DaemonRequestContext.$appleScriptRunner.withValue({ try safari.respond($0) }) {
                try await SafariBridge.openURL(url, target: .resolvedTab(windowID: 7, tabInWindow: 2, rematch: nil, profile: nil),
                                               warnWriter: { printed.append($0) })
            }
        }
        return printed.text
    }

    // spectra-scenario: navigation / A tab that shows a PDF keeps its document / the old document answers
    func testADocumentThatDidNotChangeIsReported() async throws {
        let safari = Safari(left: "SBPDF:https://conf.example/program.pdf?token=SECRET", answers: ["SBLOC:https://conf.example/program.pdf?token=SECRET"])
        let printed = try await open("https://conf.example/news", safari)
        XCTAssertEqual(printed, """
            Warning: after 0.2 s the tab still runs the PDF it showed before (https://conf.example/program.pdf?…), \
            although Safari may already give it the new address. The new page may only be slow to answer; if it does \
            not appear, open it with `--new-tab`. Until then `js` and the other commands act on the PDF.\n
            """)
        XCTAssertTrue(safari.sent.allSatisfy { $0.contains("tab 2 of window id 7") }, "every read is of the tab that was navigated")
    }

    // spectra-scenario: navigation / A tab that shows a PDF goes to the page / a redirect is not a failure
    func testAnyOtherDocumentEndsTheWaitQuietly() async throws {
        let safari = Safari(left: "SBPDF:https://conf.example/p.pdf", answers: ["SBLOC:https://conf.example/p.pdf", "error", "SBLOC:https://login.example/"])
        let printed = try await open("https://conf.example/news", safari)
        XCTAssertEqual(printed, "")
        XCTAssertEqual(safari.reads, 3)
    }

    func testADocumentThatCannotBeReadIsNotCalledOld() async throws {
        for answer in ["", "error", "missing value"] {
            let printed = try await open("https://conf.example/news", Safari(left: "SBPDF:https://conf.example/p.pdf", answers: [answer]))
            XCTAssertEqual(printed, """
                Note: whether the new page replaced the PDF in the tab could not be checked: it did not answer within 0.2 s. \
                Look at `location.href` with `js` before relying on it.\n
                """, answer)
        }
    }

    // spectra-scenario: navigation / A tab that shows a PDF goes to the page / other pages are not read back
    func testAPageThatIsNotAPDFIsNotReadBack() async throws {
        for (left, url) in [("", "https://conf.example/news"), ("missing value", "https://conf.example/news"),
                            ("SBPDF:https://conf.example/p.pdf", "https://conf.example/p.pdf#page=2"),
                            ("SBPDF:https://conf.example/p.pdf#page=1", "https://conf.example/p.pdf")] {
            let safari = Safari(left: left)
            let printed = try await open(url, safari)
            XCTAssertEqual(printed, "")
            XCTAssertEqual(safari.reads, 0, left)
            XCTAssertEqual(safari.sent.count, 1)
        }
    }

    /// Safari answers nothing for a script that does not parse, and then the variable is undefined.
    func testTheNavigationScriptCompilesAndReturnsTextWithoutAnAnswer() throws {
        let script = SafariBridge.navigationScript(url: "https://a.example/\"x\\y'", docRef: "tab 2 of window id 7")
        XCTAssertTrue(script.contains("application/pdf"))
        var error: NSDictionary?
        XCTAssertTrue(NSAppleScript(source: "tell application \"Safari\"\n\(script)\nend tell\n")!.compileAndReturnError(&error), "\(error ?? [:])")
    }
}
