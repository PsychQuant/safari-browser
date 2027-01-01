import ArgumentParser
import JavaScriptCore
import XCTest
@testable import SafariBrowser

/// #494, #350: what the person is looking at stays, unless a flag asks for something else: no command brings Safari or a
/// window forward, and no page is put in place of the one in the front window. A command that would then act on the
/// person's page because it names no tab is stopped.
final class ForegroundTests: XCTestCase, @unchecked Sendable {
    typealias Fake = WindowIDCommandTests.TwoProfileFake

    /// Answers the scripts that say where a new or a closed tab is, on top of the fake. The front window is 101; its tab
    /// `shown` is the current one, and nil is a Safari that does not answer that question. `made` is what a script that
    /// makes a window or a tab answers, where it is not what the fake would say.
    private func respond(_ fake: Fake, shown: Int?, unnamed: Bool = false, made: String? = nil) -> @Sendable (String) throws -> String {
        { script in
            if let made, script.contains("make new ") { return made }
            if fake.windows.isEmpty, script.contains("if (count of windows) = 0 then") {   // Safari makes a window
                _ = try? fake.respond(script)
                return ""
            }
            if fake.windows.isEmpty, script.contains("get URL of") { throw SafariBrowserError.appleScriptFailed("execution error: Can’t get document 1. (-1728)") }
            let reply = try fake.respond(script)
            // A `js` step says that its code ran, as the command does (#283).
            if script.contains("'SB1:OK:'") { return (script.contains("_u & (character id 29) & _r") ? "https://own.example/1\u{1D}" : "") + "SB1:OK:1:1\u{1E}" }
            if script == SafariBridge.frontTabCountScript {
                guard fake.windows.isEmpty || shown != nil else { throw SafariBrowserError.processTimedOut(command: "osascript", seconds: 2) }
                return fake.windows.first.map { "1 \($0.tabs.count)" } ?? "0"
            }
            if script.contains("set _id to id of window 1") {
                guard let shown else { throw SafariBrowserError.processTimedOut(command: "osascript", seconds: 2) }
                return "101\u{1D}\(shown)"
            }
            if script.contains("set _id to id of window 2") { return "202\u{1D}1" }
            if script.hasSuffix("to get id of window 1") { return "101" }
            if script.contains("return _place") { return "\(script.contains("window id 202") || script.contains("of window 2") ? 202 : 101),\(Fake.int(after: "set _slot to ", in: script) ?? 1),closed\n" }
            if let id = Fake.int(after: "get index of window id ", in: script) { return "\((fake.windows.firstIndex { $0.id == id } ?? -1) + 1)" }
            guard script.contains("make new ") else { return reply }
            if fake.windows.isEmpty || (unnamed && !script.contains("make new tab")) { return "0,1\n" } // Safari made it and gives its window no id
            return script.contains("window id 202") ? "202,2\n" : "101,3\n"
        }
    }

    private struct Ran { var out = "", err = "", error: Error? }

    /// Runs one command after another with one file of notes, as processes of their own would.
    private func run(_ commands: [[String]], on fake: Fake = Fake(), at minutes: [Double] = [], shown: [Int?] = [], file: String? = nil, unnamed: Bool = false, made: String? = nil) async -> [Ran] {
        let notes = file ?? NSTemporaryDirectory() + "sb-notes-\(UUID().uuidString).json"
        defer { if file == nil { Self.remove(notes) } }
        var all: [Ran] = []
        for (i, args) in commands.enumerated() {
            let time = (minutes.count > i ? minutes[i] : 0) * 60 + 1_000_000
            let out = JSCommandRoundTripTests.FDCapture(STDOUT_FILENO), err = JSCommandRoundTripTests.FDCapture(STDERR_FILENO)
            out.start(); err.start()
            var ran = Ran()
            do {
                var command = try SafariBrowser.parseAsRoot(args)
                let context = DaemonRequestContext(probe: { _ in .clear }, environment: [:])
                try await BackgroundTabs.$file.withValue(notes) {
                    try await BackgroundTabs.$now.withValue({ time }) {
                        try await DaemonRequestContext.$current.withValue(context) {
                            try await WindowDialogObservation.$provider.withValue({ WindowDialogObservation.unavailable(reason: "test") }) {
                                try await DaemonRequestContext.$appleScriptRunner.withValue(respond(fake, shown: shown.count > i ? shown[i] : 1, unnamed: unnamed, made: made)) {
                                    if var command = command as? AsyncParsableCommand { try await command.run() } else { try command.run() }
                                }
                            }
                        }
                    }
                }
            } catch { ran.error = error }
            ran.err = err.stop(); ran.out = out.stop()
            all.append(ran)
        }
        return all
    }

    private static func remove(_ notes: String) {
        for path in [notes, notes + ".lock"] { try? FileManager.default.removeItem(atPath: path) }
    }

    private static let forward = ["activate", "set index", "set current tab"]
    private func forward(_ fake: Fake) -> [String] { fake.scripts.filter { s in Self.forward.contains { s.contains($0) } } }

    // MARK: nothing comes forward

    private static let page = "https://n.example/"
    /// Every way to `open` and `tab`, and what is printed for the next command.
    private static let quiet: [(args: [String], out: String)] = [
        (["open", page], "--window-id 101 --tab-in-window 3\n"),
        (["open", page, "--new-tab"], "--window-id 101 --tab-in-window 3\n"),
        (["open", page, "--new-tab", "--window-id", "202"], "--window-id 202 --tab-in-window 2\n"),
        (["open", page, "--new-tab", "--window", "2"], "--window-id 101 --tab-in-window 3\n"),
        (["open", page, "--profile", "Work"], "--window-id 202 --tab-in-window 2\n"),
        (["open", page, "--window-id", "202"], ""),
        (["open", page, "--url", "work.example/2"], ""),
        (["open", page, "--window-id", "202", "--tab-in-window", "2"], ""),
        (["tab", "new"], "--window-id 101 --tab-in-window 3\n"),
        (["tab", "new", "--window-id", "202"], "--window-id 202 --tab-in-window 2\n"),
        // open already: in the front window, its current tab and another one
        (["open", "https://own.example/1"], "--window-id 101 --tab-in-window 1\n"),
        (["open", "https://own.example/2"], "--window-id 101 --tab-in-window 2\n"),
        // closing a tab behind the current one
        (["close", "--url", "own.example/2"], ""),
    ]

    // spectra-scenario: non-interference / A page is opened behind what the person is looking at / every way to open one
    // spectra-scenario: navigation / New tab in a window named by id
    // spectra-scenario: tab-management / New tab in a window by id
    func testOpeningAPageChangesNothingThePersonSees() async throws {
        for (args, out) in Self.quiet {
            let fake = Fake(), ran = await run([args], on: fake)[0]
            XCTAssertNil(ran.error, "\(args): \(String(describing: ran.error))")
            XCTAssertEqual(forward(fake), [], "\(args)")
            XCTAssertEqual(ran.out, out, "\(args)")
        }
    }

    // spectra-scenario: non-interference / A page is opened behind what the person is looking at / the place that is printed
    /// The place is asked of the tab that was made. That of the current tab would be the person's page, and a command
    /// that is given it would act there.
    func testThePlaceThatIsPrintedIsThatOfTheNewTab() throws {
        let scripts = [(SafariBridge.openURLInNewTabScript(Self.page, window: .id(202)), "202"), (SafariBridge.openURLInNewTabScript(Self.page, window: .front), "_w"),
                       (SafariBridge.openNewTabScript(window: .index(2)), "_w")]
        for (script, window) in scripts {
            let lines = script.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
            let made = try XCTUnwrap(lines.firstIndex { $0.hasPrefix("set newTab to make new tab") }, script)
            XCTAssertEqual(Array(lines[(made + 1)...].prefix(4)), ["set _n to count of tabs", "try", "set _n to index of newTab", "end try"], script)
            XCTAssertEqual(lines.filter { $0.hasPrefix("set _n to") }.count, 2, script)
            XCTAssertEqual(lines.last { $0.hasPrefix("return") }, "return (\(window) as text) & \",\" & (_n as text)", script)
        }
    }

    // spectra-scenario: non-interference / A page is opened behind what the person is looking at / a new window
    /// Safari puts a new window in front of its others. The one that was there goes back; Safari itself is not activated.
    func testANewWindowGoesBehindTheOneThatWasInFront() async throws {
        let script = SafariBridge.openURLInNewWindowScript(Self.page, foreground: false)
        XCTAssertFalse(script.contains("activate"), script)
        let made = try XCTUnwrap(script.range(of: "make new document")), front = try XCTUnwrap(script.range(of: "set _front to id of front window"))
        let back = try XCTUnwrap(script.range(of: "set index of window id _front to 1"))
        XCTAssertTrue(front.lowerBound < made.lowerBound && made.lowerBound < back.lowerBound, script)
        let fake = Fake(), ran = await run([["open", Self.page, "--new-window"]], on: fake)[0]
        XCTAssertNil(ran.error)
        XCTAssertEqual(fake.scripts, [script], "the command sends this one script")
        XCTAssertEqual(ran.out, "--window-id 101 --tab-in-window 3\n")
    }

    // spectra-scenario: non-interference / A page is opened behind what the person is looking at / the window in front is gone or minimized
    // spectra-scenario: non-interference / A page is opened behind what the person is looking at / two windows are new
    // spectra-scenario: non-interference / A page is opened behind what the person is looking at / a new window
    /// The script itself runs here, with what it asks of Safari filled in: it answers with the window that was not there
    /// before, wherever that one is in the list, and never with the person's.
    func testTheWindowThatIsPrintedIsTheNewOne() throws {
        // `state` is the window that was in front, after the new one was made: how it answers, and whether it is put back.
        for (before, front, after, answer, state) in [("{101, 202}", "101", "{300, 101, 202}", "300,1", "false"), ("{101, 202}", "101", "{101, 202, 300}", "300,1", "false"),
                                               ("{}", "", "{300}", "300,1,front", "false"),
                                               ("{101, 202}", "101", "{300, 101, 202}", "300,1,front", "true"), ("{101, 202}", "101", "{300, 202}", "300,1,front", "gone"),
                                               ("{101}", "101", "{301, 300, 101}", "0,1", "false"),
                                               ("{101, missing value}", "missing value", "{300, 101, missing value}", "300,1,left", "false"),
                                               ("{101}", "101", "{missing value, 101}", "0,1", "false"), ("{}", "101", "{300}", "300,1", "false")] {
            var lines = SafariBridge.openURLInNewWindowScript(Self.page, foreground: false).components(separatedBy: "\n")
            XCTAssertEqual(lines.filter { $0.contains("id of every window") }.count, 2)
            lines = lines.map { line in
                if line.contains("set _before to") { return line.replacingOccurrences(of: "id of every window", with: before) }
                return line.replacingOccurrences(of: "id of every window", with: after).replacingOccurrences(of: "(count of windows) > 0", with: "\(!front.isEmpty)")
                    .replacingOccurrences(of: "id of front window", with: front.isEmpty ? "0" : front)   // not read then
            }
            lines.removeAll { $0.contains("tell application") || $0 == "end tell" || $0.contains("make new document") }
            lines = lines.map {
                $0.replacingOccurrences(of: "set index of window id _front to 1", with: state == "gone" ? "error number -1728" : "set _raised to _raised & _front")
                    .replacingOccurrences(of: "miniaturized of window id _front", with: state == "true" ? "true" : "false")
                    .replacingOccurrences(of: "return (_new", with: "return _raised & \"|\" & (_new")
            }
            lines.insert("set _raised to \"\"", at: 0)
            let raised = front == "101" && state == "false" ? "101" : ""
            let script = lines.joined(separator: "\n")
            var error: NSDictionary?
            let result = NSAppleScript(source: script)?.runOfflineFixture(&error).stringValue
            XCTAssertNil(error, "\(before) \(after): \(String(describing: error))\n\(script)")
            XCTAssertEqual(result, raised + "|" + answer, "\(before) \(after) \(state)")
        }
    }

    /// #509: without `get`, a loop over what Safari says goes over references to its items, and Safari cannot read those:
    /// the window was made, and then the command failed with -1700. The test above puts a list there, which a loop can take.
    func testALoopOverWhatSafariSaysGetsItFirst() throws {
        // A loop over a property (`id of …`, `URL of …`) of windows, tabs or documents. A loop over the elements themselves can be taken.
        let loop = try NSRegularExpression(pattern: #"repeat with \w+ in \(?\s*(?:id|name|URL|index|bounds|miniaturized)s? of [^\n]*\b(?:every (?:window|tab|document)|windows|tabs|documents)\b"#)
        func isFound(_ text: String) -> Bool { loop.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil }
        let sources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Sources")
        var read = 0
        for case let file as URL in try XCTUnwrap(FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil)) where file.pathExtension == "swift" {
            read += 1
            XCTAssertFalse(isFound(try String(contentsOf: file, encoding: .utf8)), file.lastPathComponent)
        }
        XCTAssertGreaterThan(read, 50)
        for script in [SafariBridge.openURLInNewWindowScript(Self.page, foreground: false), WindowChoice.idsScript] {
            XCTAssertTrue(script.contains("in (get id of every window)"), script)
        }
        for wrong in ["(id of every window)", "id of every window", "(id of windows)", "(URL of tabs of window 1)", "(name of every tab of window 1)"] {
            XCTAssertTrue(isFound("repeat with _w in " + wrong), wrong)
        }
        for right in ["(get id of every window)", "_ids", "every window", "(splitter groups of _w)"] { XCTAssertFalse(isFound("repeat with _w in " + right), right) }
    }

    // spectra-scenario: non-interference / A page is opened behind what the person is looking at / the new page is the one in front
    /// Safari had no window, or the one that was in front could not be put back. Nobody has to be asked whether the page may
    /// be shown: it is.
    func testAPageThatIsInFrontIsNotCalledOneInTheBackground() async throws {
        let none: [(id: Int, profile: String, tabs: [String])] = []
        for (args, made, fake) in [(["open", Self.page], "300,1,front\n", Fake(windows: none)), (["tab", "new"], "300,1,front\n", Fake(windows: none)),
                                   (["open", Self.page, "--new-window"], "300,1,front\n", Fake(windows: none)), (["open", Self.page, "--new-window"], "300,1,left\n", Fake())] {
            let file = NSTemporaryDirectory() + "sb-notes-\(UUID().uuidString).json"
            defer { Self.remove(file) }
            let ran = await run([args], on: fake, file: file, made: made)[0]
            XCTAssertNil(ran.error, "\(args)")
            XCTAssertEqual(ran.out, "--window-id 300 --tab-in-window 1\n", "\(args)")
            XCTAssertTrue(ran.err.contains("the page is the one in front in Safari") && ran.err.contains("Give the flags above"), "\(args): \(ran.err)")
            XCTAssertFalse(ran.err.contains("in the background") || ran.err.contains("--foreground"), "\(args): \(ran.err)")
            let noted = try await BackgroundTabs.$file.withValue(file) { try await BackgroundTabs.$now.withValue({ 1_000_000 }) { BackgroundTabs.entries() } }
            XCTAssertEqual(noted, [.init(window: 300, tab: 1, time: 1_000_000)], "the person can go to another page before the next command")
        }
        for script in [SafariBridge.openURLInNewTabScript(Self.page, window: .front), SafariBridge.openNewTabScript(window: .index(2))] {
            let lines = script.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }, start = try XCTUnwrap(lines.firstIndex(of: "if (count of windows) = 0 then"))
            XCTAssertEqual(lines[start...].first { $0.hasPrefix("return ") }, #"return ((id of front window) as text) & ",1,front""#)
        }
        // A page that is behind another one is still called that.
        let behind = await run([["open", Self.page, "--new-window"]])[0]
        XCTAssertTrue(behind.err.contains("opened in the background") && behind.err.contains("--foreground"), behind.err)
    }

    // spectra-scenario: non-interference / A page is opened behind what the person is looking at / the window in front has no id
    func testAWindowThatCannotBePutBackIsSaid() async throws {
        var said: [String] = []
        let place = try await DaemonRequestContext.$appleScriptRunner.withValue({ _ in "300,1,left\n" }) {
            try await SafariBridge.openURLInNewWindow(Self.page) { said.append($0) }
        }
        XCTAssertEqual(place?.flags, "--window-id 300 --tab-in-window 1")
        XCTAssertEqual(place?.isInFront, true)
        XCTAssertEqual(said.count, 1)
        XCTAssertTrue(said.first?.contains("the new window is in front of it") == true, "\(said)")
        XCTAssertFalse(SafariBridge.openURLInNewWindowScript(Self.page, foreground: true).contains(",left"), "it was asked for")
    }

    // spectra-scenario: non-interference / A page is opened behind what the person is looking at / a window without an id
    func testAWindowWithoutAnIDIsSaid() async throws {
        let ran = await run([["open", Self.page, "--new-window"]], on: Fake(windows: []))[0]
        XCTAssertNil(ran.error)
        XCTAssertEqual(ran.out, "")
        XCTAssertTrue(ran.err.contains("did not say which tab it is") && ran.err.contains("is not stopped because of this page"), ran.err)
        // A new tab: the script itself runs here up to the point where it would make one.
        for script in [SafariBridge.openURLInNewTabScript(Self.page, window: .front), SafariBridge.openNewTabScript(window: .index(2))] {
            let start = try XCTUnwrap(script.range(of: "set _w to id of ")), make = try XCTUnwrap(script.range(of: "tell window id _w"))
            var lines = script[start.lowerBound..<make.lowerBound].components(separatedBy: "\n")
            lines[0] = "set _w to missing value"
            var error: NSDictionary?
            NSAppleScript(source: lines.joined(separator: "\n"))?.runOfflineFixture(&error)
            XCTAssertTrue((error?[NSAppleScript.errorMessage] as? String)?.contains("no tab was opened") == true, "\(String(describing: error))\n\(lines)")
        }
    }

    // spectra-scenario: non-interference / A page is opened behind what the person is looking at / open in another window
    // spectra-scenario: human-emulation / Cross-principle conflict leaves the front window alone
    // spectra-scenario: tab-management / Switch to tab in a window by id
    func testAPageInAnotherWindowIsShownThereAndTheWindowStaysBehind() async throws {
        for args in [["open", "https://work.example/2"], ["tab", "focus", "--url", "work.example/2"], ["tab", "2", "--window-id", "202"]] {
            let fake = Fake(), ran = await run([args], on: fake)[0]
            XCTAssertNil(ran.error)
            XCTAssertEqual(forward(fake).count, 1, "\(args)")
            XCTAssertTrue(forward(fake).allSatisfy {
                $0.makesCurrent(tab: 2, ofWindow: 202) && !$0.contains("activate") && !$0.contains("set index")
            }, "\(args): \(forward(fake))")
        }
    }

    // spectra-scenario: navigation / --foreground brings the page to the front / every way to open one
    func testTheFlagBringsThePageForward() async throws {
        for (args, out) in Self.quiet where args[0] != "close" {
            let fake = Fake(), ran = await run([args + ["--foreground"]], on: fake)[0]
            XCTAssertNil(ran.error, "\(args): \(String(describing: ran.error))")
            XCTAssertEqual(forward(fake).filter { $0.contains("activate") }.count, 1, "\(args): \(forward(fake))")
            XCTAssertEqual(ran.out, out, "\(args): the flags are for the next command here too")
            let last = try XCTUnwrap(forward(fake).last), activate = try XCTUnwrap(last.range(of: "activate", options: .backwards))
            for earlier in ["set index", "set current tab", "set URL"] {
                if let found = last.range(of: earlier, options: .backwards) { XCTAssertTrue(found.lowerBound < activate.lowerBound, "\(args): \(last)") }
            }
            // Where a flag named the tab, that tab is shown and its window raised.
            if out.isEmpty {
                XCTAssertTrue(last.contains("set index of window id 202 to 1"), "\(args): \(last)")
                let second = args.contains("2") || args.contains("work.example/2")
                XCTAssertEqual(last.makesCurrent(tab: 2, ofWindow: 202), second, "\(args): \(last)")
            }
            if let made = fake.scripts.first(where: { $0.contains("make new tab") }) {
                XCTAssertTrue(made.contains("set current tab to newTab") && made.contains("set index of window id") && made.contains("activate"), "\(args): \(made)")
            }
        }
        let other = Fake()
        _ = await run([["open", "https://own.example/2", "--foreground"]], on: other)
        XCTAssertTrue(forward(other).contains { $0.makesCurrent(tab: 2, ofWindow: 101) }, "\(forward(other))")
        XCTAssertFalse(other.scripts.contains { $0.contains("make new") || $0.contains("set URL") }, "\(other.scripts)")
        XCTAssertTrue(SafariBridge.openURLInNewWindowScript(Self.page, foreground: true).contains("activate"))
        let fake = Fake()
        _ = await run([["tab", "focus", "--url", "work.example/1", "--foreground"]], on: fake)
        XCTAssertTrue(forward(fake).contains { $0.contains("set index of window id 202 to 1") && $0.contains("activate") }, "the tab is current already; the window is raised")
    }

    // spectra-scenario: navigation / Close tab / one behind the current tab
    // spectra-scenario: document-targeting / Commands with a dialog resolve the target when a flag is given / close sends no keys
    func testATabBehindTheCurrentOneIsClosedWhereItIs() async throws {
        for (args, place) in [(["--url", "own.example/2"], "set _t to tab 2 of window id 101"), (["--url", "work.example/1"], "set _t to tab 1 of window id 202"), (["--window", "2"], "close current tab of window id 202")] {
            let fake = Fake(), ran = await run([["close"] + args], on: fake)[0]
            XCTAssertNil(ran.error)
            let closing = fake.scripts.filter { $0.contains("\nclose _t\n") || $0.contains("\nclose current tab") }
            XCTAssertEqual(closing.count, 1, "\(args)")
            XCTAssertTrue(closing.allSatisfy { $0.contains(place + "\n") }, "\(args): \(closing)")
            XCTAssertEqual(forward(fake), [], "\(args)")
        }
    }

    /// A tab was opened while the windows were listed: the current tab of the window is not known.
    // spectra-scenario: window-enumeration / a tab opened during the enumeration / close
    func testATabIsClosedWhereItIsWhenTheCurrentOneIsNotKnown() async throws {
        final class Scripts: @unchecked Sendable { var all: [String] = [] }
        let scripts = Scripts(), out = JSCommandRoundTripTests.FDCapture(STDOUT_FILENO)
        out.start()
        defer { _ = out.stop() }
        try await DaemonRequestContext.$current.withValue(DaemonRequestContext(probe: { _ in .clear }, environment: [:])) {
            try await DaemonRequestContext.$appleScriptRunner.withValue({ script in
                scripts.all.append(script)
                return script.contains("set windowCount to count of windows") ? #"{{1, 101, "w", 3, {"https://a.example/", "https://b.example/"}, {"a", "b"}}}"# : "101,1,closed\n"
            }) { try await CloseCommand.parse(["--window-id", "101", "--tab-in-window", "1"]).run() }
        }
        XCTAssertEqual(scripts.all.filter { $0.contains("set _t to tab 1 of window id 101\n") && $0.contains("\nclose _t\n") }.count, 1, "\(scripts.all)")
        XCTAssertFalse(scripts.all.contains { s in Self.forward.contains { s.contains($0) } }, "\(scripts.all)")
    }

    /// The places in the source that can bring something forward. A new one has to be added here, with its reason.
    // spectra-scenario: non-interference / Only what a flag asks for can bring Safari forward / the places in the source
    func testNoOtherPlaceInTheSourceBringsAnythingForward() throws {
        let allowed: [String: Int] = [
            // The calls that ask one of these to do it count as well: a new one would else pass here. They are
            // showScript 3, openURL without a window 1, new tab 4, new window 2, tab N 1, the file dialog 1, and
            // `make new document` 3: without a window, and in
            // `--new-window`, which puts the first window back. Calls: focusExistingTab, which only `--foreground` runs, 2
            // and 1 for a new tab; showScript for `open` and for `tab N`; and the functions themselves, 4. A value that is
            // handed on counts too, because it can be `true`: 5 for a new tab or window
            "SafariBridge.swift": 28,
            // A tab that is shown only when it is not yet, for the page that is open already and for the native commands 1;
            // the page that is open already, whose window is raised only when the caller says so, 2
            "SafariBridge+WindowLevel.swift": 3,
            // `--foreground`: the page that is open already 1, a new tab 1; a window made through the menu 2. The flag of
            // the command, handed on: 5 to where the page goes, and the report 1
            "OpenCommand.swift": 10,
            "TabCommand.swift": 6, // `tab N` and `tab focus`, and their flag, handed on: 4
            "SetupCommand.swift": 1, // `setup` opens the System Settings, which the person asked for
            "DaemonConnection.swift": 1, // a dispatch source, nothing of Safari
            "ProfileWindow.swift": 1, // `--new-window --profile --allow-hid`
            "NativeUploadScript.swift": 2, // `--native`: the script of its worker
            "NativeUploadWorker.swift": 1, // the one that makes that script
            "PdfCommand.swift": 4, // `--allow-hid`, and its script 2
        ]
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Sources")
        var found: [String: Int] = [:]
        let word = try NSRegularExpression(pattern: #"\bactivate(?![\w ]*[:?])\b|set index (?:of|to) |set current tab |set frontmost|make new document|AXRaise|(?:foreground|raise): (?!false\b|Bool\b)|usr/bin/open|NSWorkspace\.shared\.open|\b(?:showScript|focusExistingTab|switchToTab|performTabSwitchIfNeeded|ProfileWindow\.open|NativeUploadScript\.make|exportScript)\("#)
        for case let url as URL in try XCTUnwrap(FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil)) where url.pathExtension == "swift" {
            for line in try String(contentsOf: url, encoding: .utf8).split(separator: "\n") {
                let code = line.trimmingCharacters(in: .whitespaces)
                guard !code.hasPrefix("//") else { continue }
                let text = code.components(separatedBy: " // ")[0]
                let count = word.numberOfMatches(in: text, range: NSRange(text.startIndex..., in: text))
                if count > 0 { found[url.lastPathComponent, default: 0] += count }
            }
        }
        XCTAssertEqual(found, allowed)
    }

    /// How many times each file of the source presses a key, comments and the messages that say "no keystroke" aside.
    private static func placesThatPressKeys() throws -> [String: Int] {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Sources")
        var found: [String: Int] = [:]
        let word = try NSRegularExpression(pattern: #"(?<!\bno )(?<!\bno further )\b(?:keystroke|key code|key down|key up)\b|CGEvent|IOHIDPost|AXUIElementPostKeyboardEvent"#)
        for case let url as URL in try XCTUnwrap(FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil)) where url.pathExtension == "swift" {
            for line in try String(contentsOf: url, encoding: .utf8).split(separator: "\n")
                where !["//", "--"].contains(where: line.trimmingCharacters(in: .whitespaces).hasPrefix) {
                let count = word.numberOfMatches(in: String(line), range: NSRange(line.startIndex..., in: line))
                if count > 0 { found[url.lastPathComponent, default: 0] += count }
            }
        }
        return found
    }

    /// Every place in the source that presses a key. A new one has to be added here, with the flag that allows it. The
    /// three are the one that types a path into a file dialog, for `pdf`; without its flag it does not run.
    // spectra-scenario: non-interference / New command classified before merge / the places that press keys
    func testNoOtherPlaceInTheSourcePressesKeys() async throws {
        let found = try Self.placesThatPressKeys()
        XCTAssertEqual(found, ["SafariBridge.swift": 3])
        XCTAssertEqual(SafariBridge.fileDialogNavigationScript(path: "/a").components(separatedBy: "keystroke ").count - 1, 3, "all three are in it")

        let (_, dialogs) = await upload(["--window-id", "202"], on: Fake())
        XCTAssertEqual(dialogs, [])
        let exported = await PdfCommand.$nativeExporter.withValue({ _ in XCTFail("no flag was given") }) {
            await run([["pdf", NSTemporaryDirectory() + UUID().uuidString + ".pdf"]])
        }
        XCTAssertTrue(exported[0].error?.localizedDescription.contains("--allow-hid") == true, String(describing: exported[0].error))
    }

    // MARK: a command that names no tab

    // spectra-scenario: non-interference / A command that names no tab after a page was opened behind / one that changes the page
    func testAChangeWithoutATargetIsStoppedAndSaysHowToNameTheTab() async throws {
        let a = "#a", file = #filePath
        for next in [["back"], ["forward"], ["reload"], ["close"], ["click", a], ["dblclick", a], ["check", a], ["uncheck", a], ["drag", a, a], ["hover", a],
                     ["focus", a], ["mouse", "move", "1", "2"], ["mouse", "down"], ["mouse", "up"], ["mouse", "wheel", "5"], ["press", "Enter"], ["fill", a, "x"], ["type", a, "x"], ["select", a, "x"], ["find", "text", "x", "click"],
                     ["scroll", "down"], ["scrollintoview", a], ["highlight", a], ["set", "media", "dark"], ["js", "1"], ["wait", "--js", "1"],
                     ["upload", "input", file], ["upload", "input", file, "--native"], ["cookies", "set", "k", "v"], ["cookies", "clear"],
                     ["storage", "local", "set", "k", "v"], ["storage", "local", "remove", "k"], ["storage", "local", "clear"],
                     ["storage", "session", "set", "k", "v"], ["storage", "session", "remove", "k"], ["storage", "session", "clear"], ["console", "--start"],
                     ["console", "--clear"], ["errors", "--start"], ["errors", "--clear"], ["tab", "unmark"], ["open", Self.page + "b", "--replace-tab"]] {
            for profile in [[], ["--profile", "個人"]] {
                let fake = Fake(), ran = await run([["open", Self.page] + profile, next + profile], on: fake)
                let error = (ran[1].error?.localizedDescription ?? "") + ran[1].err // `tab unmark` prints it and exits with 2
                XCTAssertTrue(error.contains("--window-id 101 --tab-in-window 3") && error.contains("--window 1") && error.contains("Nothing was sent"), "\(next + profile): \(error)")
                XCTAssertFalse(fake.scripts.contains { $0.contains("do JavaScript") || $0.contains("return _place") || $0.contains(Self.page + "b") }, "\(next + profile)")
            }
        }
    }

    // spectra-scenario: non-interference / A command that names no tab after a page was opened behind / one that names it
    func testACommandThatNamesATabGoesOn() async throws {
        for next in [["reload", "--window-id", "101", "--tab-in-window", "2"], ["reload", "--window", "1"], ["reload", "--url", "own.example/2"]] {
            let ran = await run([["open", Self.page], next])
            XCTAssertFalse(ran[1].error is BackgroundTabNotNamed, "\(next): \(String(describing: ran[1].error))")
        }
    }

    // spectra-scenario: non-interference / A command that names no tab after a page was opened behind / one that reads
    func testAReadWithoutATargetIsToldWhichTabItReads() async throws {
        for shown in [1, nil] {
            let ran = await run([["open", Self.page], ["get", "url"]], shown: [1, shown])
            XCTAssertNil(ran[1].error)
            XCTAssertEqual(ran[1].out, "https://own.example/1\n")
            XCTAssertTrue(ran[1].err.contains("reads the tab that is in front now") && ran[1].err.contains("--window-id 101 --tab-in-window 3"), ran[1].err)
        }

        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        struct Stop: Error {}
        let exported = await PdfCommand.$nativeExporter.withValue({ _ in throw Stop() }) {
            await run([["open", Self.page], ["pdf", "--allow-hid", folder.path + "/page.pdf"]])
        }
        XCTAssertTrue(exported[1].err.contains("--window-id 101 --tab-in-window 3"), exported[1].err)
    }

    /// The flag may come from a program: its help is where an agent reads that the person comes first.
    // spectra-scenario: non-interference / Only what a flag asks for can bring Safari forward / an agent reads it in the help
    func testTheHelpOfEachFlagSaysToAskThePerson() {
        let commands: [(ParsableCommand.Type, String)] = [(OpenCommand.self, "--foreground"), (TabSwitchCommand.self, "--foreground"),
                                                         (TabFocusCommand.self, "--foreground"), (UploadCommand.self, "--native"),
                                                         (UploadCommand.self, "--allow-hid"), (PdfCommand.self, "--allow-hid"), (OpenCommand.self, "--allow-hid")]
        for (command, flag) in commands {
            // The entry of this flag alone: the next one has a sentence of its own.
            let entries = command.helpMessage(columns: 200).components(separatedBy: "\n  -").map { "-" + $0 }.filter { $0.hasPrefix(flag + " ") }
            XCTAssertEqual(entries.count, 1, "\(command) \(flag)")
            let words = entries.joined().split(whereSeparator: \.isWhitespace).joined(separator: " ")
            XCTAssertTrue(words.contains("agent should ask the person"), "\(command): \(words)")
        }
        // These two advise `--allow-hid` in their own entry.
        for flag in ["--allow-unscoped-window", "--profile"] {
            let entry = OpenCommand.helpMessage(columns: 200).components(separatedBy: "\n  -").map { "-" + $0 }.first { $0.hasPrefix(flag + " ") } ?? ""
            let words = entry.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            XCTAssertTrue(words.contains("--allow-hid") && words.contains("agent should ask the person first"), "\(flag): \(words)")
        }
    }

    // spectra-scenario: non-interference / A command that names no tab after a page was opened behind / when it does not count
    // spectra-scenario: non-interference / A command that names no tab after a page was opened behind / no window is open any more
    func testWhenACommandWithoutATargetGoesOn() async throws {
        let open = ["open", Self.page], reload = ["reload"]
        let cases: [(String, [[String]], [Double], [Int?])] = [
            ("nothing was opened behind", [reload], [], []),
            ("the page that was opened is the one in front", [["open", "https://own.example/1"], reload], [], []),
            ("the person went to the page that was opened", [open, reload], [], [1, 3]),
            ("half an hour later", [open, reload], [0, 30], []),
            ("the page was shown afterwards", [open, ["open", Self.page, "--foreground"], reload], [], []),
            ("a tab was shown by tab focus", [open, ["tab", "focus", "--url", "own.example/2", "--foreground"], reload], [], []),
            ("a tab was shown by its number", [open, ["tab", "2", "--foreground"], reload], [], []),
            ("a tab was navigated and shown", [open, ["open", Self.page + "b", "--url", "own.example/2", "--foreground"], reload], [], []),
            ("the tab in front was navigated and shown", [open, ["open", Self.page + "b", "--replace-tab", "--window", "1", "--foreground"], reload], [], []),
            ("a tab of the front window was chosen", [open, ["tab", "2"], reload], [], []),
            ("a tab of the front window was chosen, after a page was opened in another window", [open + ["--profile", "Work"], ["tab", "2"], reload], [], []),
            ("the tab was opened in another profile", [["open", Self.page, "--profile", "Work"], ["reload", "--profile", "個人"]], [], []),
        ]
        for (name, commands, minutes, shown) in cases {
            let ran = await run(commands, at: minutes, shown: shown)
            XCTAssertFalse(ran.last?.error is BackgroundTabNotNamed, name)
        }
        // A new window that Safari gives no id is in front after `--foreground`. Behind, it leaves the earlier note as it is.
        for (flag, stopped) in [(["--foreground"], false), ([], true)] {
            let ran = await run([open, ["open", Self.page + "b", "--new-window"] + flag, reload], unnamed: true)
            XCTAssertNil(ran[1].error, String(describing: ran[1].error))
            XCTAssertEqual(ran[1].out, "", "it has no id")
            XCTAssertEqual(ran[2].error is BackgroundTabNotNamed, stopped, "\(flag): \(String(describing: ran[2].error))")
        }
        // `tab 2` chose what window 101 shows, so its own note is over for `--profile` as well.
        let chosen = await run([open, ["tab", "2"], ["reload", "--profile", "個人"]])
        XCTAssertFalse(chosen[2].error is BackgroundTabNotNamed)
        // A tab closed to the left of the noted one moves the note. It is still one that counts with `--profile` only.
        let moved = await run([open + ["--profile", "Work"], ["tab", "2"], ["close", "--url", "work.example/1"], reload, reload + ["--profile", "Work"]],
                              shown: [1, 1, 2, 2, 2], made: "202,3\n")
        XCTAssertNil(moved[2].error, String(describing: moved[2].error))
        XCTAssertFalse(moved[3].error is BackgroundTabNotNamed, String(describing: moved[3].error))
        XCTAssertTrue(moved[4].error?.localizedDescription.contains("--window-id 202 --tab-in-window 2") == true, String(describing: moved[4].error))
        // No window is open any more: there is no page of anyone. The command says that itself, or makes a new window.
        let file = NSTemporaryDirectory() + "sb-notes-\(UUID().uuidString).json", none = Fake(windows: [])
        defer { Self.remove(file) }
        _ = await run([open], file: file)
        let gone = await run([reload, ["get", "url"], ["open", Self.page + "b", "--replace-tab"]], on: none, shown: [nil, nil, nil], file: file)
        XCTAssertEqual(gone[0].error?.localizedDescription, SafariBrowserError.noTabInFront(windowIsOpen: false).localizedDescription)
        XCTAssertEqual(gone[1].error?.localizedDescription, gone[0].error?.localizedDescription)
        XCTAssertFalse(gone[1].err.contains("reads the tab that is in front"), gone[1].err)
        XCTAssertEqual(gone[1].out, "")
        XCTAssertNil(gone[2].error, String(describing: gone[2].error))
        XCTAssertTrue(none.scripts.contains { $0.contains("make new document") && $0.contains(Self.page + "b") }, "\(none.scripts)")
        // The first window of the profile has no tab: there is no page of anyone either.
        let work = Fake(windows: [(303, "Work", []), (202, "Work", ["https://work.example/1"])]), empty = await run([open + ["--window-id", "202", "--new-tab"], reload + ["--profile", "Work"]], on: work)
        XCTAssertNil(empty[0].error)
        XCTAssertFalse(empty[1].error is BackgroundTabNotNamed, String(describing: empty[1].error))
        let late = await run([open, reload], at: [0, 29.9])
        XCTAssertTrue(late[1].error is BackgroundTabNotNamed, "just before half an hour")
    }

    // spectra-scenario: non-interference / A command that names no tab after a page was opened behind / what does not let it go on
    func testWhatDoesNotLetACommandWithoutATargetGoOn() async throws {
        let open = ["open", Self.page], reload = ["reload"], own = "https://own.example/"
        let three: [(id: Int, profile: String, tabs: [String])] = [(101, "個人", [own + "1", own + "2", Self.page]), (202, "Work", ["https://work.example/1"])]
        let cases: [(String, [[String]], [Int?], String)] = [
            ("Safari does not say what is in front", [open, reload], [1, nil], "--window-id 101 --tab-in-window 3"),
            ("a page that the person had open was used before", [["open", own + "1"], open, reload], [], "--window-id 101 --tab-in-window 3"),
            ("a tab of another profile was chosen", [open, ["tab", "1", "--profile", "Work"], reload], [], "--window-id 101 --tab-in-window 3"),
            ("a tab of the front window was chosen, not of this one", [open + ["--profile", "Work"], ["tab", "2"], reload + ["--profile", "Work"]], [], "--window-id 202 --tab-in-window 2"),
            ("a page was shown in the other window", [open + ["--profile", "Work"], open + ["--new-tab", "--foreground"], reload + ["--profile", "Work"]], [], "--window-id 202 --tab-in-window 2"),
            ("a tab to its left was closed", [open, ["close", "--url", "own.example/2"], reload], [], "--window-id 101 --tab-in-window 2"),
            ("a tab to its left was closed, and its old place is shown", [open, ["close", "--url", "own.example/2"], reload], [1, 1, 3], "--window-id 101 --tab-in-window 2"),
            ("it was closed", [open, ["close", "--url", "//n.example"], reload], [], "has been closed, or its position is no longer known"),
            ("it was closed, and the tab at its place is shown", [open, ["close", "--url", "//n.example"], reload], [1, 1, 3], "has been closed"),
        ]
        // The tab in front has the same position as the one that was opened, in another window.
        let other = await run([["open", "https://work.example/1"], reload])
        XCTAssertTrue(other[1].error?.localizedDescription.contains("--window-id 202 --tab-in-window 1") == true, "\(String(describing: other[1].error))")
        // Found in another Space: the tab is the current one there, and the person does not see it.
        let away = await Spaces.run({ _, _ in .max }) { await run([["open", own + "2", "--profile", "個人", "--foreground"], reload]) }
        XCTAssertNil(away[0].error)
        XCTAssertTrue(away[1].error?.localizedDescription.contains("--window-id 101 --tab-in-window 2") == true, "\(String(describing: away[1].error))")
        for (name, commands, shown, says) in cases {
            let ran = await run(commands, on: Fake(windows: three), shown: shown)
            XCTAssertNil(ran[commands.count - 2].error, name)
            let error = ran.last?.error
            XCTAssertTrue(error is BackgroundTabNotNamed && error?.localizedDescription.contains(says) == true, "\(name): \(String(describing: error))")
        }
    }

    /// A window that is opened through Safari's menu is in front: the notes of the others count with `--profile` only.
    // spectra-scenario: non-interference / A command that names no tab after a page was opened behind / a window through the menu
    func testAWindowOpenedThroughTheMenuIsNamedAndEndsTheNotes() async throws {
        let file = NSTemporaryDirectory() + "sb-notes-\(UUID().uuidString).json"
        defer { Self.remove(file) }
        _ = await run([["open", Self.page]], file: file)
        final class Pressed: @unchecked Sendable { var now = false }
        let pressed = Pressed(), out = JSCommandRoundTripTests.FDCapture(STDOUT_FILENO)
        out.start()
        try await BackgroundTabs.$file.withValue(file) {
            try await BackgroundTabs.$now.withValue({ 1_000_000 }) {
                try await ProfileWindow.$surroundings.withValue(.init(session: GUISession { [:] }, sleep: { _ in })) {
                    try await DaemonRequestContext.$appleScriptRunner.withValue({ script in
                        if script.contains("System Events") { pressed.now = true; return "PRESSED" }
                        if script == WindowChoice.idsScript { return "ids:" }
                        return FakeEnumeration.sourceForm(pressed.now ? [.titledTabs(id: 300, profile: "Work", urls: [Self.page])] : [])
                    }) { try await OpenCommand.parse([Self.page, "--new-window", "--profile", "Work", "--allow-hid"]).run() }
                }
                XCTAssertEqual(BackgroundTabs.entries(), [.init(window: 101, tab: 3, time: 1_000_000, past: true)])
            }
        }
        XCTAssertEqual(out.stop(), "--window-id 300 --tab-in-window 1\n")
    }

    /// Without a note no question goes to Safari, and the notes hold nothing about the page.
    func testTheNotesHoldOnlyWhereTheTabIs() async throws {
        let file = NSTemporaryDirectory() + "sb-notes-\(UUID().uuidString).json"
        defer { Self.remove(file) }
        let quiet = Fake()
        _ = await run([["reload"]], on: quiet, file: file)
        XCTAssertFalse(quiet.scripts.contains { $0.contains("set _id to id of window 1") }, "\(quiet.scripts)")
        _ = await run([["open", "https://secret.example/?token=1"]], file: file)
        let note = try String(contentsOfFile: file, encoding: .utf8)
        XCTAssertEqual(try JSONDecoder().decode([BackgroundTabs.Entry].self, from: Data(note.utf8)), [.init(window: 101, tab: 3, time: 1_000_000)])
        XCTAssertFalse(note.contains("example"), note)
        XCTAssertEqual(try FileManager.default.attributesOfItem(atPath: file)[.posixPermissions] as? Int, 0o600)
        for broken in ["", "{", "[{\"window\":\"a\"}]"] {
            try broken.write(toFile: file, atomically: true, encoding: .utf8)
            let ran = await run([["reload"]], file: file)
            XCTAssertFalse(ran[0].error is BackgroundTabNotNamed, broken)
        }
    }

    // spectra-scenario: non-interference / A command that names no tab after a page was opened behind / the steps of exec
    func testTheStepsOfExecAreStoppedOneByOne() async throws {
        let file = NSTemporaryDirectory() + "sb-notes-\(UUID().uuidString).json"
        defer { Self.remove(file) }
        _ = await run([["open", Self.page]], file: file)
        func inDaemon(_ body: @escaping @Sendable () async throws -> Void) async -> (error: Error?, scripts: [String], said: String) {
            await self.inDaemon(notes: file, body)
        }
        for (cmd, args, changes) in [("click", ["#a"], true), ("js", ["1"], true), ("press", ["Enter"], true), ("storage local set", ["get", "b"], true),
                                     ("storage local remove", ["get"], true), ("storage local get", ["set"], false), ("get url", [], false),
                                     ("get text", [], false), ("documents", [], false)] as [(String, [String], Bool)] {
            let ran = await inDaemon { _ = try await InProcessStepDispatcher().dispatch(cmd: cmd, args: args, sharedTargetArgs: []) }
            XCTAssertEqual(ran.error is BackgroundTabNotNamed, changes, "\(cmd) \(args): \(String(describing: ran.error))")
            if changes { XCTAssertFalse(ran.scripts.contains { $0.contains("do JavaScript") }, cmd) }
            XCTAssertEqual(ran.said.contains("--window-id 101 --tab-in-window 3"), !changes && cmd != "documents", "\(cmd): \(ran.said)")
        }
        // The marker writes into the title before the first step, whatever that step does.
        let request = Data(#"{"steps":[{"cmd":"get url"}],"targetArgs":[],"maxSteps":5,"markTab":"persist"}"#.utf8)
        let marked = await inDaemon { _ = try await DaemonDispatch.Handlers.execRunScript(paramsData: request) }
        XCTAssertTrue(marked.error is BackgroundTabNotNamed, String(describing: marked.error))
        XCTAssertFalse(marked.scripts.contains { $0.contains("document.title") }, "\(marked.scripts)")
        XCTAssertEqual(marked.error.map { "\($0)" }, marked.error?.localizedDescription, "the daemon answers with this text")

        // What the caller of `exec` gets for a step that was stopped.
        final class Answer: @unchecked Sendable { var data = Data() }
        let answer = Answer(), click = Data(##"{"steps":[{"cmd":"click","args":["#a"]}],"targetArgs":[],"maxSteps":5}"##.utf8)
        _ = await inDaemon { answer.data = try await DaemonDispatch.Handlers.execRunScript(paramsData: click) }
        let text = String(decoding: answer.data, as: UTF8.self)
        XCTAssertTrue(text.contains("tabNotNamed") && text.contains("--window-id 101 --tab-in-window 3") && text.contains("--window 1"), text)
    }

    /// `--full` scrolls the page to its top and changes the size of the window; without it a screenshot only reads.
    // spectra-scenario: non-interference / A command that names no tab after a page was opened behind / one that changes the page
    func testAFullScreenshotWithoutATargetIsAChange() async {
        let file = NSTemporaryDirectory() + "sb-notes-\(UUID().uuidString).json"
        defer { Self.remove(file) }
        _ = await run([["open", Self.page]], file: file)
        for (args, stopped) in [(["--full", "x.png"], true), (["x.png"], false), (["--full", "x.png", "--window-id", "101"], false)] {
            let ran = await inDaemon(notes: file) { _ = try await ScreenshotCommand.parse(args).resolveCaptureTarget() }
            XCTAssertEqual(ran.error is BackgroundTabNotNamed, stopped, "\(args): \(String(describing: ran.error))")
        }
    }

    /// Runs a part of a daemon request with one file of notes.
    private func inDaemon(notes: String?, _ body: @escaping @Sendable () async throws -> Void) async -> (error: Error?, scripts: [String], said: String) {
        let fake = Fake(), context = DaemonRequestContext(probe: { _ in .clear }, environment: [:])
        var thrown: Error?
        do {
            try await BackgroundTabs.$file.withValue(notes) {
                try await BackgroundTabs.$now.withValue({ 1_000_000 }) {
                    try await DaemonRequestContext.$current.withValue(context) {
                        try await DaemonRequestContext.$appleScriptRunner.withValue(respond(fake, shown: 1), operation: body)
                    }
                }
            }
        } catch { thrown = error }
        return (thrown, fake.scripts, context.diagnostics.joined())
    }

    // spectra-scenario: non-interference / Daemon respects Layer 1 noop / steps on the tab in front
    func testStepsInTheDaemonOnTheTabInFrontBringNothingForward() async throws {
        for target in [[], ["--window", "1"], ["--window-id", "101"], ["--url", "own.example/1"]] {
            let ran = await inDaemon(notes: nil) {
                for (cmd, args) in [("get url", []), ("js", ["1"]), ("click", ["#a"]), ("documents", [])] as [(String, [String])] {
                    _ = try await InProcessStepDispatcher().dispatch(cmd: cmd, args: args, sharedTargetArgs: target)
                }
            }
            XCTAssertNil(ran.error, "\(target)")
            XCTAssertGreaterThan(ran.scripts.count, 3, "\(target)")
            XCTAssertFalse(ran.scripts.contains { s in Self.forward.contains { s.contains($0) } }, "\(target): \(ran.scripts)")
        }
    }

    // spectra-scenario: non-interference / A command that names no tab after a page was opened behind / two that open at once
    func testNotesOfCommandsThatEndTogetherAreAllKept() async throws {
        let file = NSTemporaryDirectory() + "sb-notes-\(UUID().uuidString).json"
        defer { Self.remove(file) }
        BackgroundTabs.$file.withValue(file) {
            BackgroundTabs.$now.withValue({ 1_000_000 }) {
                let context = BackgroundTabs.file
                DispatchQueue.concurrentPerform(iterations: 40) { i in
                    BackgroundTabs.$file.withValue(context) {
                        BackgroundTabs.$now.withValue({ 1_000_000 }) { XCTAssertTrue(BackgroundTabs.add(.init(window: i + 1, tab: 2))) }
                    }
                }
                XCTAssertEqual(Set(BackgroundTabs.entries().map(\.window)), Set(1...40))
            }
        }
    }

    // spectra-scenario: non-interference / A command that names no tab after a page was opened behind / the note cannot be written
    func testANoteThatCannotBeWrittenIsSaid() async {
        let ran = await run([["open", Self.page]], file: "/dev/null/notes.json")[0]
        XCTAssertNil(ran.error)
        XCTAssertEqual(ran.out, "--window-id 101 --tab-in-window 3\n")
        XCTAssertTrue(ran.err.contains("could not be noted") && ran.err.contains("Give it the flags above"), ran.err)
    }

    // spectra-scenario: non-interference / Only what a flag asks for can bring Safari forward / a hint names the flag
    func testAHintThatNamesTheFlagSaysToAskThePerson() async {
        for page in [Self.page, "https://own.example/2", "https://work.example/2"] {
            let ran = await run([["open", page]])[0]
            XCTAssertTrue(ran.err.contains("--foreground") && ran.err.contains("agent should ask the person first"), "\(page): \(ran.err)")
        }
    }

    // spectra-scenario: non-interference / Only what a flag asks for can bring Safari forward / other hints
    func testEveryHintThatChangesWhatIsShownSaysToAskThePerson() async throws {
        let big = try XCTUnwrap(UploadCommand.parse(["input", "/no/such/file"]))
        var tooBig = ""
        XCTAssertThrowsError(try big.jsSizeNotice(size: 11 * 1_048_576)) { tooBig = "\($0)" }
        let window = await run([["open", Self.page, "--new-window", "--profile", "Work"]])[0], pdf = await run([["pdf", "/no/such/page.pdf"]])[0]
        let hints: [(String, String)] = [
            ("--allow-hid", "\(try XCTUnwrap(window.error))"), ("--allow-hid", pdf.err), ("--native", tooBig),
            ("tab focus", try XCTUnwrap(BackgroundTabDiagnostics.warning(for: .background, after: .timeout))),
            ("tab focus", try XCTUnwrap(BackgroundTabDiagnostics.warning(for: .background, after: .emptyText))),
            ("safari-browser tab 2", try XCTUnwrap(SafariBrowserError.backgroundTabNotCapturable(windowIndex: 1, tabIndex: 2).errorDescription)),
            ("safari-browser tab <N>", try XCTUnwrap(SafariBrowserError.imageCroppingFailed(reason: "x").errorDescription)),
        ]
        for (names, text) in hints {
            let words = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            XCTAssertTrue(words.contains(names) && words.contains("agent should ask the person first"), "\(names): \(text)")
        }
    }

    // spectra-scenario: reply-tool / Get URL via reply tool / a note on stderr
    func testTheChannelGivesWhatTheCommandSaid() throws {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("channel/command-output.js")
        let context = try XCTUnwrap(JSContext())
        context.evaluateScript(try String(contentsOf: file, encoding: .utf8).replacingOccurrences(of: "export function", with: "function"))
        for (out, err, text) in [("https://a.example/\n", "", "https://a.example/"), ("https://a.example/\n", "note: x\n", "https://a.example/\n\n[stderr]\nnote: x"),
                                 ("", "note: x\n", "[stderr]\nnote: x"), ("", "", "(no output)")] {
            let result = context.objectForKeyedSubscript("commandResult").call(withArguments: [["stdout": out, "stderr": err, "status": 0]])
            let content = result?.toDictionary()?["content"] as? [[String: String]]
            XCTAssertEqual(content, [["type": "text", "text": text]])
        }
    }

    // spectra-scenario: reply-tool / A command that fails / with and without a message
    func testTheChannelSaysWhyACommandFailed() throws {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("channel/command-output.js")
        let context = try XCTUnwrap(JSContext())
        context.evaluateScript(try String(contentsOf: file, encoding: .utf8).replacingOccurrences(of: "export function", with: "function"))
        // As `spawnSync` answers: the message of an error has the path of the program.
        func error(_ code: String) -> [String: Any] { ["code": code, "message": "spawnSync /a/path/safari-browser \(code)"] }
        for (run, text) in [
            (["stderr": "Error: no tab\n", "status": 1], "Error: no tab"), (["stderr": "", "status": 1], "exit 1"),
            (["stderr": " \n", "signal": "SIGKILL"], "it was ended by SIGKILL"),
            (["stderr": "", "signal": "SIGTERM", "error": error("ETIMEDOUT")], "it took too long and was stopped"),
            (["stderr": "note: x\n", "signal": "SIGTERM", "error": error("ETIMEDOUT")], "note: x\n\nit took too long and was stopped"),
            (["error": error("ENOENT")], "the program was not found"), (["stderr": "", "error": error("EACCES")], "it could not be run (EACCES)"),
        ] as [([String: Any], String)] {
            context.exception = nil
            context.objectForKeyedSubscript("commandResult").call(withArguments: [run])
            XCTAssertEqual(context.exception?.objectForKeyedSubscript("message").toString(), text)
        }
    }

    // MARK: upload

    // spectra-scenario: document-targeting / Current tab of a window by id / upload without a flag
    func testAnUploadWithoutAFlagStaysInTheWindowItWasGiven() async {
        for target in [["--window", "2"], ["--window-id", "202"]] {
            let fake = Fake()
            _ = await run([["upload", "input", #filePath] + target], on: fake)
            let page = fake.scripts.filter { $0.contains("do JavaScript") }
            XCTAssertFalse(page.isEmpty, "\(target)")
            XCTAssertTrue(page.allSatisfy { $0.contains("window id 202") }, "\(target): \(page)")
        }
    }

    // spectra-scenario: file-upload / Upload without a flag goes through JavaScript / whatever permissions there are
    func testAnUploadWithoutAFlagOpensNoDialog() async throws {
        let fake = Fake()
        let (_, dialogs) = await upload(["--window-id", "202"], on: fake)
        XCTAssertEqual(dialogs, [])
        XCTAssertTrue(fake.scripts.contains { $0.contains("do JavaScript") }, "\(fake.scripts)")
        XCTAssertFalse(fake.scripts.contains { $0.contains("System Events") || $0.contains("activate") || $0.contains("set index") }, "\(fake.scripts)")
        // The permissions of whoever runs this test are one case only. The other holds because the command does not look.
        let source = try String(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/SafariBrowser/Commands/UploadCommand.swift"), encoding: .utf8)
        for look in ["AXIsProcessTrusted", "isAccessibilityPermitted", "accessibilityProbe"] { XCTAssertFalse(source.contains(look), look) }
    }

    func testTheTwoWaysOfAnUploadExcludeEachOther() {
        for native in ["--native", "--allow-hid"] {
            XCTAssertThrowsError(try UploadCommand.parse(["--js", native, "input", #filePath])) { XCTAssertTrue("\($0)".contains("give one of them"), "\($0)") }
        }
    }

    /// Runs `upload` with a file dialog that is only written down. "DIALOG" on stderr marks where it would open.
    private func upload(_ args: [String], on fake: Fake) async -> (ran: Ran, dialogs: [String]) {
        final class Dialogs: @unchecked Sendable { var scripts: [String] = [] }
        let dialogs = Dialogs()
        let ran = await UploadCommand.$fileDialog.withValue(NativeUploadRun.dialog { request in
            dialogs.scripts.append(request.makeScript())
            UploadCommand.warnOnStderr("DIALOG")
        }) { await run([["upload", "input", #filePath] + args], on: fake)[0] }
        return (ran, dialogs.scripts)
    }

    // spectra-scenario: non-interference / Warning before file dialog clipboard use / each flag
    func testEachFlagForTheFileDialogOpensItAndWarnsBefore() async throws {
        for flag in ["--allow-hid", "--native"] {
            let (ran, dialogs) = await upload([flag, "--window-id", "202"], on: Fake())
            XCTAssertNil(ran.error, "\(flag): \(String(describing: ran.error))")
            XCTAssertEqual(dialogs.count, 1, flag)
            XCTAssertTrue(dialogs.allSatisfy { $0.contains("AXPress") && !$0.contains("keystroke") }, flag)
            let warning = try XCTUnwrap(ran.err.range(of: UploadCommand.nativeInterferenceWarning), ran.err), dialog = try XCTUnwrap(ran.err.range(of: "DIALOG"))
            XCTAssertTrue(warning.lowerBound < dialog.lowerBound, ran.err)
            XCTAssertEqual(ran.out, "", flag)
        }
        let (_, none) = await upload(["--window-id", "202"], on: Fake())
        XCTAssertEqual(none, [], "without a flag there is no dialog")
    }

    /// `--profile` alone: the page in front is one of another profile. The field is clicked in the window of the profile that
    /// was named, and that window is raised for the dialog.
    // spectra-scenario: document-targeting / The file dialog for a profile / a page of another profile in front
    func testTheFileDialogOfAProfileIsForAWindowOfThatProfile() async throws {
        // Two windows of the profile: it is the first of them.
        let fake = Fake(windows: [(101, "個人", ["https://own.example/1"]), (202, "Work", ["https://work.example/1"]), (303, "Work", ["https://work.example/2"])])
        let (ran, dialogs) = await upload(["--native", "--profile", "Work"], on: fake)
        XCTAssertNil(ran.error, String(describing: ran.error))
        XCTAssertFalse(fake.scripts.contains { $0.contains("do JavaScript") }, "\(fake.scripts)")
        XCTAssertEqual(dialogs.count, 1)
        XCTAssertTrue(dialogs.allSatisfy { $0.contains("set uploadWindowID to 202\n") && $0.range(of: #"window (?!id )[0-9]"#, options: .regularExpression) == nil }, "\(dialogs)")
    }

    /// `upload --native` for a page that is shown already: no switch, and then the window is raised for the dialog.
    // spectra-scenario: document-targeting / Target URL already in current tab
    func testATabThatIsShownIsNotSwitchedBeforeTheDialog() async throws {
        let fake = Fake(), (ran, dialogs) = await upload(["--native", "--url", "own.example/1"], on: fake)
        XCTAssertNil(ran.error, String(describing: ran.error))
        XCTAssertTrue(forward(fake).allSatisfy { $0.contains("if (index of current tab of window id 101) is not 1 then set current tab") && !$0.contains("activate") }, "\(forward(fake))")
        let script = try XCTUnwrap(dialogs.first)
        let id = try XCTUnwrap(script.range(of: "set uploadWindowID to 101\n")), raise = try XCTUnwrap(script.range(of: "set index of window id uploadWindowID to 1", range: id.upperBound..<script.endIndex))
        XCTAssertNotNil(script.range(of: "perform action \"AXPress\"", range: raise.upperBound..<script.endIndex))
    }
}
