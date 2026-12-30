import JavaScriptCore
import XCTest
@testable import SafariBrowser

private enum FakeClearWindows {
    /// These windows were looked at and have no dialog.
    static func observation(ids: [Int]) -> WindowDialogObservation {
        var snapshot = DialogTreeSnapshot<Int>()
        snapshot.observedWindowIDs = Set(ids)
        return WindowDialogObservation(snapshot: snapshot)
    }
}

/// #321: a hidden page is not drawn; the commands that read a page say so.
final class PageVisibilityTests: XCTestCase, @unchecked Sendable {
    typealias FakeSafari = JSCommandRoundTripTests.FakeSafari
    typealias FDCapture = JSCommandRoundTripTests.FDCapture

    private final class Lines: @unchecked Sendable {
        private let lock = NSLock(); private var items: [String] = []
        func add(_ line: String) { lock.withLock { items.append(line) } }
        var all: [String] { lock.withLock { items } }
    }

    /// Runs `body` with a Safari that answers the state in front of every reply whose script asks for it.
    private func warnings(state: String, _ body: () async throws -> Void, scripts: Lines = Lines(), fake: FakeSafari = FakeSafari(),
                          unanswered: @escaping @Sendable (String) -> Bool = { _ in false }, address: String = "https://w1.example/53") async throws -> [String] {
        let warned = Lines()
        let context = DaemonRequestContext(probe: { _ in .clear }, environment: [:])
        try await PageVisibilityWatch.$warn.withValue({ warned.add($0) }) {
            try await DaemonRequestContext.$current.withValue(context) {
                try await DaemonRequestContext.$appleScriptRunner.withValue({ script in
                    scripts.add(script)
                    if unanswered(script) { return "" }
                    if script.hasSuffix("return _v") { return state.isEmpty ? "" : "\(state)\u{1D}\(address)" } // asked apart, with where it was
                    // `get count`, and `get value` of `li`: a number, whose script gives no state.
                    if script.contains("'li'") || script.contains("\\\"li\\\"") { return "3.0" }
                    if script.contains("querySelectorAll"), script.contains(").length") { return "3.0" }
                    // `wait` asks in its own JavaScript.
                    if script.contains("? 'true' : '') + '|' + ") { return "|\(state)" }
                    let reply = script.contains("set _r to text of") ? "native" : script.contains("set _r to source of") ? "<html>" : try fake.respond(script)
                    return script.contains("document.visibilityState") ? " SBV:\(state)\u{1D}\(reply)" : reply
                }) { try await body() }
            }
        }
        return warned.all
    }

    private let target = ["--window", "1", "--tab-in-window", "53"]

    // spectra-scenario: page-visibility / A command reads a hidden page / js on a background tab
    /// The command's own stderr. Only tab 53 is hidden here.
    func testJSOnABackgroundTabWritesOneLineToStandardError() async throws {
        for (tab, line) in [("53", PageVisibility.warning + "\n"), ("1", "")] {
            let fake = FakeSafari()
            var printed = "", said = ""
            let context = DaemonRequestContext(probe: { _ in .clear }, environment: [:])
            let out = FDCapture(STDOUT_FILENO), err = FDCapture(STDERR_FILENO); out.start(); err.start()
            var code: Int32 = -1
            await DaemonRequestContext.$appleScriptRunner.withValue({ script in
                let reply = try fake.respond(script)
                guard script.contains("document.visibilityState") else { return reply }
                return " SBV:\(script.contains("tab 53 of") ? "hidden" : "visible")\u{1D}\(reply)"
            }) {
                await DaemonRequestContext.$current.withValue(context) {
                    code = await CLIExecution.execute(arguments: ["js", "--window", "1", "--tab-in-window", tab, "location.host"], mode: .persistent, environment: [:])
                }
            }
            said = err.stop(); printed = out.stop()
            XCTAssertEqual(code, 0, said)
            XCTAssertEqual(printed, "hello\n")
            XCTAssertEqual(said, line)
        }
    }

    func testJSOnAHiddenPageWarnsOnceAndPrintsItsValue() async throws {
        let scripts = Lines()
        var printed = ""
        let warned = try await warnings(state: "hidden", {
            let out = FDCapture(STDOUT_FILENO); out.start()
            do { try await JSCommand.parse(target + ["location.host"]).run() } catch { _ = out.stop(); throw error }
            printed = out.stop()
        }, scripts: scripts)
        XCTAssertEqual(printed, "hello\n")
        XCTAssertEqual(warned, [PageVisibility.warning + "\n"])
        XCTAssertTrue(PageVisibility.warning.hasPrefix("Warning: the page is hidden:"))
        XCTAssertEqual(scripts.all.count, 2, "the anchor and one script: the state costs no script of its own")
        let read = try XCTUnwrap(scripts.all.last)
        XCTAssertEqual(read.components(separatedBy: "in tab 53 of").count - 1, 2, "the code and the question go to the same tab: \(read)")
    }

    // spectra-scenario: page-visibility / A command reads a page that is not known to be hidden / visible, or no answer
    func testAVisiblePageAndAnUnreadStateAreSilent() async throws {
        for state in ["visible", "", "prerender"] {
            var stderr = ""
            let warned = try await warnings(state: state) {
                let out = FDCapture(STDOUT_FILENO), err = FDCapture(STDERR_FILENO); out.start(); err.start()
                defer { stderr = err.stop(); _ = out.stop() }
                try await JSCommand.parse(target + ["location.host"]).run()
            }
            XCTAssertEqual(warned, [], state)
            XCTAssertEqual(stderr, "", state)
        }
    }

    func testEveryReadingCommandAsks() async throws {
        let commands: [(String, () async throws -> Void)] = [
            ("get text", { try await GetText.parse(self.target).run() }),
            ("get source", { try await GetSource.parse(self.target).run() }),
            ("get html", { try await GetHTML.parse(self.target + ["p"]).run() }),
            ("get value", { try await GetValue.parse(self.target + ["p"]).run() }),
            ("get value, a number", { try await GetValue.parse(self.target + ["li"]).run() }),
            ("get attr", { try await GetAttr.parse(self.target + ["p", "id"]).run() }),
            ("get count", { try await GetCount.parse(self.target + ["p"]).run() }),
            ("get box", { try await GetBox.parse(self.target + ["p"]).run() }),
            ("snapshot", { try await SnapshotCommand.parse(self.target).run() }),
        ]
        for (name, run) in commands {
            let scripts = Lines()
            let warned = try await warnings(state: "hidden", {
                let out = FDCapture(STDOUT_FILENO); out.start()
                defer { _ = out.stop() }
                try? await run() // the stand-in's answer need not be one the command can use
            }, scripts: scripts)
            XCTAssertEqual(warned.count, 1, name)
            assertAsked(scripts, tab: 53, name)
        }
    }

    /// Every question goes to that tab, and there is one.
    private func assertAsked(_ scripts: Lines, tab: Int, _ label: String, line: UInt = #line) {
        let places = scripts.all.flatMap { $0.components(separatedBy: "\n") }
            .filter { $0.contains("do JavaScript \"document.visibilityState\"") || $0.contains(PageVisibilityWatch.markedQuestion.escapedForAppleScript) }
            .compactMap { $0.components(separatedBy: "\" in ").last }
        XCTAssertFalse(places.isEmpty, label, line: line)
        for place in places { XCTAssertTrue(place.hasPrefix("tab \(tab) of window"), "\(label): \(place)", line: line) }
    }

    /// The tab is followed when one to its left closes, and the question goes to where it is then.
    func testAWaitAsksInTheTabItFollowed() async throws {
        let fake = FakeSafari(), scripts = Lines()
        fake.closeWindow1Tab1AfterFirstWindowRead = true
        _ = try await warnings(state: "hidden", {
            do {
                try await WaitCommand.parse(["--for-url", "never", "--timeout", "1200", "--url", "w1.example/53"]).run()
                XCTFail("it never holds")
            } catch SafariBrowserError.timeout {}
        }, scripts: scripts, fake: fake)
        assertAsked(scripts, tab: 52, "wait --for-url")
    }

    func testTheDocumentsStepOfExecGivesTheVisibility() async throws {
        let fake = FakeSafari()
        var rows: [[String: Any]] = []
        _ = try await warnings(state: "visible", {
            let output = try await InProcessStepDispatcher().dispatch(cmd: "documents", args: [], sharedTargetArgs: [])
            rows = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(output.utf8)) as? [[String: Any]])
        }, fake: fake)
        XCTAssertTrue(rows.contains { $0["visibility"] as? String == "hidden" }, "a background tab: \(rows.first ?? [:])")
    }

    /// Preparing the place for a large result is no read: the question goes along with the code. It is asked only when
    /// the answer is a text, so the code that stores the result has to give one.
    // spectra-scenario: page-visibility / A command reads a hidden page / a large result
    func testALargeResultIsAskedAboutWhereTheCodeRuns() async throws {
        let scripts = Lines(), page = FakePage()
        try await PageVisibilityWatch.$warn.withValue({ _ in }) {
            try await DaemonRequestContext.$current.withValue(DaemonRequestContext(probe: { _ in .clear }, environment: [:])) {
                try await DaemonRequestContext.$appleScriptRunner.withValue({ script in
                    if script == SafariBridge.tabAnchorScript(windowID: 71) { return "71\u{1d}3" }
                    scripts.add(script)
                    return try page.respond(script)
                }) {
                    let out = FDCapture(STDOUT_FILENO); out.start()
                    defer { _ = out.stop() }
                    try await JSCommand.parse(["--large", "--window-id", "71", "--tab-in-window", "2", "'__code'"]).run()
                }
            }
        }
        let asking = scripts.all.filter { $0.contains("visibilityState") }
        XCTAssertFalse(asking.isEmpty)
        XCTAssertTrue(try XCTUnwrap(asking.first).contains("'__code'"), asking[0])
        XCTAssertNotEqual(scripts.all.first, asking.first, "the place is prepared before, without the question")
        XCTAssertEqual(page.evaluate("typeof (\(ResultSlot.make().storeScript("'x'")))"), "string")
    }

    func testCommandsThatDoNotReadThePageDoNotAsk() async throws {
        let scripts = Lines()
        let warned = try await warnings(state: "hidden", {
            let out = FDCapture(STDOUT_FILENO); out.start()
            defer { _ = out.stop() }
            try? await ClickCommand.parse(self.target + ["p"]).run()
            try? await GetTitle.parse(self.target).run()
        }, scripts: scripts)
        XCTAssertEqual(warned, [])
        XCTAssertFalse(scripts.all.contains { $0.contains("visibilityState") })
    }

    // spectra-scenario: page-visibility / wait times out on a hidden page / the reason is in the error
    func testWaitNamesTheHiddenPageAtItsTimeoutOnly() async throws {
        for (state, reason) in [("hidden", true), ("visible", false)] {
            let warned = try await warnings(state: state) {
                do {
                    try await WaitCommand.parse(["--js", "window.ready", "--timeout", "600"] + target).run()
                    XCTFail("the condition never holds")
                } catch let error as SafariBrowserError {
                    let text = error.errorDescription ?? ""
                    XCTAssertTrue(text.hasPrefix("Timeout after 600 ms"), text)
                    XCTAssertEqual(text.contains("The page was hidden when it was last read"), reason, text)
                }
            }
            XCTAssertEqual(warned.count, reason ? 1 : 0, "one warning however many polls")
        }
    }

    /// `wait --for-url` reads no page, and a condition that does not parse gives no state: both ask once, at the end,
    /// in the tab the wait looked at last.
    // spectra-scenario: page-visibility / wait times out on a hidden page / asked at the end
    // spectra-scenario: page-visibility / The state cannot be tied to the page that was read / the question by itself
    func testAWaitThatHasNoStateAsksForItAtItsTimeout() async throws {
        for args in [["--for-url", "never"], ["--js", "window.ready;"]] {
            for state in ["hidden", "visible", ""] {
                let scripts = Lines()
                let warned = try await warnings(state: state, {
                    do {
                        try await WaitCommand.parse(args + ["--timeout", "600"] + self.target).run()
                        XCTFail("it never holds")
                    } catch let error as SafariBrowserError {
                        let text = error.errorDescription ?? ""
                        XCTAssertTrue(text.hasPrefix("Timeout after 600 ms"), text)
                        XCTAssertEqual(text.contains("The page was hidden when it was last read"), state == "hidden", "\(args) \(state): \(text)")
                        // spectra-scenario: wait / a condition that cannot run / the condition does not parse
                        for part in ["The condition was never answered", "may not have run", "one expression"] {
                            XCTAssertEqual(text.contains(part), args[0] == "--js", "\(args) \(state) \(part): \(text)")
                        }
                        if args[0] == "--js", let condition = text.range(of: "The condition"), let hidden = text.range(of: "The page was hidden") {
                            XCTAssertLessThan(condition.lowerBound, hidden.lowerBound, "the condition comes first")
                        }
                    }
                }, scripts: scripts, unanswered: { $0.contains("window.ready;") })
                XCTAssertEqual(warned.count, args[0] == "--js" && state == "hidden" ? 1 : 0, "\(args) \(state)")
                let asked = scripts.all.filter { $0.hasSuffix("return _v") }
                XCTAssertEqual(asked.count, 1, "\(args) \(state)")
                XCTAssertTrue(asked.allSatisfy { $0.contains("in tab 53 of window id") }, "\(asked)")
                XCTAssertEqual(asked.map { $0.contains("URL of") }, [args[0] == "--for-url"], "an address that nothing is compared with is not asked for")
            }
        }
    }

    // spectra-scenario: page-visibility / The state cannot be tied to the page that was read / at the end of a wait
    func testAWaitTakesNoStateFromAPageWithAnotherAddress() async throws {
        for (address, says) in [("https://w1.example/53", true), ("https://b.example/", false)] {
            _ = try await warnings(state: "hidden", {
                do {
                    try await WaitCommand.parse(["--for-url", "never", "--timeout", "600"] + self.target).run(); XCTFail("it never holds")
                } catch let error as SafariBrowserError {
                    XCTAssertEqual((error.errorDescription ?? "").contains("The page was hidden"), says, address)
                }
            }, address: address)
        }
        // The tab in front, whose address is read in another way: one that has it, another one, and a tab without any.
        for (read, address, says) in [("https://a.example/", "https://a.example/", true), ("https://a.example/", "https://b.example/", false),
                                      ("missing value", "", true), ("", "", true), ("missing value", "https://b.example/", false)] {
            let context = DaemonRequestContext(probe: { _ in .clear }, environment: [:])
            await DaemonRequestContext.$current.withValue(context) {
                await DaemonRequestContext.$appleScriptRunner.withValue({ script in
                    if script.hasSuffix("return _v") { return "hidden\u{1D}\(address)" }
                    return script.contains("get URL of tab 2 of _w") ? read : "7\u{1D}2"
                }) {
                    do {
                        try await WaitCommand.parse(["--for-url", "never", "--timeout", "1"]).run(); XCTFail("it never holds")
                    } catch {
                        XCTAssertTrue(error.localizedDescription.hasPrefix("Timeout after"), "\(error)")
                        XCTAssertEqual(error.localizedDescription.contains("The page was hidden"), says, "\(read), \(address)")
                    }
                }
            }
        }
    }

    /// The wait that ends well asks nothing more.
    func testAWaitForAnAddressThatComesAsksForNoState() async throws {
        let scripts = Lines()
        _ = try await warnings(state: "hidden", { try await WaitCommand.parse(["--for-url", "http", "--timeout", "600"] + self.target).run() }, scripts: scripts)
        XCTAssertFalse(scripts.all.contains { $0.contains("visibilityState") }, "\(scripts.all)")
    }

    func testAStateThatCannotBeReadDoesNotHideTheLastOne() async throws {
        try await PageVisibilityWatch.$warn.withValue({ _ in }) {
            try await PageVisibilityWatch.reading {
                let watch = try XCTUnwrap(PageVisibilityWatch.current)
                watch.note(.hidden); watch.note(.unknown)
                XCTAssertEqual(watch.last, .hidden)
                watch.note(.visible)
                XCTAssertEqual(watch.last, .visible)
            }
        }
    }

    /// `get count` asks once, by itself; `get value` asks again only when its answer is no text, whose script did not ask.
    func testANumberIsAskedForOnceAtThePlaceThatWasRead() async throws {
        for (command, asked) in [("count", 1), ("value li", 1), ("value p", 1)] {
            let scripts = Lines()
            _ = try await warnings(state: "", {
                let out = FDCapture(STDOUT_FILENO); out.start()
                defer { _ = out.stop() }
                switch command {
                case "count": try await GetCount.parse(target + ["p"]).run()
                case "value li": try await GetValue.parse(target + ["li"]).run()
                default: try? await GetValue.parse(target + ["p"]).run()
                }
            }, scripts: scripts)
            // A read of a value asks behind its own answer, and only when that is a text.
            let conditional = scripts.all.filter { $0.contains("if _text then") }
            XCTAssertEqual(conditional.count, command == "count" ? 0 : 1, command)
            let asking = scripts.all.filter { $0.contains("document.visibilityState") && !(command == "value li" && $0.contains("if _text then")) }
            if command != "value p" {
                XCTAssertTrue(asking.allSatisfy { $0.contains(PageVisibilityWatch.markedQuestion.escapedForAppleScript) }, "only the page that was read answers")
                XCTAssertFalse(asking.contains { $0.contains("URL of") }, "the mark tells the page; a daemon would log its address")
            }
            XCTAssertEqual(asking.count, asked, command)
            XCTAssertTrue(asking.allSatisfy { $0.contains("tab 53 of") }, "\(asking)")
            if command != "value p" { XCTAssertTrue(scripts.all.last!.hasSuffix("return _v"), "nothing is looked up again") }
        }
    }

    /// The page that was read has the mark; one that came to its place, or a mark that is old, gives no state.
    // spectra-scenario: page-visibility / The state cannot be tied to the page that was read / behind a number
    func testOnlyThePageThatWasReadAnswersBehindANumber() async throws {
        func page(_ clock: String) throws -> JSContext {
            let context = try XCTUnwrap(JSContext())
            context.evaluateScript("var window = this, now = 1000, Date = { now: function() { return \(clock) } }, document = { visibilityState: 'hidden', querySelector: function(s) { return { value: 7 } }, querySelectorAll: function(s) { if (s === '[') throw new Error('selector'); return { length: 3 } } }")
            context.exceptionHandler = { _, _ in }
            return context
        }
        let question = PageVisibilityWatch.markedQuestion
        // What the commands send, run in a page: a number, a number that is a value, and a selector that throws.
        var reads: [(js: String, gives: String)] = []
        for (command, gives) in [(["count", "li"], "3"), (["value", "li"], "7"), (["count", "["], "!Error: selector")] {
            let sent = Lines()
            _ = try? await warnings(state: "", {
                let out = FDCapture(STDOUT_FILENO); out.start()
                defer { _ = out.stop() }
                if command[0] == "count" { try await GetCount.parse(target + [command[1]]).run() } else { try await GetValue.parse(target + [command[1]]).run() }
            }, scripts: sent)
            let script = try XCTUnwrap(sent.all.first { $0.contains("querySelector") })
            let js = script.components(separatedBy: "do JavaScript \"").dropFirst().first { $0.contains("querySelector") }!.components(separatedBy: "\" in ")[0]
            reads.append((js.replacingOccurrences(of: "\\\"", with: "\"").replacingOccurrences(of: "\\\\", with: "\\"), gives))
        }
        for read in reads {
        for (clock, later, state) in [("now", 1500, "hidden"), ("now", 12_000, ""), ("now", 500, ""), ("undefined", 1500, "")] {
            let read_ = try page(clock), other = try page(clock)
            let gave = read_.evaluateScript(read.js)
            XCTAssertEqual(gave?.toString(), read.gives, read.js)
            read_.evaluateScript("now = \(later)")
            XCTAssertEqual(other.evaluateScript(question)?.toString(), "", "another page")
            XCTAssertEqual(read_.evaluateScript(question)?.toString(), state, "\(clock) \(later)")
            XCTAssertEqual(read_.evaluateScript("Object.keys(window).filter(function(k){ return k.indexOf('__sb') === 0 }).length")?.toInt32(), 0, "the mark is gone")
            XCTAssertEqual(read_.evaluateScript(question)?.toString(), "", "it is asked once")
        }
        }
        // A mark that nobody asked for is swept as a slot is, by the next call that makes one, after ten minutes.
        let left = try page("now")
        left.evaluateScript(PageVisibilityWatch.leaveMark)
        for (later, marks) in [(601_000, 1), (601_001, 0)] {
            left.evaluateScript("now = \(later)"); left.evaluateScript(ResultSlot.sweepExpression)
            XCTAssertEqual(left.evaluateScript("Object.keys(window).filter(function(k){ return k.indexOf('__sb') === 0 }).length")?.toInt32(), Int32(marks), "\(later)")
        }
    }

    /// The JavaScript of a poll, run: a page that replaced the property keeps its condition.
    func testNeitherTheConditionNorThePropertyTakesTheOtherWithIt() async throws {
        let sent = Lines()
        _ = try? await warnings(state: "visible", { try await WaitCommand.parse(["--js", "window.ready", "--timeout", "1"] + target).run() }, scripts: sent)
        let script = try XCTUnwrap(sent.all.first { $0.contains("window.ready") })
        XCTAssertTrue(script.contains(WaitCommand.pollScript("window.ready").escapedForAppleScript), script)
        for (condition, page, answer) in [
            ("window.ready", "({ get visibilityState() { throw 1 } })", "true|"), ("window.ready", "({ visibilityState: 'hidden' })", "true|hidden"),
            ("window.ready", "({ visibilityState: Symbol() })", "true|"), ("window.ready", "({ visibilityState: 'visible ' })", "true|"),
            ("window.ready", "({ visibilityState: { toString() { return 'hidden' } } })", "true|"),
            ("window.viewer.ready", "({ visibilityState: 'hidden' })", "|hidden"), ("ok + state + holds", "({ visibilityState: 'visible' })", "true|visible"),
            ("window.no", "({ visibilityState: 'hidden' })", "|hidden"),
            // The condition comes first, also when it changes what the property answers, or the property changes it.
            ("(document.visibilityState = 'hidden', window.ready)", "({ visibilityState: 'visible' })", "true|hidden"),
            ("window.ready", "({ get visibilityState() { window.ready = 0; return 'visible' } })", "true|visible"),
        ] {
            let context = try XCTUnwrap(JSContext())
            context.evaluateScript("var window = { ready: 1 }, ok = 1, state = 1, holds = 1; var document = \(page)")
            XCTAssertEqual(context.evaluateScript(WaitCommand.pollScript(condition))?.toString(), answer, condition)
        }
    }

    /// The condition runs where it always ran: what it declares through `eval` is there at the next poll.
    func testAConditionKeepsItsOwnVariablesFromPollToPoll() throws {
        let context = try XCTUnwrap(JSContext())
        context.evaluateScript("var document = { visibilityState: 'visible' }")
        let poll = WaitCommand.pollScript("eval('var tries = (typeof tries == \"undefined\" ? 0 : tries) + 1'), tries > 1")
        XCTAssertEqual(context.evaluateScript(poll)?.toString(), "|visible")
        XCTAssertEqual(context.evaluateScript(poll)?.toString(), "true|visible")
    }

    // MARK: - the AppleScript half, run for real without Safari

    /// `x` shows `before` when the read begins and `after` behind the question; the read takes `seconds` by the clock.
    private func run(_ script: String, state: String, reply: String, before: String = "\"https://a.example/\"", after: String? = nil,
                     seconds: Int = 0) throws -> String? {
        var lines = script.components(separatedBy: "\n")
        let first = lines.firstIndex { $0.contains("URL of x") } ?? -1
        lines = lines.enumerated().map { $1.replacingOccurrences(of: "URL of x", with: $0 == first ? before : after ?? before) }
        let source = lines.joined(separator: "\n")
            .replacingOccurrences(of: "(current date) - _s", with: "\(seconds)")
            .replacingOccurrences(of: "do JavaScript \"document.visibilityState\" in x", with: state)
            .replacingOccurrences(of: "do JavaScript \"code\" in x", with: reply).replacingOccurrences(of: "text of x", with: reply)
        var error: NSDictionary?
        let answer = NSAppleScript(source: source)!.executeAndReturnError(&error)
        XCTAssertNil(error, "\(error ?? [:])\n\(source)")
        return answer.stringValue
    }

    func testTheStateGoesInFrontOfATextReplyAndNothingElseChanges() throws {
        let plain = PageVisibilityWatch.clockStatement + "\n" + PageVisibilityWatch.addressStatement(in: "x", captured: false) + "\n"
            + SafariBridge.doJavaScriptStatement("code", in: "x", captureURL: false, visibility: true)
        let captured = PageVisibilityWatch.clockStatement + "\nset _u to \"https://a.example/\"\n" + PageVisibilityWatch.addressStatement(in: "x", captured: true) + "\n" + SafariBridge.doJavaScriptStatement("code", in: "x", captureURL: true, visibility: true)
        for (state, seen) in [("\"hidden\"", "hidden"), ("delay 0", ""), ("item 5 of {}", ""), ("{\"hidden\"}", ""), ("missing value", ""),
                              ("(\"hidden\" & (character id 29) & \"forged\")", "")] { // a page can replace the property
            XCTAssertEqual(try run(plain, state: state, reply: "\"abc\""), " SBV:\(seen)\u{1D}abc")
            XCTAssertEqual(try run(captured, state: state, reply: "\"abc\""), " SBV:\(seen)\u{1D}https://a.example/\u{1D}abc")
            XCTAssertEqual(try run(captured, state: state, reply: "delay 0"), " SBV:\(seen)\u{1D}https://a.example/\u{1D}")
            XCTAssertEqual(try run(plain, state: state, reply: "delay 0"), " SBV:\(seen)\u{1D}", "code that does not parse answers nothing, and the page its state")
            XCTAssertEqual(try run(plain, state: state, reply: "3.0"), "3", "a number goes back as a number")
        }
        // #467: the state is that of the page that was read, or none; what was read comes back either way.
        // spectra-scenario: page-visibility / The state cannot be tied to the page that was read / another address, a long read
        for (before, after, seconds, seen) in [
            ("\"https://a.example/x\"", "\"https://a.example/x\"", 8, "hidden"), ("\"https://a.example/x\"", "\"https://a.example/X\"", 0, ""),
            ("\"https://a.example/x\"", "\"https://b.example/\"", 0, ""), ("missing value", "missing value", 0, ""), ("\"\"", "\"\"", 0, ""),
            ("\"https://a.example/x\"", "item 5 of {}", 0, ""), ("\"https://a.example/x\"", "\"https://a.example/x\"", 9, ""),
            ("\"https://a.example/x\"", "\"https://a.example/x\"", -1, ""),
        ] {
            XCTAssertEqual(try run(plain, state: "\"hidden\"", reply: "\"abc\"", before: before, after: after, seconds: seconds), " SBV:\(seen)\u{1D}abc", "\(before) \(after) \(seconds)")
        }
        // Safari can take the time to give the address as well: 9 seconds go by in that question here, and none in the read.
        XCTAssertTrue(plain.contains(PageVisibilityWatch.clockStatement + "\n") && plain.contains("(current date) - _s"))
        let slow = plain.replacingOccurrences(of: PageVisibilityWatch.clockStatement, with: "set _s to my clock()")
            .replacingOccurrences(of: "(current date) - _s", with: "(my clock()) - _s") + """

            property _t : 0
            on clock()
                return _t
            end clock
            on address_(seconds_)
                set _t to _t + seconds_
                return "https://a.example/x"
            end address_
            """
        for (seconds, seen) in [(9, ""), (8, "hidden")] {
            XCTAssertEqual(try run(slow, state: "\"hidden\"", reply: "\"abc\"", before: "my address_(\(seconds))", after: "\"https://a.example/x\""), " SBV:\(seen)\u{1D}abc", "\(seconds)")
        }
        // After a long read the page is not asked at all, nor behind a number: this would wait past the test.
        let begun = Date()
        XCTAssertEqual(try run(plain, state: "(do shell script \"sleep 5\")", reply: "3.0"), "3")
        XCTAssertEqual(try run(plain, state: "(do shell script \"sleep 5\")", reply: "\"abc\"", seconds: 9), " SBV:\u{1D}abc")
        XCTAssertLessThan(Date().timeIntervalSince(begun), 4)
    }

    /// The question of a command whose answer cannot carry the state, with values in the place of Safari's answers.
    // spectra-scenario: page-visibility / The state cannot be tied to the page that was read / the question by itself
    func testTheQuestionByItselfGivesTheStateAndTheAddress() async {
        for (state, url, seen, at) in [
            ("\"hidden\"", "\"https://a.example/x\"", "hidden", "https://a.example/x"), ("\"visible\"", "missing value", "visible", ""),
            ("(\"hidden\" & (character id 29) & \"forged\")", "\"https://a.example/x\"", "", ""), ("missing value", "\"https://a.example/x\"", "", ""),
            ("\"HIDDEN2\"", "\"https://a.example/x\"", "", ""),
        ] {
            for (question, address) in [("document.visibilityState", true), ("document.visibilityState", false), (PageVisibilityWatch.markedQuestion, false)] {
                let answer = await DaemonRequestContext.$appleScriptRunner.withValue({ script in
                    try await SafariBridge.runShell("/usr/bin/osascript", ["-e", script
                        .replacingOccurrences(of: "tell application \"Safari\"", with: "tell me")
                        .replacingOccurrences(of: "do JavaScript \"\(question.escapedForAppleScript)\" in x", with: state)
                        .replacingOccurrences(of: "URL of x", with: url)], timeout: 60)
                }) { await SafariBridge.readVisibility(in: "x", asking: question, address: address) }
                XCTAssertEqual(answer.state, seen, "\(state) \(question)")
                XCTAssertEqual(answer.url, address ? at : "", "\(state) \(question)")
            }
        }
    }

    /// The whole scripts that the commands send, with values in the place of Safari's answers.
    // spectra-scenario: page-visibility / The state cannot be tied to the page that was read / the whole script
    func testTheScriptsOfTheCommandsCompareTheAddress() throws {
        let place = SafariBridge.TargetDocument.windowID(7, tabInWindow: 2)
        let pattern = SafariBridge.TargetDocument.resolvedTab(windowID: 7, tabInWindow: 2, rematch: .contains("a.example"), profile: nil)
        let ref = "tab 2 of window id 7"
        var scripts: [(name: String, script: String)] = []
        for target in [place, pattern, .anchoredCurrentTab(windowID: 7, tabInWindow: 2, profile: nil)] {
            for captureURL in [false, true] {
                scripts.append(("\(target) \(captureURL)", SafariBridge.jsDispatchScript("code", docRef: ref, target: target, captureURL: captureURL, visibility: true)))
            }
        }
        for target in [nil, pattern] { scripts.append(("text \(String(describing: target))", SafariBridge.propertyReadScript("text", docRef: ref, checking: target, visibility: true))) }
        for (name, script) in scripts {
            // When the read begins, and where: before the page is read, and before a check that the read relies on.
            func at(_ text: String) throws -> String.Index { try XCTUnwrap(script.range(of: text), "\(text) in \(name): \(script)").lowerBound }
            let checks = script.range(of: "then error \"")?.lowerBound, read = try at("set _r to ")
            for noted in ["set _s to current date", "set _a to "] { XCTAssertLessThan(try at(noted), min(checks ?? read, read), "\(noted) in \(name)") }
            // The time counts from before anything is asked of Safari (#541).
            let clock = try at("set _s to current date")
            for asks in [" of _w", "window id", "URL of"] {
                if let first = script.range(of: asks)?.lowerBound { XCTAssertLessThan(clock, first, "\(asks) in \(name)") }
            }
            let bare = script.replacingOccurrences(of: ref, with: "x").replacingOccurrences(of: "tab 2 of _w", with: "x")
                .replacingOccurrences(of: "index of current tab of _w", with: "2").replacingOccurrences(of: "window id 7\n", with: "7\n")
                .replacingOccurrences(of: "set _t to x\n", with: "\n").replacingOccurrences(of: "of _t", with: "of x").replacingOccurrences(of: "in _t", with: "in x")
                .replacingOccurrences(of: "tell application \"Safari\"", with: "tell me")
            let url = name.hasSuffix("true") ? "https://a.example/\u{1D}" : ""
            for (after, seen) in [(nil, "hidden"), ("\"https://a.example/other\"", "")] {
                XCTAssertEqual(try run(bare, state: "\"hidden\"", reply: "\"abc\"", after: after), " SBV:\(seen)\u{1D}\(url)abc", "\(name), then \(after ?? "the same")")
            }
        }
        // `documents`: the state of each window with the address of the tab that gave it.
        let documents = PageVisibility.script([(71, 2), (72, 1)]).replacingOccurrences(of: "tell application \"Safari\"", with: "tell me")
            .replacingOccurrences(of: "window id (item 1 of _p)", with: "0").replacingOccurrences(of: "(index of current tab of _w)", with: "(item 2 of _p)")
            .replacingOccurrences(of: "do JavaScript \"document.visibilityState\" in tab (item 2 of _p) of _w", with: "\"hidden\"")
            .replacingOccurrences(of: "URL of tab (item 2 of _p) of _w", with: "\"https://a.example/\" & (item 2 of _p)")
        XCTAssertEqual(try run(documents, state: "", reply: ""), "71:hidden\u{1D}https://a.example/2\u{1E}72:hidden\u{1D}https://a.example/1\u{1E}")
        // Only the listed tab is asked, and only while it is the current one: of window 72 that is another tab by now.
        let moved = PageVisibility.script([(71, 2), (72, 1)]).replacingOccurrences(of: "tell application \"Safari\"", with: "tell me")
            .replacingOccurrences(of: "window id (item 1 of _p)", with: "0").replacingOccurrences(of: "(index of current tab of _w)", with: "2")
            .replacingOccurrences(of: "do JavaScript \"document.visibilityState\" in tab (item 2 of _p) of _w", with: "\"hidden\"")
            .replacingOccurrences(of: "URL of tab (item 2 of _p) of _w", with: "\"https://a.example/\" & (item 2 of _p)")
        XCTAssertEqual(try run(moved, state: "", reply: ""), "71:hidden\u{1D}https://a.example/2\u{1E}")
    }

    func testEveryDispatchScriptCompiles() {
        let targets: [SafariBridge.TargetDocument] = [
            .windowID(7, tabInWindow: 2), .anchoredCurrentTab(windowID: 7, tabInWindow: 2, profile: nil),
            .resolvedTab(windowID: 7, tabInWindow: 2, rematch: .contains("a"), profile: nil),
        ]
        for target in targets {
            for captureURL in [false, true] {
                let script = SafariBridge.jsDispatchScript("x", docRef: "tab 2 of window id 7", target: target, captureURL: captureURL, visibility: true)
                var error: NSDictionary?
                XCTAssertTrue(NSAppleScript(source: script)!.compileAndReturnError(&error), "\(error ?? [:])\n\(script)")
                XCTAssertTrue(script.contains("document.visibilityState"), script)
            }
        }
    }

    func testAReplyWithoutTheStateIsLeftAlone() async {
        await PageVisibilityWatch.reading {
            let watch = PageVisibilityWatch.current!
            for reply in ["", "abc", "SBV:", "SBV:hidden", "sbv:hidden\u{1D}x"] { XCTAssertEqual(watch.take(reply), reply) }
            XCTAssertEqual(watch.take("SBV:visible\u{1D}\u{301}x\u{1D}y"), "\u{301}x\u{1D}y")
            XCTAssertEqual(watch.last, .visible)
            XCTAssertEqual(watch.take(" SBV:visible\u{1D}  x"), "  x")
            XCTAssertEqual(watch.take("SBV:visible\u{1D} \n x"), "x", "the daemon trims a reply, so it is trimmed here too")
        }
    }

    // MARK: - documents

    private func document(_ window: Int, _ tab: Int, current: Bool, id: Int?) -> SafariBridge.DocumentInfo {
        SafariBridge.DocumentInfo(index: window * 10 + tab, window: window, tabInWindow: tab, title: "t", url: "https://a.example/",
                                  isCurrent: current, profile: nil, windowID: id)
    }

    func testDocumentsAskTheCurrentTabsInOneScript() async throws {
        let documents = [document(1, 1, current: false, id: 71), document(1, 2, current: true, id: 71), document(2, 1, current: true, id: 72),
                         document(3, 1, current: true, id: 73), document(4, 1, current: true, id: nil), document(5, 1, current: false, id: 75),
                         document(4, 2, current: false, id: nil)]
        let scripts = Lines()
        let free = FakeClearWindows.observation(ids: [71, 72, 73, 75])
        let states = await DaemonRequestContext.$appleScriptRunner.withValue({ scripts.add($0); return "71:visible\u{1D}https://a.example/\u{1E}72:hidden\u{1D}https://a.example/\u{1E}73:visible\u{1D}https://b.example/\u{1E}" }) {
            await PageVisibility.states(of: documents, observation: free)
        }
        // Not known to be free of a dialog: not asked.
        let unasked = await DaemonRequestContext.$appleScriptRunner.withValue({ XCTFail($0); return "" }) {
            await PageVisibility.states(of: documents, observation: .unavailable(reason: "disabled"))
        }
        XCTAssertEqual(unasked, [.hidden, .unknown, .unknown, .unknown, .unknown, .unknown, .unknown])
        XCTAssertEqual(states, [.hidden, .visible, .hidden, .unknown, .unknown, .unknown, .unknown])
        XCTAssertEqual(scripts.all, [PageVisibility.script([(71, 2), (72, 1), (73, 1)])])
        // Two tabs without an address cannot be told apart.
        // spectra-scenario: page-visibility / documents gives the visibility of each tab / no address
        let blank = SafariBridge.DocumentInfo(index: 1, window: 1, tabInWindow: 1, title: "", url: "", isCurrent: true, profile: nil, windowID: 71)
        let blanks = await DaemonRequestContext.$appleScriptRunner.withValue({ _ in "71:visible\u{1D}\u{1E}" }) { await PageVisibility.states(of: [blank], observation: free) }
        XCTAssertEqual(blanks, [.unknown])
        XCTAssertEqual(DocumentsCommand.jsonRows(documents, observation: .unavailable(reason: "disabled"), visibility: states).compactMap { $0["visibility"] as? String },
                       ["hidden", "visible", "hidden", "unknown", "unknown", "unknown", "unknown"])
        let text = DocumentsCommand.formatText(documents, visibility: states)
        XCTAssertTrue(text[0].hasSuffix(" [hidden]") && text[3].hasSuffix(" [visibility unknown]"), "\(text)")
        XCTAssertEqual(text[1], DocumentsCommand.formatText(documents)[1])
        var error: NSDictionary?
        XCTAssertTrue(NSAppleScript(source: scripts.all[0])!.compileAndReturnError(&error), "\(error ?? [:])")
    }

    /// The loop of the script, run without Safari on a clock of its own: which windows are asked.
    func testNoWindowIsAskedFromFiveSecondsOnOrAfterTheClockWasPutBack() throws {
        for (clock, asked) in [([0, 0, 2, 4, 4], "1,2,3,4,"), ([0, 0, 5, 5, 5], "1,"), ([0, 3, 1, 1, 1], "1,")] {
            var lines = PageVisibility.script([(1, 1), (2, 1), (3, 1), (4, 1)]).components(separatedBy: "\n")
            lines.removeAll { $0.contains("application \"Safari\"") || $0 == "end tell" }
            let start = try XCTUnwrap(lines.firstIndex { $0.contains("try") }), end = try XCTUnwrap(lines.firstIndex { $0.contains("end try") })
            lines.replaceSubrange(start...end, with: ["set _out to _out & (item 1 of _p) & \",\""])
            let source = "property _clock : {\(clock.map(String.init).joined(separator: ", "))}\n"
                + "on tick()\nset _t to item 1 of _clock\nset _clock to rest of _clock\nreturn _t\nend tick\n"
                + lines.joined(separator: "\n").replacingOccurrences(of: "current date", with: "my tick()")
            var error: NSDictionary?
            XCTAssertEqual(NSAppleScript(source: source)!.executeAndReturnError(&error).stringValue, asked, "\(clock) \(error ?? [:])\n\(source)")
        }
    }

    // spectra-scenario: page-visibility / documents gives the visibility of each tab / one script for all windows
    /// What the command prints, not what its parts return.
    // spectra-scenario: page-visibility / documents gives the visibility of each tab / another tab at that number
    func testDocumentsPrintsTheVisibilityOfEveryRow() async throws {
        // Window 73 does not answer; then another tab answers for it.
        for third in ["", "73:visible\u{1D}https://e.example/\u{1E}"] {
        var printed = ""
        let asked = Lines()
        _ = try await WindowDialogObservation.$provider.withValue({ FakeClearWindows.observation(ids: [71, 72, 73]) }) {
            try await DaemonRequestContext.$appleScriptRunner.withValue({ script in
                if script.contains("do JavaScript") { asked.add(script); return "71:visible\u{1D}https://b.example/\u{1E}72:hidden\u{1D}https://c.example/\u{1E}" + third }
                return FakeEnumeration.sourceForm([
                    .titledTabs(id: 71, profile: "Work", urls: ["https://a.example/", "https://b.example/"], currentTab: 2),
                    .titledTabs(id: 72, profile: "Work", urls: ["https://c.example/"]),
                    .titledTabs(id: 73, profile: "Work", urls: ["https://d.example/"]),
                ])
            }) {
                let out = FDCapture(STDOUT_FILENO), err = FDCapture(STDERR_FILENO); out.start(); err.start()
                defer { _ = err.stop(); printed = out.stop() }
                try await DocumentsCommand.parse(["--json"]).run()
            }
        }
        let rows = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(printed.utf8)) as? [[String: Any]], printed)
        XCTAssertEqual(rows.map { $0["visibility"] as? String }, ["hidden", "visible", "hidden", "unknown"], printed)
        XCTAssertEqual(asked.all, [PageVisibility.script([(71, 2), (72, 1), (73, 1)])])
        }
    }

    /// What the text listing prints with a targeting flag, and without one.
    func testTheTextListingOfDocumentsMarksHiddenTabs() async throws {
        for (args, marks) in [(["--profile", "Work"], 1), ([], 0)] {
            var printed = ""
            try await WindowDialogObservation.$provider.withValue({ FakeClearWindows.observation(ids: [71]) }) {
                try await DaemonRequestContext.$appleScriptRunner.withValue({ script in
                    if script.contains("visibilityState") { return "71:visible\u{1D}https://b.example/\u{1E}" }
                    return FakeEnumeration.sourceForm([.titledTabs(id: 71, profile: "Work", urls: ["https://a.example/", "https://b.example/"], currentTab: 2)])
                }) {
                    let out = FDCapture(STDOUT_FILENO), err = FDCapture(STDERR_FILENO); out.start(); err.start()
                    defer { _ = err.stop(); printed = out.stop() }
                    try await DocumentsCommand.parse(args).run()
                }
            }
            XCTAssertEqual(printed.components(separatedBy: " [hidden]\n").count - 1, marks, printed)
        }
    }

    func testDocumentsRunsNoJavaScriptWithoutJSONAndTarget() async throws {
        for (args, asks) in [([], false), (["--json"], true), (["--url", "w1.example"], true), (["--profile", "個人"], true)] as [([String], Bool)] {
            let scripts = Lines()
            _ = try await WindowDialogObservation.$provider.withValue({ FakeClearWindows.observation(ids: Array(100...110)) }) {
                try await warnings(state: "visible", {
                    let out = FDCapture(STDOUT_FILENO), err = FDCapture(STDERR_FILENO); out.start(); err.start()
                    defer { _ = err.stop(); _ = out.stop() }
                    try await DocumentsCommand.parse(args).run()
                }, scripts: scripts)
            }
            XCTAssertEqual(scripts.all.filter { $0.contains("do JavaScript") }.count, asks ? 1 : 0, "\(args)")
        }
    }
}

/// The limits that the specification gives for the question. A page that does not answer cannot be faked here, so the
/// text of the scripts is looked at.
final class PageVisibilityLimitTests: XCTestCase {
    func testTheQuestionStandsInsideItsTimeLimit() throws {
        for (script, seconds) in [(PageVisibilityWatch.readStatement(in: "document 1"), "2 seconds"), (PageVisibility.script([(window: 101, tab: 1)]), "1 second")] {
            let start = try XCTUnwrap(script.range(of: "with timeout of \(seconds)\n"), script).upperBound
            let end = try XCTUnwrap(script.range(of: "end timeout"), script).lowerBound
            let question = try XCTUnwrap(script.range(of: "do JavaScript"), script).lowerBound
            XCTAssertTrue(start < question && question < end, script)
        }
    }
}

/// #321: `open --new-window --profile P --allow-hid`.
final class ProfileWindowTests: XCTestCase, @unchecked Sendable {
    private final class Clock: @unchecked Sendable { var now: TimeInterval = 0 }
    private let clock = Clock()
    /// What the last command said on standard error.
    private let said = Said()
    private final class Said: @unchecked Sendable { var text = "" }
    private let available = GUISession { [kCGSessionOnConsoleKey as String: true, kCGSessionLoginDoneKey as String: true] }
    /// What Safari answers when it is asked for the ids of all windows, just before the press.
    private var idsBeforeThePress = "ids:"

    /// The command itself, in a session that can be used and on this test's clock.
    private func open(_ url: String = "https://b.example/") async throws {
        let surroundings = ProfileWindow.Surroundings(session: available, now: { [clock] in clock.now }, sleep: { [clock] in clock.now += $0 })
        let err = JSCommandRoundTripTests.FDCapture(STDERR_FILENO); err.start()
        defer { said.text = err.stop() }
        let answers = DaemonRequestContext.appleScriptRunner, ids = idsBeforeThePress
        try await DaemonRequestContext.$appleScriptRunner.withValue({ $0 == WindowChoice.idsScript ? ids : try await answers?($0) ?? "" }) {
            try await DaemonRequestContext.$current.withValue(DaemonRequestContext(probe: { _ in .clear }, environment: [:])) {
                try await ProfileWindow.$surroundings.withValue(surroundings) {
                    try await OpenCommand.parse([url, "--new-window", "--profile", "Work", "--allow-hid"]).run()
                }
            }
        }
    }

    /// A window that opened while the windows were listed is in no listing before the press, and is not the new one.
    // spectra-scenario: page-visibility / A window opens while the others are listed / the menu opens none
    func testAWindowThatOpenedDuringTheListingIsNotTakenForTheNewOne() async {
        idsBeforeThePress = "ids:101,102,250,"
        let (scripts, error) = await open("PRESSED", opens: [(id: 250, profile: "Work")])
        XCTAssertEqual(error as? ProfileWindow.Failure, .notSeen(.init(profile: "Work", before: [101, 250])))
        XCTAssertTrue(error?.localizedDescription.contains("not among those that were open before the press: 101, 250.") == true, "\(String(describing: error))")
        XCTAssertFalse(scripts.contains { $0.contains("https://b.example/") }, "\(scripts)")
        for answer in ["ids:101,missing value,", ""] {
            idsBeforeThePress = answer
            let (sent, unread) = await open("PRESSED", opens: [])
            XCTAssertEqual(unread as? ProfileWindow.Failure, .unread, answer)
            XCTAssertFalse(sent.contains { $0.contains("System Events") }, "\(sent)")
        }
    }

    /// Opens a window of `profile` with the id 300 (and 301 for `count` 2) once the menu is pressed.
    private func open(_ menu: String, opens: [(id: Int, profile: String)], url: String = "https://b.example/") async -> (scripts: [String], error: Error?) {
        final class Log: @unchecked Sendable { let lock = NSLock(); var scripts: [String] = [] }
        let log = Log()
        do {
            try await DaemonRequestContext.$appleScriptRunner.withValue({ script in
                let pressed = log.lock.withLock { log.scripts.append(script); return log.scripts.contains { $0.contains("System Events") } }
                if script.contains("System Events") { return script.contains("click item 1 of _item") ? menu : "NOT PRESSED" }
                if script.contains("set windowCount to count of windows") {
                    let windows: [(id: Int, profile: String)] = [(101, "Work"), (102, "Home")] + (pressed ? opens : [])
                    return FakeEnumeration.sourceForm(windows.map { .titledTabs(id: $0.id, profile: $0.profile, urls: ["https://a.example/"]) })
                }
                return ""
            }) {
                try await open(url)
            }
            return (log.scripts, nil)
        } catch { return (log.scripts, error) }
    }

    // spectra-scenario: page-visibility / A new window is opened in a profile / the new window gets the page
    func testThePageGoesToTheNewWindowOfTheProfile() async throws {
        let (scripts, error) = await open("PRESSED", opens: [(id: 299, profile: "Home"), (id: 300, profile: "Work")])
        XCTAssertNil(error)
        let navigation = scripts.filter { $0.contains("https://b.example/") }
        XCTAssertEqual(navigation.count, 1)
        XCTAssertTrue(navigation.allSatisfy { $0.contains("window id 300") }, "\(navigation)")
        XCTAssertEqual(said.text, ProfileWindow.warning)
    }

    /// The page a new window starts with would take an address without a scheme as a path of its own site. A window
    /// that another app covers is hidden, so Safari comes to the front.
    // spectra-scenario: page-visibility / A new window is opened in a profile / an address without a scheme
    func testTheAddressIsSetOnTheWindowAndSafariComesToTheFront() async throws {
        let (scripts, error) = await open("PRESSED", opens: [(id: 300, profile: "Work")], url: "b.example/x")
        XCTAssertNil(error)
        let navigation = try XCTUnwrap(scripts.last { $0.contains("b.example/x") })
        XCTAssertFalse(scripts.contains { $0.contains("do JavaScript") }, "\(scripts)")
        let set = try XCTUnwrap(navigation.range(of: "set URL of current tab of window id 300 to \"b.example/x\"")).upperBound
        XCTAssertTrue(navigation[set...].contains("activate"), navigation)
        XCTAssertFalse(navigation[..<set].contains("activate"), "a window that is gone leaves Safari where it was")
    }

    // spectra-scenario: page-visibility / The windows change while they are listed / one listing that cannot be used
    /// The new window can come while the windows are listed; that listing then fails, and the next one shows it.
    func testAListingThatTheNewWindowDisturbsIsTakenAgain() async throws {
        for failure in [SafariBrowserError.appleScriptFailed("execution error: Can’t get window 3. Invalid index. (-1719)"),
                        .windowEnumerationCorrupt(reason: "x", kind: .windowsChanged)] {
            final class Count: @unchecked Sendable { var afterPress = -1; var opened = 0 }
            let count = Count()
            clock.now = 0
            try await DaemonRequestContext.$appleScriptRunner.withValue({ script in
                if script.contains("System Events") { count.afterPress = 0; return "PRESSED" }
                if script.contains("https://b.example/") { count.opened += 1; XCTAssertTrue(script.contains("window id 300"), script); return "" }
                guard script.contains("set windowCount to count of windows") else { return "" }
                guard count.afterPress >= 0 else { return FakeEnumeration.sourceForm([FakeEnumeration.Window]()) }
                count.afterPress += 1
                if count.afterPress == 1 { throw failure }
                return FakeEnumeration.sourceForm([.titledTabs(id: 300, profile: "Work", urls: ["https://a.example/"])])
            }) {
                try await open()
            }
            XCTAssertEqual(count.opened, 1, "\(failure)")
        }
    }

    // spectra-scenario: document-listing / a new window is asked for while a tab closes
    /// Before the press as well: the windows that are there have to be known.
    func testAListingThatFailsBeforeThePressIsTakenAgain() async throws {
        let gone = SafariBrowserError.appleScriptFailed("execution error: Can’t get tab 3 of window 1. Invalid index. (-1719)")
        final class Count: @unchecked Sendable { var listed = 0; var pressed = 0 }
        for failures in [1, SafariBridge.listingReadAttempts] {
            let count = Count()
            clock.now = 0
            do {
                try await DaemonRequestContext.$appleScriptRunner.withValue({ script in
                    if script.contains("System Events") { count.pressed += 1; return "PRESSED" }
                    guard script.contains("set windowCount to count of windows") else { return "" }
                    count.listed += 1
                    if count.listed <= failures { throw gone }
                    return FakeEnumeration.sourceForm(count.pressed == 0 ? [] : [.titledTabs(id: 300, profile: "Work", urls: ["https://a.example/"])])
                }) { try await open() }
                XCTAssertEqual(failures, 1, "three failed reads are the end")
            } catch {
                XCTAssertEqual(failures, SafariBridge.listingReadAttempts, "\(error)")
                XCTAssertTrue(error.localizedDescription.contains("on each of 3 reads"), error.localizedDescription)
            }
            XCTAssertEqual(count.pressed, failures == 1 ? 1 : 0)
        }
    }

    /// Any other failure ends the command, which then says that the menu was pressed.
    func testAListingThatFailsAfterThePressSaysSo() async throws {
        for (failure, reason) in [(SafariBrowserError.processTimedOut(command: "x", seconds: 30) as Error, "timed out after 30 seconds"),
                                  (DaemonClient.Error.requestOutcomeUnknown("the connection closed"), "the connection closed")] {
            clock.now = 0
            do {
                try await DaemonRequestContext.$appleScriptRunner.withValue({ [clock] script in
                    if script.contains("System Events") { return "PRESSED" }
                    if clock.now > 0 { throw failure }
                    return FakeEnumeration.sourceForm([FakeEnumeration.Window]())
                }) { try await open() }
                XCTFail("no list")
            } catch {
                let text = error.localizedDescription
                XCTAssertTrue(text.contains("The menu item was pressed") && text.contains(reason), text)
            }
        }
    }

    /// Being cancelled is no failure of the menu, of the listing or of the page.
    func testACancelledStepStaysCancelled() async throws {
        for step in ["System Events", "set windowCount to count of windows", "https://b.example/"] {
            clock.now = 0
            do {
                try await DaemonRequestContext.$appleScriptRunner.withValue({ [clock] script in
                    if script.contains(step), clock.now > 0 || step == "System Events" { throw CancellationError() }
                    if script.contains("System Events") { return "PRESSED" }
                    return FakeEnumeration.sourceForm(clock.now == 0 ? [] : [.titledTabs(id: 300, profile: "Work", urls: ["https://a.example/"])])
                }) { try await open() }
                XCTFail(step)
            } catch { XCTAssertTrue(error is CancellationError, "\(step): \(error)") }
        }
    }

    /// The menu can have been pressed although no answer came back, whatever kept the answer away.
    // spectra-scenario: page-visibility / The new window cannot be told / no answer from the menu
    func testNoAnswerFromTheMenuIsNotCalledSlow() async throws {
        for (failure, reason) in [(SafariBrowserError.processTimedOut(command: "osascript", seconds: 15) as Error, "timed out after 15 seconds"),
                                  (DaemonClient.Error.requestOutcomeUnknown(DaemonClient.Error.timedOut), "timeout"),
                                  (DaemonClient.Error.requestOutcomeUnknown("the connection closed"), "the connection closed"),
                                  (DaemonClient.Error.remoteError(code: "cancelled", message: "cancelled by daemon shutdown"), "cancelled by daemon shutdown")] {
            do {
                try await DaemonRequestContext.$appleScriptRunner.withValue({ script in
                    if script.contains("System Events") { throw failure }
                    return FakeEnumeration.sourceForm([.titledTabs(id: 101, profile: "Work", urls: ["https://a.example/"])])
                }) { try await open() }
                XCTFail(reason)
            } catch {
                let text = error.localizedDescription
                for words in ["No answer from Safari's menu arrived, so it is not known whether the item was pressed.", reason, "before the press: 101."] {
                    XCTAssertTrue(text.contains(words), text)
                }
                XCTAssertFalse(text.contains("in time"), text)
            }
        }
    }

    /// The window without an id can be the new one as well as the one that has an id.
    // spectra-scenario: page-visibility / The new window cannot be told / one with an id and one without
    func testBesideAWindowWithoutAnIdNoOtherIsNamed() async throws {
        do {
            try await DaemonRequestContext.$appleScriptRunner.withValue({ [clock] script in
                if script.contains("System Events") { return "PRESSED" }
                XCTAssertFalse(script.contains("https://b.example/"))
                return FakeEnumeration.sourceForm(clock.now == 0 ? [] : [300, nil].map { .titledTabs(id: $0, profile: "Work", urls: ["https://a.example/"]) })
            }) { try await open() }
            XCTFail("one has no id")
        } catch {
            let text = error.localizedDescription
            XCTAssertFalse(text.contains("300"), text)
            XCTAssertTrue(text.contains("documents --profile 'Work' --json"), text)
        }
    }

    /// The two menus above the item have their labels too, and nothing is pressed until each of the three is found
    /// exactly once.
    func testNothingIsPressedBeforeTheWholeWayThroughTheMenuIsKnown() throws {
        let lines = ProfileWindow.menuScript(profile: "Work").split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        let way = ["set _file to (menu bar items of menu bar 1 whose name is \"File\" or name is \"檔案\")",
                   "if (count of _file) is not 1 then return \"NO_MENU\"",
                   "set _new to (menu items of menu 1 of item 1 of _file whose name is \"New Window\" or name is \"新增視窗\")",
                   "if (count of _new) is not 1 then return \"NO_MENU\"",
                   "if not (exists menu 1 of item 1 of _new) then return \"NO_MENU\"",
                   "set _item to (menu items of menu 1 of item 1 of _new whose name is \"New Work Window\" or name is \"新增Work視窗\")",
                   "if (count of _item) is not 1 then return \"NO_ITEM\"",
                   "click item 1 of _item", "return \"PRESSED\""]
        XCTAssertEqual(lines.filter { way.contains($0) }, way)
        XCTAssertEqual(lines.filter { $0.contains("click") }.count, 1)
    }

    // spectra-scenario: page-visibility / The new window cannot be told / no item, no window, two windows
    func testWhenTheWindowIsNotCertainThePageIsNotOpened() async throws {
        let cases: [(String, [(id: Int, profile: String)], ProfileWindow.Failure)] = [
            ("NO_MENU", [], .noMenu), ("NO_ITEM", [], .noItem("Work")), ("PRESSED", [(300, "Home")], .notSeen(.init(profile: "Work", before: [101]))),
            ("PRESSED", [(300, "Work"), (301, "Work")], .several(.init(profile: "Work", before: [101], seen: [300, 301]))),
        ]
        var messages: Set<String> = []
        for (menu, opens, expected) in cases {
            let (scripts, error) = await open(menu, opens: opens)
            XCTAssertEqual(error as? ProfileWindow.Failure, expected)
            XCTAssertTrue(scripts.contains { $0.contains("\"New Work Window\"") && $0.contains("\"新增Work視窗\"") }, "\(expected)")
            messages.insert(error?.localizedDescription ?? "")
            XCTAssertFalse(scripts.contains { $0.contains("https://b.example/") }, "\(expected)")
            XCTAssertEqual(scripts.filter { $0.contains("System Events") }.count, 1)
        }
        XCTAssertEqual(messages.count, cases.count, "each says what happened")
    }

    /// A window of the profile that the user opened at the same moment can be listed first.
    func testAWindowThatIsAloneInOneListingOnlyIsNotTaken() async throws {
        final class Count: @unchecked Sendable { var listings = 0; var opened = false }
        let count = Count()
        do {
            try await DaemonRequestContext.$appleScriptRunner.withValue({ script in
                if script.contains("System Events") { return "PRESSED" }
                if script.contains("https://b.example/") { count.opened = true }
                guard script.contains("set windowCount to count of windows") else { return "" }
                count.listings += 1
                return FakeEnumeration.sourceForm((300..<(299 + count.listings)).map { .titledTabs(id: $0, profile: "Work", urls: ["https://a.example/"]) })
            }) {
                try await open()
            }
            XCTFail("two windows")
        } catch { XCTAssertEqual(error as? ProfileWindow.Failure, .several(.init(profile: "Work", before: [], seen: [300, 301]))) }
        XCTAssertFalse(count.opened)
    }

    /// 300 is gone when 301 comes: either could be the one the command opened.
    func testTwoWindowsOneAfterTheOtherAreNotOne() async throws {
        final class Count: @unchecked Sendable { var listings = 0 }
        let count = Count()
        do {
            try await DaemonRequestContext.$appleScriptRunner.withValue({ script in
                if script.contains("System Events") { return "PRESSED" }
                XCTAssertFalse(script.contains("https://b.example/"))
                guard script.contains("set windowCount to count of windows") else { return "" }
                count.listings += 1
                return FakeEnumeration.sourceForm(count.listings == 1 ? [] : [.titledTabs(id: count.listings == 2 ? 300 : 301, profile: "Work", urls: ["https://a.example/"])])
            }) {
                try await open()
            }
            XCTFail("two windows")
        } catch { XCTAssertEqual(error as? ProfileWindow.Failure, .several(.init(profile: "Work", before: [], seen: [300, 301]))) }
    }

    /// A machine that is busy shows the window late. The wait lasts for it, and not longer.
    // spectra-scenario: page-visibility / A new window is opened in a profile / a busy machine
    func testAWindowThatComesLateIsStillTaken() async throws {
        final class Log: @unchecked Sendable { var openedAt: TimeInterval? }
        let log = Log(), clock = clock
        try await DaemonRequestContext.$appleScriptRunner.withValue({ script in
            if script.contains("System Events") { return "PRESSED" }
            if script.contains("https://b.example/") { log.openedAt = clock.now; XCTAssertTrue(script.contains("window id 300"), script) }
            guard script.contains("set windowCount to count of windows") else { return "" }
            return FakeEnumeration.sourceForm(clock.now < 20 ? [] : [.titledTabs(id: 300, profile: "Work", urls: ["https://a.example/"])])
        }) { try await open() }
        let at = try XCTUnwrap(log.openedAt)
        XCTAssertTrue((20..<21).contains(at), "\(at)")
    }

    /// The window that was seen once may be the one that was opened, or one that the user opened. The error names it.
    // spectra-scenario: page-visibility / The new window cannot be told / a window that was seen once
    func testAWindowThatWasSeenOnceIsNamedInTheError() async throws {
        let clock = clock
        do {
            try await DaemonRequestContext.$appleScriptRunner.withValue({ script in
                if script.contains("System Events") { return "PRESSED" }
                XCTAssertFalse(script.contains("https://b.example/"))
                guard script.contains("set windowCount to count of windows") else { return "" }
                return FakeEnumeration.sourceForm(clock.now < ProfileWindow.longestWait - 0.3 ? [] : [.titledTabs(id: 300, profile: "Work", urls: ["https://a.example/"])])
            }) { try await open() }
            XCTFail("too late")
        } catch {
            XCTAssertEqual(error as? ProfileWindow.Failure, .notSeen(.init(profile: "Work", before: [], seen: [300])))
            let text = error.localizedDescription
            XCTAssertTrue(text.contains("--window-id 300"), text)
        }
    }

    /// Whatever ended the command after the press: a window may be there, and the error says how to find it and what to
    /// give it. Taking one that was there before would replace the page of the person.
    // spectra-scenario: page-visibility / The new window cannot be told / how to find it
    func testEveryErrorAfterThePressSaysHowToFindTheWindow() async throws {
        typealias Window = FakeEnumeration.Window
        func window(_ id: Int?) -> Window { .titledTabs(id: id, profile: "Work", urls: ["https://a.example/"]) }
        let old = [window(101), window(102)], slow = SafariBrowserError.processTimedOut(command: "osascript", seconds: 15)
        /// What each listing after the press shows, the last one again and again; nil is a listing that fails.
        let cases: [(name: String, press: Bool, listings: [[Window]?], opens: Bool, seen: Int?)] = [
            ("none is seen", true, [old], true, nil), ("several are seen", true, [old + [window(300), window(301)]], true, nil),
            ("an id cannot be read", true, [old + [window(nil)]], true, nil), ("they cannot be listed", true, [nil], true, nil),
            ("they cannot be listed any more", true, [old + [window(300)], nil], true, 300),
            ("the menu does not answer", false, [old], true, nil), ("the page cannot be opened", true, [old + [window(300)]], false, 300),
        ]
        for (name, press, listings, opens, seen) in cases {
            clock.now = 0
            final class Count: @unchecked Sendable { var after = -1 }
            let count = Count()
            do {
                try await DaemonRequestContext.$appleScriptRunner.withValue({ script in
                    if script.contains("System Events") { count.after = 0; if press { return "PRESSED" }; throw slow }
                    if script.contains("https://b.example/") { if opens { XCTFail("\(name): the page was opened") }; throw slow }
                    guard script.contains("set windowCount to count of windows") else { return "" }
                    guard count.after >= 0 else { return FakeEnumeration.sourceForm(old) }
                    defer { count.after += 1 }
                    guard let windows = listings[min(count.after, listings.count - 1)] else { throw slow }
                    return FakeEnumeration.sourceForm(windows)
                }) { try await open() }
                XCTFail(name)
            } catch {
                let text = error.localizedDescription
                XCTAssertTrue(error is ProfileWindow.Failure && text.contains("https://"), "\(name): \(text)")
                for words in seen.map({ ["open <url> --window-id \($0)"] }) ?? ["documents --profile 'Work' --json", "before the press: 101, 102.", "--window-id <id>"] {
                    XCTAssertTrue(text.contains(words), "\(name): \(text)")
                }
            }
        }
        XCTAssertTrue(ProfileWindow.Search(profile: "Work", before: []).advice.contains("None was open before the press"))
        XCTAssertTrue(ProfileWindow.Search(profile: "Che's \"2\"", before: []).advice.contains(#"--profile 'Che'\''s "2"' --json"#))
        XCTAssertTrue(ProfileWindow.Search(profile: "'\u{301}x", before: []).advice.contains("--profile ''\\''\u{301}x' --json"), "a mark that joins the quote does not hide it")
    }

    /// Seen once, and after that the windows cannot be listed until the wait ends.
    func testAWindowThatWasSeenOnceIsStillNamedWhenLaterListingsFail() async throws {
        let clock = clock
        do {
            try await DaemonRequestContext.$appleScriptRunner.withValue({ script in
                if script.contains("System Events") { return "PRESSED" }
                XCTAssertFalse(script.contains("https://b.example/"))
                guard script.contains("set windowCount to count of windows") else { return "" }
                if clock.now > 1 { throw SafariBrowserError.windowEnumerationCorrupt(reason: "x", kind: .windowsChanged) }
                return FakeEnumeration.sourceForm(clock.now < 0.9 ? [] : [.titledTabs(id: 300, profile: "Work", urls: ["https://a.example/"])])
            }) { try await open() }
            XCTFail("too late")
        } catch { XCTAssertEqual(error as? ProfileWindow.Failure, .notSeen(.init(profile: "Work", before: [], seen: [300]))) }
    }

    /// The first listing that shows the window ends after the wait: no page is opened in it, and the error names it.
    func testAWindowFirstSeenByAListingThatEndsTooLateIsNamed() async throws {
        let clock = clock
        do {
            try await DaemonRequestContext.$appleScriptRunner.withValue({ script in
                if script.contains("System Events") { return "PRESSED" }
                XCTAssertFalse(script.contains("https://b.example/"))
                guard script.contains("set windowCount to count of windows") else { return "" }
                guard clock.now > 0 else { return FakeEnumeration.sourceForm([.titledTabs(id: 101, profile: "Work", urls: [])]) }
                clock.now += ProfileWindow.longestWait
                return FakeEnumeration.sourceForm([.titledTabs(id: 300, profile: "Work", urls: []), .titledTabs(id: 101, profile: "Work", urls: [])])
            }) { try await open() }
            XCTFail("too late")
        } catch { XCTAssertEqual(error as? ProfileWindow.Failure, .notSeen(.init(profile: "Work", before: [101], seen: [300]))) }
    }

    /// A window whose id cannot be read can be the new one, also when the listing that shows it ends after the wait, and
    /// also when another window was seen before.
    // spectra-scenario: page-visibility / The new window cannot be told / one without an id in a listing that ends late
    func testALateListingWithAWindowWithoutAnIdNamesNoOther() async throws {
        for shown in [[[101, 300, nil]], [[101, 300], [101, nil]]] as [[[Int?]]] {
            final class Listings: @unchecked Sendable { var left: [[Int?]] = [] }
            let clock = clock, listings = Listings()
            clock.now = 0
            listings.left = [[101]] + shown
            do {
                try await DaemonRequestContext.$appleScriptRunner.withValue({ script in
                    if script.contains("System Events") { return "PRESSED" }
                    XCTAssertFalse(script.contains("https://b.example/"))
                    guard script.contains("set windowCount to count of windows") else { return "" }
                    let ids = listings.left.removeFirst()
                    if listings.left.isEmpty { clock.now += ProfileWindow.longestWait }
                    return FakeEnumeration.sourceForm(ids.map { .titledTabs(id: $0, profile: "Work", urls: []) })
                }) { try await open() }
                XCTFail("too late")
            } catch {
                let text = error.localizedDescription
                XCTAssertFalse(text.contains("300"), text)
                XCTAssertTrue(text.contains("documents --profile 'Work' --json"), text)
            }
        }
    }

    /// A listing that fails shows nothing, so the window is not seen twice in a row across it.
    func testAFailedListingBetweenTwoDoesNotCountAsSeeingItTwice() async throws {
        final class Log: @unchecked Sendable { var listings = 0, openedAfter = 0 }
        let log = Log()
        try await DaemonRequestContext.$appleScriptRunner.withValue({ script in
            if script.contains("System Events") { return "PRESSED" }
            if script.contains("https://b.example/") { log.openedAfter = log.listings; return "" }
            guard script.contains("set windowCount to count of windows") else { return "" }
            log.listings += 1
            if log.listings == 3 { throw SafariBrowserError.appleScriptFailed("Can’t get window 1. Invalid index. (-1719)") }
            return FakeEnumeration.sourceForm(log.listings == 1 ? [] : [.titledTabs(id: 300, profile: "Work", urls: [])])
        }) { try await open() }
        XCTAssertEqual(log.openedAfter, 5, "300, a failure, 300, 300")
    }

    func testTheWaitIsWhatTheSpecificationSays() { XCTAssertEqual(ProfileWindow.longestWait, 30) }

    /// The listing itself can be slow: a window seen after the wait has ended is not taken.
    func testAWindowThatIsListedLateIsNotTaken() async throws {
        final class Log: @unchecked Sendable { var opened = false }
        let log = Log(), clock = clock
        do {
            try await DaemonRequestContext.$appleScriptRunner.withValue({ script in
                if script.contains("System Events") { return "PRESSED" }
                if script.contains("https://b.example/") { log.opened = true }
                guard script.contains("set windowCount to count of windows") else { return "" }
                defer { clock.now += ProfileWindow.longestWait * 0.6 }
                return FakeEnumeration.sourceForm(clock.now == 0 ? [] : [.titledTabs(id: 300, profile: "Work", urls: ["https://a.example/"])])
            }) {
                try await open()
            }
            XCTFail("too late")
        } catch { XCTAssertEqual(error as? ProfileWindow.Failure, .notSeen(.init(profile: "Work", before: [], seen: [300]))) }
        XCTAssertFalse(log.opened)
    }

    /// Sleeping can take longer than asked for: when the wait has ended there is no other listing, which could
    /// fail for a reason of its own.
    func testNothingIsListedAfterTheWait() async throws {
        final class Count: @unchecked Sendable { var late = 0 }
        let count = Count(), clock = clock
        do {
            try await DaemonRequestContext.$appleScriptRunner.withValue({ script in
                if script.contains("System Events") { return "PRESSED" }
                guard script.contains("set windowCount to count of windows") else { return "" }
                if clock.now >= ProfileWindow.longestWait { count.late += 1; throw SafariBrowserError.appleScriptFailed("Safari did not answer") }
                return FakeEnumeration.sourceForm([.titledTabs(id: 101, profile: "Work", urls: [])])
            }) {
                try await open()
            }
            XCTFail("no window")
        } catch { XCTAssertEqual(error as? ProfileWindow.Failure, .notSeen(.init(profile: "Work", before: [101]))) }
        XCTAssertEqual(count.late, 0)
    }

    func testANewWindowWithoutAnIdLeavesTheChoiceOpen() async throws {
        do {
            try await DaemonRequestContext.$appleScriptRunner.withValue({ [clock] script in
                if script.contains("System Events") { return "PRESSED" }
                XCTAssertFalse(script.contains("https://b.example/"))
                return FakeEnumeration.sourceForm(clock.now == 0 ? [] : [.titledTabs(id: 300, profile: "Work", urls: []), .titledTabs(id: nil, profile: "Work", urls: [])])
            }) {
                try await open()
            }
            XCTFail("two windows")
        } catch { XCTAssertEqual(error as? ProfileWindow.Failure, .unreadNew(.init(profile: "Work", before: [], seen: []))) }
    }

    func testAnOpenWindowWithoutAnIdStopsBeforeThePress() async throws {
        do {
            try await DaemonRequestContext.$appleScriptRunner.withValue({ script in
                XCTAssertFalse(script.contains("System Events"))
                return FakeEnumeration.sourceForm([.titledTabs(id: nil, profile: "Work", urls: [])])
            }) {
                try await open()
            }
            XCTFail("the window has no id")
        } catch { XCTAssertEqual(error as? ProfileWindow.Failure, .unread) }
    }

    /// The windows are listed before the press, which takes time: the screen can be locked by then.
    func testAScreenThatIsLockedWhileTheWindowsAreListedIsNotPressed() async throws {
        final class Screen: @unchecked Sendable { var locked = false }
        let screen = Screen()
        let session = GUISession { screen.locked ? ["CGSSessionScreenIsLocked": true] : [kCGSessionOnConsoleKey as String: true, kCGSessionLoginDoneKey as String: true] }
        do {
            try await DaemonRequestContext.$appleScriptRunner.withValue({ script in
                XCTAssertFalse(script.contains("System Events"))
                if script == WindowChoice.idsScript { return "ids:" }
                screen.locked = true
                return FakeEnumeration.sourceForm([FakeEnumeration.Window]())
            }) {
                try await ProfileWindow.$surroundings.withValue(.init(session: session)) {
                    try await OpenCommand.parse(["https://b.example/", "--new-window", "--profile", "Work", "--allow-hid"]).run()
                }
            }
            XCTFail("the screen is locked")
        } catch { XCTAssertEqual("\(error)", "\(SafariBrowserError.guiSessionLocked)") }
    }

    func testNothingIsPressedWithoutAGUISession() async {
        do {
            try await DaemonRequestContext.$appleScriptRunner.withValue({ XCTFail($0); return "" }) {
                try await ProfileWindow.$surroundings.withValue(.init(session: GUISession { ["CGSSessionScreenIsLocked": true] })) {
                    try await OpenCommand.parse(["https://b.example/", "--new-window", "--profile", "Work", "--allow-hid"]).run()
                }
            }
            XCTFail("the screen is locked")
        } catch { XCTAssertEqual("\(error)", "\(SafariBrowserError.guiSessionLocked)") }
    }

    func testTheMenuScriptCompilesWithAnyProfileName() {
        for profile in ["Work", "個人", "a\"b\\c"] {
            var error: NSDictionary?
            XCTAssertTrue(NSAppleScript(source: ProfileWindow.menuScript(profile: profile))!.compileAndReturnError(&error), "\(error ?? [:])")
        }
    }

    func testAllowHidNeedsNewWindowAndProfileAndExcludesTheOtherOptIn() throws {
        XCTAssertTrue(try OpenCommand.parse(["https://a.example/", "--new-window", "--profile", "Work", "--allow-hid"]).allowHid)
        for args in [["--allow-hid"], ["--new-window", "--allow-hid"], ["--new-tab", "--profile", "Work", "--allow-hid"],
                     ["--new-window", "--profile", "Work", "--allow-hid", "--allow-unscoped-window"]] {
            XCTAssertThrowsError(try OpenCommand.parse(["https://a.example/"] + args), "\(args)") {
                XCTAssertTrue(OpenCommand.message(for: $0).contains("--allow-hid"), "\($0)")
            }
        }
    }
}
