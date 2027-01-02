import ArgumentParser
import XCTest
@testable import SafariBrowser

/// #569: Safari answers nothing for code that throws, a selector that is not valid for one, and for a tab that runs no
/// script. A command that acted on nothing said nothing about it and ended with exit status 0. Here each command runs
/// whole, against a page that runs what it is sent.
final class SilentPageTests: XCTestCase, @unchecked Sendable {
    private static let document = """
        var ran = 0, text = 'abc', stored = {}, full = false;
        function Event(type) { this.type = type; }
        var MouseEvent = Event, KeyboardEvent = Event, WheelEvent = Event, DragEvent = Event, DataTransfer = Event;
        var field = {
            get value() { return text; }, set value(v) { text = String(v); }, get textContent() { return text; }, get innerHTML() { return text; }, get innerText() { return text; },
            checked: false, disabled: false, style: {}, scrollTop: 0, scrollLeft: 0, tagName: 'INPUT',
            click: function() { ran++; this.checked = !this.checked; }, focus: function() { ran++; }, scrollIntoView: function() { ran++; },
            dispatchEvent: function() { ran++; return true; }, scrollBy: function(x, y) { ran++; this.scrollTop += y; },
            getAttribute: function() { return text; }, getBoundingClientRect: function() { return { x: 1, y: 2, width: 3, height: 4 }; }
        };
        function find(s) { if (s === 'a[') throw new SyntaxError("'a[' is not a valid selector."); return s === '#x' ? field : null; }
        var storage = {
            getItem: function() { return text; }, setItem: function(k, v) { if (full) throw new Error('QuotaExceededError'); ran++; },
            removeItem: function() { ran++; }, clear: function() { ran++; }
        };
        var localStorage = storage, sessionStorage = storage, console = {};
        var document = {
            querySelector: find, querySelectorAll: function(s) { return find(s) ? [field] : []; }, activeElement: field, body: field,
            elementFromPoint: function(x) { return x < 100 ? field : null; }, dispatchEvent: function() { ran++; return true; },
            getElementById: function() { return null; }, createElement: function() { return {}; }, head: { appendChild: function() { ran++; } }, documentElement: field,
            get cookie() { return text ? 'k=' + text : ''; }, set cookie(v) { ran++; }
        };
        function scrollBy() { ran++; }
        function getComputedStyle() { return { display: 'block', visibility: 'visible' }; }
        var __sbConsole = [text], __sbErrors = [text];
        """

    private func makePage() -> FakePage { let page = FakePage(); _ = page.evaluate(Self.document); return page }

    /// Every command that acts on the page through its code, but for those that leave it (`back`, `forward`, `reload`).
    private static let acting: [[String]] = [
        ["click", "#x"], ["dblclick", "#x"], ["fill", "#x", "a"], ["type", "#x", "a"], ["select", "#x", "a"], ["check", "#x"], ["uncheck", "#x"],
        ["focus", "#x"], ["hover", "#x"], ["highlight", "#x"], ["scrollintoview", "#x"], ["drag", "#x", "#x"], ["scroll", "down", "--selector", "#x"],
        ["scroll", "down"], ["press", "a"], ["mouse", "move", "1", "2"], ["mouse", "down"], ["mouse", "up"], ["mouse", "wheel", "3"],
        ["storage", "local", "set", "k", "v"], ["storage", "local", "remove", "k"], ["storage", "local", "clear"],
        ["storage", "session", "set", "k", "v"], ["storage", "session", "remove", "k"], ["storage", "session", "clear"],
        ["cookies", "set", "k", "v"], ["cookies", "clear"], ["set", "media", "dark"],
        ["console", "--start"], ["console", "--clear"], ["errors", "--start"], ["errors", "--clear"],
    ]
    /// What is printed for `abc`, without the line end, and all that is printed when the value is empty.
    private static let reading: [(args: [String], prints: String, whenEmpty: String)] = [
        (["is", "visible", "#x"], "true", "true\n"), (["is", "exists", "#x"], "true", "true\n"), (["is", "enabled", "#x"], "true", "true\n"), (["is", "checked", "#x"], "false", "false\n"),
        (["get", "count", "#x"], "1.0", "1.0\n"), (["get", "box", "#x"], #"{"x":1,"y":2,"width":3,"height":4}"#, #"{"x":1,"y":2,"width":3,"height":4}"# + "\n"),
        (["get", "text"], "abc", "\n"), (["get", "text", "#x"], "abc", ""), (["get", "html", "#x"], "abc", "\n"), (["get", "value", "#x"], "abc", "\n"), (["get", "attr", "#x", "title"], "abc", "\n"),
        (["storage", "local", "get", "k"], "abc", "\n"), (["storage", "session", "get", "k"], "abc", "\n"),
        (["cookies", "get", "k"], "abc", "\n"), (["cookies", "get"], "k=abc", "\n"), (["cookies", "get", "--json"], #"{"k":"abc"}"#, "{}\n"),
        (["console"], "abc", ""), (["errors"], "abc", ""),
    ]
    private static let silent = "the page gave no answer, as one that is still loading does"

    /// Runs a command whole: what it prints, and its error. `loading`: the page runs nothing, and Safari answers nothing.
    private func run(_ args: [String], on page: FakePage, loading: Bool = false, trims: Bool = true, at place: [String] = ["--window-id", "101", "--tab-in-window", "53"],
                     elsewhere: @escaping @Sendable (String) throws -> String? = { _ in nil }) async throws -> (prints: String, error: (any Error)?) {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        FileManager.default.createFile(atPath: file.path, contents: nil); defer { try? FileManager.default.removeItem(at: file) }
        let handle = try FileHandle(forWritingTo: file); fflush(stdout)
        let saved = dup(STDOUT_FILENO); dup2(handle.fileDescriptor, STDOUT_FILENO)
        defer { close(saved); try? handle.close() }
        if loading { page.forced = { _ in "" } }
        var failure: (any Error)?
        do {
            try await DaemonRequestContext.$current.withValue(DaemonRequestContext(probe: { _ in .clear }, environment: [:])) {
                try await DaemonRequestContext.$appleScriptRunner.withValue({ try elsewhere($0) ?? page.respond($0) }) {
                    var command = try XCTUnwrap(try SafariBrowser.parseAsRoot(args + place) as? AsyncParsableCommand)
                    try await command.run()
                }
            }
        } catch { failure = error }
        fflush(stdout); dup2(saved, STDOUT_FILENO)
        let printed = try String(contentsOf: file, encoding: .utf8)
        return (trims ? printed.trimmingCharacters(in: .newlines) : printed, failure)
    }

    private func says(_ error: (any Error)?) -> String { error.map { ($0 as? LocalizedError)?.errorDescription ?? "\($0)" } ?? "no error" }

    // spectra-scenario: element-interaction / The page says nothing / a page that is still loading
    func testACommandThatActsFailsWhenThePageSaysNothing() async throws {
        for args in Self.acting {
            let page = makePage()
            let done = try await run(args, on: page)
            XCTAssertNil(done.error, "\(args): \(says(done.error))")
            XCTAssertEqual(page.sent.filter { $0.contains("do JavaScript") }.count, 1, "\(args): it is done once")
            let unknown = try await run(args, on: page, loading: true)
            XCTAssertTrue(says(unknown.error).contains(Self.silent + ", so it is not known whether this was done"), "\(args): \(says(unknown.error))")
            XCTAssertEqual(page.sent.filter { $0.contains("do JavaScript") }.count, 2, "\(args): it is not tried again")
        }
    }

    // spectra-scenario: element-interaction / The page says nothing / a selector that is not valid
    func testASelectorThatThePageRefusesIsAnError() async throws {
        let all = Self.acting + Self.reading.map(\.args)
        for args in all where args.contains("#x") {
            let page = makePage(), failed = try await run(args.map { $0 == "#x" ? "a[" : $0 }, on: page)
            XCTAssertTrue(says(failed.error).contains("JavaScript error: SyntaxError: 'a[' is not a valid selector."), "\(args): \(says(failed.error))")
            XCTAssertEqual(failed.prints, "", "\(args)")
            // `get count` leaves a mark for the question whether the page is hidden, which takes it away (#467).
            XCTAssertTrue(page.keys(withPrefix: "__sbr_").isEmpty, "\(args): something stays in the page")
        }
        // One that is valid and finds nothing is what it was.
        for args in Self.acting where args.contains("#x") {
            let missing = try await run(args.map { $0 == "#x" ? "#none" : $0 }, on: makePage())
            guard case SafariBrowserError.elementNotFound("#none")? = missing.error else { XCTFail("\(args): \(says(missing.error))"); continue }
        }
    }

    // spectra-scenario: element-interaction / The page says nothing / what the page throws
    func testWhatThePageThrowsIsTheError() async throws {
        let page = makePage(); _ = page.evaluate("full = true")
        for (args, message) in [(["storage", "local", "set", "k", "v"], "JavaScript error: Error: QuotaExceededError"), (["mouse", "move", "500", "2"], "JavaScript error: TypeError: null")] {
            let failed = try await run(args, on: page)
            XCTAssertTrue(says(failed.error).contains(message), "\(args): \(says(failed.error))")
        }
    }

    // spectra-scenario: page-info / An empty value is told from no answer / what is printed
    func testAnEmptyValueIsToldFromNoAnswer() async throws {
        for row in Self.reading {
            let page = makePage()
            let read = try await run(row.args, on: page, trims: false)
            XCTAssertNil(read.error, "\(row.args): \(says(read.error))"); XCTAssertEqual(read.prints, row.prints + "\n", "\(row.args)")
            _ = page.evaluate("text = ''; __sbConsole = []; __sbErrors = []")
            let empty = try await run(row.args, on: page, trims: false)
            XCTAssertNil(empty.error, "\(row.args): \(says(empty.error))"); XCTAssertEqual(empty.prints, row.whenEmpty, "\(row.args)")
            let silent = try await run(row.args, on: page, loading: true, trims: false)
            XCTAssertTrue(says(silent.error).contains(Self.silent + ". Wait until it has loaded"), "\(row.args): \(says(silent.error))")
            XCTAssertEqual(silent.prints, "", "\(row.args)")
        }
    }

    /// What it throws when a value is read is the error too: a cookie that no command can decode, for one.
    // spectra-scenario: page-info / An empty value is told from no answer / what the page throws
    func testWhatThePageThrowsWhenItIsReadIsTheError() async throws {
        let page = makePage(); _ = page.evaluate("text = '100%'")
        for args in [["cookies", "get", "k"], ["cookies", "get", "--json"]] {
            let failed = try await run(args, on: page)
            XCTAssertTrue(says(failed.error).contains("JavaScript error: URIError"), "\(args): \(says(failed.error))"); XCTAssertEqual(failed.prints, "", "\(args)")
        }
        let refused = try await run(["snapshot", "-s", "a["], on: makePage(), trims: false)
        XCTAssertTrue(says(refused.error).contains("JavaScript error: "), says(refused.error)); XCTAssertEqual(refused.prints, "")
        // A text or a snapshot that is read in parts, where nothing says what was thrown.
        for args in [["get", "text"], ["snapshot"]] {
            let page = makePage(); _ = page.evaluate("document.body = null; document.querySelectorAll = null; document.createTreeWalker = null")
            let failed = try await run(args, on: page, trims: false)
            XCTAssertTrue(says(failed.error).contains("JavaScript error: the page threw an error while its value was read"), "\(args): \(says(failed.error))"); XCTAssertEqual(failed.prints, "", "\(args)")
        }
    }

    // spectra-scenario: page-info / An empty value is told from no answer / a snapshot
    func testASnapshotOfAPageThatSaysNothingIsAnError() async throws {
        for args in [["snapshot"], ["snapshot", "--page"]] {
            let silent = try await run(args, on: makePage(), loading: true)
            XCTAssertTrue(says(silent.error).contains(Self.silent), "\(args): \(says(silent.error))"); XCTAssertEqual(silent.prints, "", "\(args)")
        }
    }

    /// An accent that has no letter in front joins the mark of the answer.
    // spectra-scenario: page-info / An empty value is told from no answer / what a value begins with
    func testWhatAValueBeginsWithIsPrintedAsItIs() async throws {
        for transport in [FakePage.Transport.stateless, .daemon] {
            for value in ["  abc", "\\u0301abc", "\\uFE0Fabc", "=abc", "!abc", "\\nabc"] {
                for args in [["get", "value", "#x"], ["get", "attr", "#x", "title"], ["storage", "local", "get", "k"], ["cookies", "get", "k"]] {
                    let page = makePage(); page.transport = transport; _ = page.evaluate("text = '\(value)'")
                    let read = try await run(args, on: page, trims: false), is_ = try XCTUnwrap(page.evaluate("text"))
                    XCTAssertNil(read.error, "\(args) \(value): \(says(read.error))")
                    XCTAssertEqual(Array(read.prints.unicodeScalars), Array((is_ + "\n").unicodeScalars), "\(transport) \(args) \(value)")
                }
            }
        }
    }

    /// What a daemon cuts off: the space at the end of every value, and at both ends of what `get text` and `get html` read.
    // spectra-scenario: page-info / An empty value is told from no answer / what a daemon cuts off
    func testWhatADaemonCutsOff() async throws {
        for (args, daemon) in [(["get", "value", "#x"], "  abc\n"), (["storage", "local", "get", "k"], "  abc\n"), (["get", "text", "#x"], "abc\n"), (["get", "html", "#x"], "abc\n")] {
            for (transport, expected) in [(FakePage.Transport.stateless, "  abc  \n"), (.daemon, daemon)] {
                let page = makePage(); page.transport = transport; _ = page.evaluate("text = '  abc  '")
                let read = try await run(args, on: page, trims: false)
                XCTAssertNil(read.error, "\(args)"); XCTAssertEqual(read.prints, expected, "\(transport) \(args)")
            }
        }
    }

    /// A value that is asked about again is read in the window of the profile, and in no other one.
    // spectra-scenario: page-info / An empty value is told from no answer / a large value of another profile
    func testAValueOfAProfileIsAskedAboutAgainInItsOwnWindow() async throws {
        for args in [["cookies", "get", "k"], ["get", "value", "#x"], ["storage", "local", "get", "k"], ["console"]] {
            let page = makePage(), safari = JSCommandRoundTripTests.FakeSafari(); page.maxAnswerUnits = 300_000
            safari.profiles = ["A", "B", "A", "A", "A"]
            _ = page.evaluate("text = '='.repeat(300001); __sbConsole = [text]")
            let read = try await run(args, on: page, at: ["--profile", "B"]) { $0.contains("do JavaScript") ? nil : try safari.respond($0) }
            XCTAssertNil(read.error, "\(args): \(says(read.error))"); XCTAssertEqual(read.prints.count, 300_001, "\(args)")
            let asked = page.sent.filter { $0.contains("do JavaScript") }
            XCTAssertGreaterThan(asked.count, 3, "\(args)")
            for script in asked { XCTAssertTrue(script.contains("window id 102"), "\(args): \(script.suffix(200))") }
        }
    }

    /// The value of a custom element can be an array, whose first item begins with a mark. It is the same text when it is too
    /// large for one answer, and when the page has put something else in the place of `join` (#570).
    // spectra-scenario: page-info / An empty value is told from no answer / an array
    func testAnArrayIsPrintedAsSafariWritesIt() async throws {
        let long = String(repeating: "x", count: 300_001)
        for (value, prints) in [("['!a', 'b']", "!a, b"), ("['=a']", "=a"), ("[1, 2]", "1, 2"), ("[]", ""), ("['!a', 'x'.repeat(300001)]", "!a, " + long),
                                ("Object.assign(['!a', 'b'], { join: 1 })", "!a, b")] {
            let page = makePage(); page.maxAnswerUnits = 300_000; _ = page.evaluate("text = \(value)")
            let read = try await run(["get", "value", "#x"], on: page, trims: false)
            XCTAssertNil(read.error, "\(value): \(says(read.error))"); XCTAssertTrue(read.prints == prints + "\n", "\(value): \(read.prints.prefix(40))")
        }
        // A number does not depend on what the page made of `Array`: the value of a list item is one.
        let page = makePage(); _ = page.evaluate("Array.isArray = 1; text = 7")
        let number = try await run(["get", "value", "#x"], on: page, trims: false)
        XCTAssertNil(number.error, says(number.error)); XCTAssertEqual(Double(number.prints.trimmingCharacters(in: .newlines)), 7, number.prints)
        XCTAssertEqual(page.evaluate(PageAnswer.arrayAsText("1, 'a'")), "a", "one expression, whatever stands in it")
    }

    /// Safari gives no id for the windows of the profile, so the tab that a flag found is a number of Safari's own. What is
    /// asked afterwards goes there as well, and not to the window with that number within the profile (#573).
    // spectra-scenario: js-execution / Safari gives no id for the windows of a profile / the later steps
    func testTheLaterQuestionsGoToTheWindowThatWasFound() async throws {
        final class Sent: @unchecked Sendable { var here = 0; var strayed: [String] = [] }
        for args in [["get", "value", "#x"], ["get", "text", "#x"], ["find", "text", "abc", "click"], ["find", "text", "abc", "fill", "v"], ["snapshot"], ["snapshot", "--page"]] {
            for place in [["--url", "a.example"], ["--document", "1"]] {
                let page = makePage(), sent = Sent(), what = "\(args) \(place)"; page.url = "https://a.example/1"
                if args[0] == "find" { _ = page.evaluate("field.children = []; field.isConnected = true; field.contains = function() { return true; }; field.offsetParent = field; document.querySelectorAll = function() { return [field]; }") }
                if args[0] == "get" { page.maxAnswerUnits = 300_000; _ = page.evaluate("text = '='.repeat(300001)") }
                let done = try await run(args, on: page, at: place + ["--profile", "Work"]) { script in
                    if script == SafariBridge.listAllWindowsScript {
                        return FakeEnumeration.sourceForm([("Home", "https://home.example/"), ("Work", "https://a.example/1"), ("Work", "https://behind.example/")].map { .titledTabs(id: nil, profile: $0.0, urls: [$0.1]) })
                    }
                    if script.contains("id of window") { return "missing value" }
                    guard script.contains("window 2") else { sent.strayed.append(script); return "" }
                    sent.here += 1; return nil
                }
                XCTAssertEqual(sent.strayed, [], what); XCTAssertGreaterThanOrEqual(sent.here, args.last == "v" ? 1 : 2, what)
                if args[0] != "snapshot" { XCTAssertNil(done.error, "\(what): \(says(done.error))") }
            }
        }
    }

    /// Safari answers nothing for a value that is too large as well. Such a one is read in parts now.
    // spectra-scenario: page-info / An empty value is told from no answer / a large value
    func testAValueThatIsTooLargeForOneAnswerIsReadInParts() async throws {
        for args in [["get", "value", "#x"], ["get", "attr", "#x", "title"], ["get", "text", "#x"], ["get", "html", "#x"], ["storage", "local", "get", "k"], ["cookies", "get", "k"], ["console"]] {
            let page = makePage(); page.maxAnswerUnits = 300_000
            _ = page.evaluate("text = '='.repeat(300001) + '!'; __sbConsole = [text]")
            let read = try await run(args, on: page)
            XCTAssertNil(read.error, "\(args): \(says(read.error))")
            XCTAssertEqual(read.prints, String(repeating: "=", count: 300_001) + "!", "\(args)")
        }
    }

    /// The steps that a daemon runs itself use the same functions, so a script stops there.
    // spectra-scenario: element-interaction / The page says nothing / a step of a script
    func testAStepFailsToo() async throws {
        for (cmd, args) in [("click", ["#x"]), ("fill", ["#x", "a"]), ("type", ["#x", "a"]), ("press", ["a"]), ("storage local set", ["k", "v"]), ("storage session clear", []), ("storage local get", ["k"]), ("get text", [])] {
            let page = makePage(); page.forced = { _ in "" }
            do {
                _ = try await DaemonRequestContext.$current.withValue(DaemonRequestContext(probe: { _ in .clear }, environment: [:])) {
                    try await DaemonRequestContext.$appleScriptRunner.withValue({ try page.respond($0) }) {
                        try await InProcessStepDispatcher().dispatch(cmd: cmd, args: args, sharedTargetArgs: ["--window-id", "101", "--tab-in-window", "53"])
                    }
                }
                XCTFail("\(cmd): no error")
            } catch { XCTAssertTrue(says(error).contains(Self.silent), "\(cmd): \(says(error))") }
        }
    }

    /// A number stays one: Safari writes it in its own way. A text has a mark, which no text can forge.
    func testOnlyATextGetsAMark() throws {
        let page = makePage()
        for (code, reply, read) in [("3", "3", "3"), ("'3'", "=3", "3"), ("''", "=", ""), ("'=a'", "==a", "=a"), ("'!a'", "=!a", "!a"), ("true", "true", "true")] {
            XCTAssertEqual(page.evaluate(PageAnswer.asking(code)), reply); XCTAssertEqual(try PageAnswer.read(reply), read)
        }
        XCTAssertNil(try PageAnswer.read("")); XCTAssertThrowsError(try PageAnswer.read("!x"))
    }
}
