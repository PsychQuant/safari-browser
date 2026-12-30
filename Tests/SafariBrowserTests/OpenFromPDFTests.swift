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
            case fixed = "Object.defineProperty(window, 'MARK', {value: 0});"
            case throwsWhenSet = "Object.defineProperty(window, 'MARK', {set: function () { throw new Error('no'); }});"
        }
        private var document: JSContext
        /// How many reads fail before one is answered; nil: all from now on.
        var failing: Int?
        private let follows: Follows, readTakes: TimeInterval, mark: Mark
        /// The names of the marks, in the order of the navigations.
        private(set) var marks: [String] = []
        private(set) var sent: [String] = []
        private(set) var clock: TimeInterval = 0
        private(set) var reads = 0
        /// The address the page was sent to; nothing replaces the document before there is one.
        private(set) var went: String?
        /// The tab that window 7 shows. This one is tab 2; any other holds a web page.
        var currentTab = 2
        /// Whether window 7 is the front one, `window 1`; and whether Safari tells the id of a window.
        var inFront = true, tellsIDs = true
        /// A tab to the left closed, or the tab was moved: another page is at its place. And what a new page says of
        /// the time it began to load.
        var isElsewhere = false, loads = "{ timeStamp: Date.now() - NAVIGATED }"
        /// When the page got the new address, in milliseconds, and how long Safari takes to answer after that.
        private(set) var navigated = 0
        private var navigationTakes: TimeInterval = 0
        func answersTheNavigation(after seconds: TimeInterval) { navigationTakes = seconds }
        /// How long Safari takes to list its tabs, before the navigation.
        var listTakes: TimeInterval = 0
        /// The page of another tab loaded a second before the command began, not years before: the limit is close to it.
        private let loadedBefore = "{ timeStamp: Date.now() - \(Int(Date().timeIntervalSince1970 * 1000) - 1000) }"
        /// What the script reads as the numbers of the tab and the window, when it is not what Safari would tell.
        var numbers: String?
        private let at: String
        /// The time each read was given for its answer.
        private(set) var allowed: [TimeInterval] = []

        init(_ url: String, type: String = "application/pdf", _ follows: Follows = .never, failing: Int? = 0, mark: Mark = .kept,
             readTakes: TimeInterval = 0, resolver: String = "") {
            at = url
            document = Self.document(url, type: type)
            document.evaluateScript(resolver)
            self.mark = mark
            self.readTakes = readTakes
            self.follows = follows; self.failing = failing
        }

        /// `loads` is an event that the page makes now: its time counts from when the page began to load. Every page has a
        /// global named `performance` of its own, which says nothing about that (#539).
        private static func document(_ url: String, type: String, loads: String = "{ timeStamp: Date.now() - 5 }") -> JSContext {
            let context = JSContext()!
            context.evaluateScript("var performance = 'ours';")
            context.evaluateScript("""
                var window = this, document = { contentType: '\(type)', createEvent: function () { return \(loads); } }, went = null, at = '\(url)';
                var location = { get href() { return at; }, set href(u) { went = u; } };
                function URL(u, base) { this.href = u.replace(/^(https:\\/\\/)([^\\/]*)/, function(m, s, h) { return s + h.toLowerCase().replace(/:443$/, ''); }); }
                """)
            return context
        }

        func advance(_ seconds: TimeInterval) { clock += seconds }
        /// The marks that are on the document now.
        var markedProperties: [String] { document.evaluateScript("Object.getOwnPropertyNames(window).filter(function (n) { return n.indexOf('__sbLeftPDF') === 0; })").toArray() as? [String] ?? ["?"] }

        func read(_ script: String, _ timeout: TimeInterval) async throws -> String {
            allowed.append(timeout)
            return try await SafariBridge.runAppleScript(script, timeout: timeout)
        }

        /// Whether the script hands `_left` over: AppleScript answers with its last statement, which can be another one.
        private static func returnsWhatWasLeft(_ script: String) -> Bool {
            let lines = script.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
            return lines.last { !$0.hasPrefix("end ") } == "return _left"
        }

        func respond(_ script: String) throws -> String {
            if script.contains("set windowCount to count of windows") {
                if listTakes > 0 { Thread.sleep(forTimeInterval: listTakes) }
                return FakeEnumeration.sourceForm([.titledTabs(id: tellsIDs ? 7 : nil, profile: "Home", urls: ["https://conf.example/", at])])
            }
            if script.contains("to get id of window 1") {
                guard tellsIDs else { throw SafariBrowserError.processTimedOut(command: "x", seconds: 1) }
                return "7"
            }
            // #360: `open` asks for the id of the front window, to go on in that very window.
            if script.contains("set _id to id of window 1") {
                guard tellsIDs else { throw SafariBrowserError.processTimedOut(command: "x", seconds: 1) }
                return "7\u{1D}\(currentTab)"
            }
            sent.append(script)
            let parts = script.components(separatedBy: "do JavaScript \"").last!.components(separatedBy: "\" in ")
            let js = parts[0].replacingOccurrences(of: "\\\"", with: "\"").replacingOccurrences(of: "\\\\", with: "\\")
            let reference = parts[1].components(separatedBy: "\n")[0]
            if script.contains("location.href=url") {
                if let name = js.range(of: "__sbLeftPDF_[0-9A-F]{32}", options: .regularExpression) {
                    marks.append(String(js[name]))
                    document.evaluateScript(mark.rawValue.replacingOccurrences(of: "MARK", with: marks.last!))
                }
                var answer = document.evaluateScript(js)!.toString()!
                navigated = Int(Date().timeIntervalSince1970 * 1000)
                if navigationTakes > 0 { Thread.sleep(forTimeInterval: navigationTakes) }
                went = document.evaluateScript("went").flatMap { $0.isNull ? nil : $0.toString() }
                if answer.hasPrefix("SBPDF:"), script.range(of: #"\(index of current tab of (window id 7|window 1)\) & \(character id 29\) & \(id of \1\)"#, options: .regularExpression) != nil {
                    answer += numbers ?? "\u{1D}\(currentTab)\u{1D}7"
                }
                return Self.returnsWhatWasLeft(script) ? answer : ""
            }
            reads += 1
            clock += readTakes
            if failing.map({ reads <= $0 }) ?? true { throw SafariBrowserError.processTimedOut(command: "x", seconds: 1) }
            if case .after(let n, let url) = follows, reads > n, went != nil { document = Self.document(url.absoluteString, type: "text/html", loads: loads.replacingOccurrences(of: "NAVIGATED", with: String(navigated))) }
            // `window 1` is window 7 while that is in front; its tab 2 is the PDF, and every other tab is a web page.
            let window = reference.components(separatedBy: " of ").last!
            let here = window == "window id 7" || window == "window 1" && inFront
            let shown = !here ? 0 : reference.hasPrefix("document of ") ? currentTab : reference.hasPrefix("tab 2 of ") ? 2 : 0
            return (shown == 2 && !isElsewhere ? document : Self.document("https://other.example/", type: "text/html", loads: loadedBefore)).evaluateScript(js)!.toString()
        }
    }

    private func open(_ url: String, _ tab: Tab,
                      target: SafariBridge.TargetDocument = .resolvedTab(windowID: 7, tabInWindow: 2, rematch: nil, profile: nil),
                      pause: @escaping @Sendable (Tab, TimeInterval) -> Void = { $0.advance($1) }) async throws -> String {
        let printed = ExecSubprocessOutputTests.Output()
        let wait = SafariBridge.PDFReadBack(now: { tab.clock }, sleep: { pause(tab, $0) }, read: { try await tab.read($0, $1) })
        try await SafariBridge.$pdfReadBack.withValue(wait) {
            try await DaemonRequestContext.$appleScriptRunner.withValue({ try tab.respond($0) }) {
                try await SafariBridge.openURL(url, target: target, warnWriter: { printed.append($0) })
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
        XCTAssertEqual(tab.reads, 20, "one every 0.25 s, the last one when the 5 s end")
        XCTAssertEqual(tab.clock, 5, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(tab.allowed.last), 1, accuracy: 0.001, "a tab that hangs does not hold the command for longer")
        XCTAssertTrue(tab.sent.allSatisfy { $0.contains("tab 2 of window id 7") }, "every read is of the tab that was navigated")
    }

    // spectra-scenario: navigation / A tab that shows a PDF keeps its document / another tab is shown meanwhile
    /// The window's current tab was navigated, and another tab is the current one from the second pause on.
    func testAnotherTabShownDuringTheWaitIsNotTakenForTheNewPage() async throws {
        let tab = Tab("https://conf.example/p.pdf")
        let printed = try await open("https://conf.example/news", tab, target: .windowID(7, tabInWindow: nil)) { tab, seconds in
            tab.advance(seconds)
            if tab.clock > 0.3 { tab.currentTab = 3 }
        }
        XCTAssertTrue(printed.hasPrefix("Warning: after 5 s the tab still runs the PDF it showed before (https://conf.example/p.pdf),"), printed)
        XCTAssertTrue(tab.sent[0].contains("in document of window id 7\n"), "the navigation names the window as it did")
        XCTAssertTrue(tab.sent.dropFirst().allSatisfy { $0.hasSuffix("in tab 2 of window id 7") }, tab.sent[1])
        XCTAssertEqual(tab.markedProperties, [])
    }

    // spectra-scenario: navigation / A tab that shows a PDF keeps its document / each way to name the tab
    /// Another window comes to the front, and in window 7 another tab, from the second pause on.
    func testEveryWayToNameTheTabIsReported() async throws {
        for tellsIDs in [true, false] {
            for target: SafariBridge.TargetDocument in [.urlMatch(.contains("p.pdf")), .documentIndex(2), .windowTab(window: 1, tabInWindow: 2), .windowIndex(1), .frontWindow] {
                let tab = Tab("https://conf.example/p.pdf"); tab.tellsIDs = tellsIDs
                let printed = try await open("https://conf.example/news", tab, target: target) { tab, seconds in
                    tab.advance(seconds)
                    if tab.clock > 0.3 { tab.currentTab = 3; tab.inFront = false }
                }
                XCTAssertEqual(tab.went, "https://conf.example/news", "\(target)")
                XCTAssertTrue(printed.hasPrefix("Warning: after 5 s the tab still runs the PDF"), "\(target), ids \(tellsIDs): \(printed)")
                XCTAssertTrue(tab.sent.dropFirst().allSatisfy { $0.hasSuffix("in tab 2 of window id 7") }, "\(target), ids \(tellsIDs): \(tab.sent.last ?? "")")
            }
        }
    }

    // spectra-scenario: navigation / A tab that shows a PDF cannot be asked / another tab at its place
    /// The page that is at the place now loaded before the navigation, so it is not what the navigation brought.
    func testAnotherTabAtThePlaceIsNotTakenForTheNewPage() async throws {
        let tab = Tab("https://conf.example/p.pdf")
        let printed = try await open("https://conf.example/news", tab) { tab, seconds in
            tab.advance(seconds)
            if tab.clock > 0.3 { tab.isElsewhere = true }
        }
        XCTAssertEqual(printed, """
            Note: whether the new page replaced the PDF in the tab could not be checked: the page at the place of the tab \
            is not known to have loaded after the navigation, so the tab may have moved. Look at `location.href` with `js` before relying on it.\n
            """)
        XCTAssertEqual(tab.reads, 2, "it is not waited for")
        // A page that does not say when it loaded is not taken for the new one either.
        for loads in ["undefined", "{}", "{ timeStamp: '5' }", "{ get timeStamp() { throw 1 } }", "{ timeStamp: NaN }"] {
            let tab = Tab("https://conf.example/p.pdf", .after(reads: 1, URL(string: "https://conf.example/news")!)); tab.loads = loads
            let printed = try await open("https://conf.example/news", tab)
            XCTAssertTrue(printed.contains("is not known to have loaded after the navigation"), "\(loads): \(printed)")
        }
    }

    /// The time it is compared with is that of before the navigation, not of after Safari's answer.
    // spectra-scenario: navigation / A tab that shows a PDF goes to the page / the time that counts
    func testThePageOfASlowNavigationIsStillTheNewOne() async throws {
        let tab = Tab("https://conf.example/p.pdf", .after(reads: 1, URL(string: "https://conf.example/news")!))
        tab.answersTheNavigation(after: 0.3)
        // Safari is slow before the navigation as well: what loads in that time is not the new page.
        tab.listTakes = 0.4
        let before = Int(Date().timeIntervalSince1970 * 1000) + 400
        let printed = try await open("https://conf.example/news", tab, target: .urlMatch(.contains("p.pdf")))
        XCTAssertEqual(printed, "")
        // A tenth of a second is taken off, and no more: the clock of a page can be a little behind.
        let number = try XCTUnwrap(tab.sent.last?.range(of: "(?<=age >= )[0-9]+", options: .regularExpression)), since = try XCTUnwrap(Int(tab.sent.last![number]))
        XCTAssertGreaterThanOrEqual(since, before - 100)
        XCTAssertLessThanOrEqual(since, tab.navigated - 100)
    }

    // spectra-scenario: navigation / A tab that shows a PDF keeps its document / the whole command
    func testTheCommandWritesTheWarningOnStandardError() async throws {
        let tab = Tab("https://conf.example/p.pdf")
        let wait = SafariBridge.PDFReadBack(now: { tab.clock }, sleep: { tab.advance($0) })
        let out = JSCommandRoundTripTests.FDCapture(STDOUT_FILENO), err = JSCommandRoundTripTests.FDCapture(STDERR_FILENO)
        out.start(); err.start()
        var failure: Error?
        do {
            try await SafariBridge.$pdfReadBack.withValue(wait) {
                try await DaemonRequestContext.$current.withValue(nil) {
                    try await DaemonRequestContext.$appleScriptRunner.withValue({ try tab.respond($0) }) {
                        try await OpenCommand.parse(["https://conf.example/news", "--window-id", "7", "--tab-in-window", "2"]).run()
                    }
                }
            }
        } catch { failure = error }
        let said = err.stop(), printed = out.stop()
        XCTAssertNil(failure); XCTAssertEqual(printed, "")
        XCTAssertEqual(said.components(separatedBy: "Warning: after 5 s the tab still runs the PDF it showed before (https://conf.example/p.pdf),").count, 2, said)
        XCTAssertEqual(tab.went, "https://conf.example/news")
    }

    // spectra-scenario: navigation / A tab that shows a PDF cannot be asked / its number cannot be read
    func testATabWithoutANumberIsNotGuessed() async throws {
        for numbers in ["", "\u{1D}2", "\u{1D}\u{1D}7", "\u{1D}0\u{1D}7", "\u{1D}2\u{1D}missing value"] {
            let tab = Tab("https://conf.example/p.pdf"); tab.tellsIDs = false; tab.numbers = numbers
            let printed = try await open("https://conf.example/news", tab, target: .frontWindow)
            XCTAssertTrue(printed.hasPrefix("Note: whether the new page replaced the PDF in the tab could not be checked: which tab it is could not be read."), printed)
            XCTAssertEqual(tab.reads, 0)
            XCTAssertEqual(tab.markedProperties.count, 1, "nothing is sent that could take the mark away")
        }
    }

    /// A daemon logs what a script answers, so the query and the fragment stay in the page (#230).
    func testTheAnswerOfTheScriptHasNoQueryAndNoFragment() throws {
        for (url, answer) in [("https://conf.example/p.pdf?token=SECRET#page=1", "https://conf.example/p.pdf?"),
                              ("https://conf.example/p.pdf#SECRET", "https://conf.example/p.pdf#"), ("https://conf.example/p.pdf", "https://conf.example/p.pdf")] {
            for mark in [Tab.Mark.kept, .fixed] {
                let script = SafariBridge.navigationScript(url: "https://conf.example/news", docRef: "tab 2 of window id 7", mark: "__sbLeftPDF_" + String(repeating: "A", count: 32))
                XCTAssertEqual(try Tab(url, mark: mark).respond(script + "\nreturn _left"), (mark == .kept ? "SBPDF:" : "SBPDF?:") + answer)
            }
        }
    }

    // spectra-scenario: document-targeting / open from a PDF with a signed address / the query of the PDF
    func testTheWarningDoesNotShowTheQueryOfThePDF() async throws {
        let printed = try await open("https://conf.example/news", Tab("https://conf.example/p.pdf?X-Signature=SECRET#page=1"))
        XCTAssertTrue(printed.contains("https://conf.example/p.pdf?…"), printed)
        XCTAssertFalse(printed.contains("SECRET"), printed)
    }

    /// WebKit shows both types with its PDF viewer (`save-pdf` takes both).
    func testAPDFOfTheOlderTypeIsReadBack() async throws {
        let printed = try await open("https://conf.example/news", Tab("https://conf.example/p.pdf", type: "text/pdf"))
        XCTAssertTrue(printed.hasPrefix("Warning: after 5 s"), printed)
    }

    /// The other form of the script, for a target that has no window id: the same answer comes back.
    func testTheFormWithoutAWindowIdIsReadBackToo() async throws {
        for script in [try await Self.navigation(target: .windowTab(window: 1, tabInWindow: 2)), try await Self.navigation(target: .windowID(7, tabInWindow: nil))] {
            XCTAssertTrue(script.contains("SBPDF:"), script)
            // The statements that Safari would answer are replaced; what the script hands over is AppleScript's own.
            let lines = script.components(separatedBy: "\n").compactMap { line -> String? in
                if line.contains("do JavaScript") { return "set _left to \"SBPDF:x\"" }
                if line.contains("set URL") || line.contains("get name of") { return nil }
                if line.contains("activate") { return "delay 0" }
                if line.contains("tell application") || line == "end tell" { return nil }
                return line.replacingOccurrences(of: "index of current tab of window id 7", with: "4").replacingOccurrences(of: "id of window id 7", with: "7")
                    .replacingOccurrences(of: "count of windows", with: "1").replacingOccurrences(of: "make new document", with: "error")
                    .replacingOccurrences(of: #" with properties \{.*\}"#, with: "", options: .regularExpression)
            }
            var error: NSDictionary?
            let answer = NSAppleScript(source: lines.joined(separator: "\n"))!.executeAndReturnError(&error)
            XCTAssertNil(error, lines.joined(separator: "\n"))
            XCTAssertEqual(answer.stringValue, script.contains("index of current tab") ? "SBPDF:x\u{1D}4\u{1D}7" : "SBPDF:x")
        }
    }

    /// The script that `openURL` sends to navigate `target`.
    private static func navigation(target: SafariBridge.TargetDocument) async throws -> String {
        let sent = ExecSubprocessOutputTests.Output()
        _ = try await DaemonRequestContext.$appleScriptRunner.withValue({ script in
            if script.contains("location.href=url") { sent.append(script) }
            return script.contains("set windowCount to count of windows")
                ? FakeEnumeration.sourceForm([.titledTabs(id: 7, profile: "Home", urls: ["https://conf.example/", "https://conf.example/p.pdf"])]) : ""
        }) { try await SafariBridge.openURL("https://conf.example/news", target: target) }
        return sent.text
    }

    // spectra-scenario: navigation / A tab that shows a PDF goes to the page / a page with a global of that name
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
        for (tab, why) in [(Tab("https://conf.example/p.pdf", failing: nil), "it gave no answer when the 5 s ended"),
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

    /// What the earlier reads saw does not decide when the last one is not answered; and these are the numbers of the command.
    func testALastReadWithoutAnAnswerLeavesItOpen() async throws {
        let tab = Tab("https://conf.example/p.pdf")
        let printed = try await open("https://conf.example/news", tab, pause: { $0.advance($1); if $0.clock >= 4.9 { $0.failing = nil } })
        XCTAssertGreaterThan(tab.reads, 2)
        XCTAssertTrue(printed.contains("could not be checked") && !printed.contains("Warning: after 5 s"), printed)
        XCTAssertEqual(SafariBridge.PDFReadBack().budget, 5)
        XCTAssertEqual(SafariBridge.PDFReadBack().interval, 0.25)
    }

    /// The 5 seconds end between two reads: one more is made, and the page that came up is seen.
    func testAReadIsMadeAfterTheEndWhenNoneWasUnderWay() async throws {
        final class Calls: @unchecked Sendable { var afterTheRead = 0 }
        let calls = Calls()
        let tab = Tab("https://conf.example/p.pdf", .after(reads: 1, URL(string: "https://conf.example/news")!))
        // The first read is answered at 4.98 s; when the time is asked for again it is 5.01 s.
        let wait = SafariBridge.PDFReadBack(now: {
            if tab.reads == 1 { calls.afterTheRead += 1; if calls.afterTheRead == 2 { tab.advance(0.03) } }
            return tab.clock
        }, sleep: { tab.advance(tab.reads == 0 ? 4.98 : $0) })
        try await SafariBridge.$pdfReadBack.withValue(wait) {
            try await DaemonRequestContext.$appleScriptRunner.withValue({ try tab.respond($0) }) {
                try await SafariBridge.openURL("https://conf.example/news", target: .windowID(7, tabInWindow: 2), warnWriter: { XCTFail($0) })
            }
        }
        XCTAssertEqual(tab.reads, 2)
        XCTAssertEqual(tab.clock, 5.01, accuracy: 0.001)
    }

    /// The document that stays is left as it was: the last read takes the mark away.
    func testTheMarkIsTakenAwayAtTheEnd() async throws {
        let tab = Tab("https://conf.example/p.pdf")
        for _ in 0..<3 { _ = try await open("https://conf.example/news", tab) }
        XCTAssertEqual(tab.marks.count, 3)
        XCTAssertEqual(tab.markedProperties, [])
    }

    /// The process was stopped for ten seconds during a pause: the tab is asked all the same, with a second to answer.
    func testAProcessThatWasStoppedStillAsks() async throws {
        let tab = Tab("https://conf.example/p.pdf")
        let printed = try await open("https://conf.example/news", tab) { tab, seconds in tab.advance(tab.reads == 2 ? 10 : seconds) }
        XCTAssertTrue(printed.hasPrefix("Warning: after 5 s"), printed)
        XCTAssertEqual(tab.reads, 3)
        XCTAssertEqual(tab.markedProperties, [])
        for (allowed, expected) in zip(tab.allowed, [5.75, 5.5, 1]) { XCTAssertEqual(allowed, expected, accuracy: 0.001) }
    }

    /// A sleep can last longer than asked for: the read after it is the last one all the same, and takes the mark away.
    func testASleepThatRunsPastTheEndIsFollowedByTheLastRead() async throws {
        let tab = Tab("https://conf.example/p.pdf")
        let printed = ExecSubprocessOutputTests.Output()
        let wait = SafariBridge.PDFReadBack(now: { tab.clock }, sleep: { tab.advance(tab.clock > 4.4 ? 0.6 : $0) })
        try await SafariBridge.$pdfReadBack.withValue(wait) {
            try await DaemonRequestContext.$appleScriptRunner.withValue({ try tab.respond($0) }) {
                try await SafariBridge.openURL("https://conf.example/news", target: .resolvedTab(windowID: 7, tabInWindow: 2, rematch: nil, profile: nil),
                                               warnWriter: { printed.append($0) })
            }
        }
        XCTAssertTrue(printed.text.hasPrefix("Warning: after 5 s"), printed.text)
        XCTAssertGreaterThan(tab.clock, 5)
        XCTAssertEqual(tab.markedProperties, [])
    }

    /// A read that was being answered when the 5 seconds ended is the last one, whether it answers or fails.
    func testAReadThatFailsAcrossTheEndIsNotMadeAgain() async throws {
        let tab = Tab("https://conf.example/p.pdf", failing: nil, readTakes: 1.1)
        let printed = try await open("https://conf.example/news", tab)
        XCTAssertEqual(tab.reads, 4)
        XCTAssertTrue(printed.contains("it gave no answer when the 5 s ended"), printed)
    }

    /// The address could not be set by JavaScript; `set URL` follows, and nothing is read back, so nothing stays marked.
    func testANavigationThatThrowsLeavesNoMark() async throws {
        let tab = Tab("https://conf.example/p.pdf", resolver: "Object.defineProperty(location, 'href', { get: function () { return at; }, set: function () { throw new Error('no'); } });")
        _ = try await open("https://conf.example/news", tab)
        XCTAssertEqual(tab.marks.count, 1)
        XCTAssertEqual(tab.markedProperties, [])
    }

    /// An answer that comes more than a second after the 5 seconds says nothing about them.
    func testAnAnswerThatComesTooLateIsNotUsed() async throws {
        let printed = try await open("https://conf.example/news", Tab("https://conf.example/p.pdf", readTakes: 3))
        XCTAssertTrue(printed.hasPrefix("Note: whether the new page replaced the PDF"), printed)
    }

    /// When the page cannot say whether the new address is another place in the PDF, the document is read back.
    func testAnAddressThatThePageCannotResolveIsReadBack() async throws {
        for resolver in ["URL = function () { throw new TypeError('no'); };", "URL = function () {};"] {
            let tab = Tab("https://conf.example/p.pdf", resolver: resolver)
            let printed = try await open("https://conf.example/p.pdf#page=2", tab)
            XCTAssertTrue(printed.hasPrefix("Warning: after 5 s"), printed)
            XCTAssertEqual(tab.went, "https://conf.example/p.pdf#page=2")
        }
    }

    /// Two `open` on one PDF at the same time: each looks for its own mark, so neither takes the other's for a new page.
    func testTheMarkOfAnotherOpenIsNotANewDocument() async throws {
        let tab = Tab("https://conf.example/p.pdf")
        let first = ExecSubprocessOutputTests.Output(), second = ExecSubprocessOutputTests.Output()
        let begun = ExecSubprocessOutputTests.Output()
        let target = SafariBridge.TargetDocument.resolvedTab(windowID: 7, tabInWindow: 2, rematch: nil, profile: nil)
        // The second one navigates while the first one waits for its first read.
        let inner = SafariBridge.PDFReadBack(now: { tab.clock }, sleep: { tab.advance($0) })
        let outer = SafariBridge.PDFReadBack(now: { tab.clock }, sleep: { pause in
            if begun.text.isEmpty {
                begun.append("yes")
                try await SafariBridge.$pdfReadBack.withValue(inner) {
                    try await SafariBridge.openURL("https://conf.example/b", target: target, warnWriter: { second.append($0) })
                }
            }
            tab.advance(pause)
        })
        try await SafariBridge.$pdfReadBack.withValue(outer) {
            try await DaemonRequestContext.$appleScriptRunner.withValue({ try tab.respond($0) }) {
                try await SafariBridge.openURL("https://conf.example/a", target: target, warnWriter: { first.append($0) })
            }
        }
        XCTAssertEqual(Set(tab.marks).count, 2, "\(tab.marks)")
        for said in [first.text, second.text] {
            XCTAssertTrue(said.hasPrefix("Warning: after 5 s"), said)
            XCTAssertEqual(said.components(separatedBy: "Warning:").count, 2, said)
        }
        XCTAssertFalse(tab.sent.contains { $0.contains("window.__sbLeftPDF ") }, "no name that two calls share")
    }

    /// A page that comes up just before the 5 seconds end is not reported.
    func testAPageThatComesUpAtTheEndIsSeen() async throws {
        let tab = Tab("https://conf.example/p.pdf", .after(reads: 19, URL(string: "https://conf.example/news")!))
        let printed = try await open("https://conf.example/news", tab)
        XCTAssertEqual(printed, "")
        XCTAssertEqual(tab.clock, 5, accuracy: 0.001)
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
