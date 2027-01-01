import ArgumentParser
import XCTest
@testable import SafariBrowser

/// Regression guards for the "zero-tab Safari window" family (#85, #86, #87).
///
/// A Safari window with 0 tabs exists but has no `current tab`; AppleScript
/// that reads `current tab` unconditionally raises `-1728`. These tests assert
/// the guard *structure* in the pure AppleScript-string outputs — this repo
/// tests AppleScript at the string level (see DocumentsCommandTests /
/// PreCompiledScriptsTests).
///
/// Coverage boundary (#88 re-verify finding 4): there is currently **no** E2E
/// harness exercising a live 0-tab window — these string assertions plus the
/// parser/resolver tests below are the whole safety net. Creating a real 0-tab
/// Safari window on demand is not scriptable without HID, which the
/// non-interference contract forbids; a harness would have to wait for the
/// state to occur naturally. Do not read these tests as live-behavior proof.
///
/// Assertion discipline (#88 re-verify): pin the guard *block* (condition +
/// body), not merely textual precedence — a "keyword before read" check passes
/// even when a refactor moves the read outside the guard's `end if`, or inverts
/// the condition, or empties the body. Helpers below extract the guarded region.
final class ZeroTabWindowGuardTests: XCTestCase {

    /// The statements between an AppleScript guard keyword and its next `end if`.
    private func guardBody(_ script: String, after keyword: String) -> Substring? {
        guard let start = script.range(of: keyword),
              let endIf = script.range(of: "end if", range: start.upperBound..<script.endIndex)
        else { return nil }
        return script[start.upperBound..<endIf.lowerBound]
    }

    /// The first statement immediately after a keyword: whitespace and `--` comment lines are skipped.
    private func firstStatement(_ script: String, after keyword: String) -> Substring? {
        guard let start = script.range(of: keyword) else { return nil }
        var rest = script[start.upperBound...].drop(while: { $0 == " " || $0 == "\n" || $0 == "\t" })
        while rest.hasPrefix("--") {
            rest = rest.drop(while: { $0 != "\n" }).drop(while: { $0 == " " || $0 == "\n" || $0 == "\t" })
        }
        return rest
    }

    // MARK: - #85 listAllWindows enumeration

    func testListAllWindowsScript_countsTabsBeforeReadingCurrentTab() {
        // #379: a window is counted and read by its id, or by its position
        // when it has none; in both the count comes before the current tab.
        let script = SafariBridge.listAllWindowsScript
        for ref in ["window w", "window id winID"] {
            guard let countRange = script.range(of: "count of tabs of \(ref)"),
                  let currentRange = script.range(of: "current tab of \(ref)") else {
                return XCTFail("script missing expected tab / current-tab references for `\(ref)`")
            }
            XCTAssertLessThan(
                countRange.lowerBound, currentRange.lowerBound,
                "must count tabs BEFORE reading current tab so 0-tab windows are skipped (#85): \(ref)")
        }
    }

    func testListAllWindowsScript_guardsZeroTabWindows() {
        XCTAssertTrue(
            SafariBridge.listAllWindowsScript.contains("if tabCount > 0"),
            "0-tab windows must be skipped via a tabCount guard (#85)")
    }

    func testListAllWindowsScript_currentTabReadIsFirstStatementInsideGuard() {
        // #88 re-verify L5/L7: prove the read is INSIDE the guard, not merely
        // after the keyword. Moving `set currentIdx` past `end if` (still in the
        // loop but outside the guard) reopens the -1728 crash — this must fail then.
        // #379: two reading branches, one for a window read by position (its
        // id was `missing value`) and one for a window read by id; each reads
        // the current tab inside its `tabCount > 0` guard, after the name (#364).
        let s = SafariBridge.listAllWindowsScript
        let guards: [(String, String)] = [
            ("if tabCount > 0 and winID is missing value then", "window w"),
            ("else if tabCount > 0 then", "window id winID"),
        ]
        for (keyword, ref) in guards {
            guard let after = firstStatement(s, after: keyword) else {
                return XCTFail("script missing `\(keyword)` guard")
            }
            let lines = after.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty && !$0.hasPrefix("--") }
            XCTAssertEqual(Array(lines.prefix(5)),
                           ["set got to missing value", "repeat with reading from 1 to 3", "try", "set winName to name of \(ref)", "set currentIdx to index of current tab of \(ref)"],
                           "the current tab is read inside `\(keyword)` (#85)")
        }
        XCTAssertEqual(s.components(separatedBy: "current tab of window").count - 1, 4,
                       "no current-tab read outside the two guarded branches, each of which reads it before and after the titles (#364)")
    }

    // MARK: - #86 getWindowIDViaAX existence validation

    func testWindowExistenceValidation_doesNotReadCurrentTab() {
        XCTAssertFalse(
            SafariBridge.windowExistenceValidationScript(windowIndex: 3).contains("current tab"),
            "window existence must not be proven via `current tab` — 0-tab windows exist but have none (#86)")
    }

    func testWindowExistenceValidation_usesThrowingIdProbe() {
        // #88 re-verify L4: pin the throwing `id of window N` probe. A bare
        // `exists window N` fails OPEN (returns false, doesn't throw) unless
        // wrapped as `if not (exists ...) then error`, so don't accept it here.
        XCTAssertTrue(
            SafariBridge.windowExistenceValidationScript(windowIndex: 3).contains("id of window 3"),
            "existence must use the throwing `id of window N` probe, not a fail-open bare `exists` (#86)")
    }

    // MARK: - #87 js without a tab in front

    /// The page of another window is never used instead: `js` without a target names window 1 in every script,
    /// and does not go on after its error. The script has no check of its own for a window without a tab, as the
    /// removed templates had: AppleScript raises the error. That error is a stand-in here; Safari was not asked.
    func testJSWithoutATabInFrontFailsAndRunsNowhereElse() async throws {
        let empty = FakeEnumeration.Window.titledTabs(id: 101, profile: nil, urls: [])
        let other = FakeEnumeration.Window.titledTabs(id: 102, profile: nil, urls: ["https://other.example/"])
        for windows in [[empty, other], []] {
            let sent = Sent()
            do {
                try await DaemonRequestContext.$current.withValue(DaemonRequestContext(probe: { _ in .clear }, environment: [:])) {
                    try await DaemonRequestContext.$appleScriptRunner.withValue({ script in
                        sent.add(script)
                        if script == SafariBridge.listAllWindowsScript { return FakeEnumeration.sourceForm(windows) }
                        // Another window would answer: a command that went on there would succeed.
                        if windows.count > 1, script.contains("window 2") || script.contains("102") || script.contains("document 1") { return "the other page" }
                        throw SafariBrowserError.appleScriptFailed("execution error: Can\u{2019}t get document of window 1. (-1728)")
                    }) {
                        try await JSCommand.parse(["document.title"]).run()
                    }
                }
                XCTFail("js succeeded with \(windows.count) window(s)")
            } catch is SafariBrowserError {}
            let code = sent.all.filter { $0.contains("do JavaScript") }
            XCTAssertFalse(code.isEmpty)
            for script in code {
                XCTAssertTrue(script.contains("in document of window 1"), script)
                XCTAssertFalse(script.contains("document 1") || script.contains("window 2") || script.contains("102"), script)
            }
        }
    }

    /// #484: the error says what is missing and what to do. Safari is asked only after it could not find the page.
    // spectra-scenario: document-targeting / No tab in front / what the error says
    func testWithoutATabInFrontTheErrorSaysWhatIsMissing() async throws {
        let raw = "execution error: Can\u{2019}t get document of window 1. (-1728)"
        let cases: [(answer: String?, error: String, says: [String])] = [
            ("0", raw, ["Safari has no window", "`safari-browser open <url>`"]),
            ("1 0", raw, ["front window has no tab", "`safari-browser open <url>`", "`safari-browser documents --json`", "--url", "--window-id with --tab-in-window"]),
            ("1 2", raw, [raw]), (nil, raw, [raw]), ("nonsense", raw, [raw]),
            ("0", "execution error: Not authorized to send Apple events to Safari. (-1743)", ["(-1743)"]),
        ]
        for (answer, error, says) in cases {
            // One of each command that reads or acts on the page by itself. Not `screenshot`: it does not go through
            // the stand-in, and would capture the Safari window of whoever runs the tests.
            for command in [["js", "1"], ["js", "--large", "1"], ["get", "url"], ["get", "title"], ["get", "text"], ["get", "source"], ["click", "a"],
                            ["fill", "a", "b"], ["press", "Enter"], ["scroll", "down"], ["find", "text", "a", "click"], ["is", "exists", "a"], ["snapshot"],
                            ["reload"], ["back"], ["forward"], ["wait", "--js", "1"], ["storage", "local", "get", "k"], ["cookies", "get"], ["set", "media", "dark"]] {
                let sent = Sent()
                var thrown: Error?
                do {
                    try await DaemonRequestContext.$current.withValue(DaemonRequestContext(probe: { _ in .clear }, environment: [:])) {
                        try await DaemonRequestContext.$appleScriptRunner.withValue({ script in
                            sent.add(script)
                            if script == SafariBridge.frontTabCountScript {
                                guard let answer else { throw SafariBrowserError.processTimedOut(command: "osascript", seconds: 2) }
                                return answer
                            }
                            throw SafariBrowserError.appleScriptFailed(error)
                        }) {
                            var parsed = try SafariBrowser.parseAsRoot(command)
                            if var parsed = parsed as? AsyncParsableCommand { try await parsed.run() } else { try parsed.run() }
                        }
                    }
                } catch { thrown = error }
                let text = try XCTUnwrap(thrown, "\(command)").localizedDescription
                for words in says { XCTAssertTrue(text.contains(words), "\(command), \(answer ?? "no answer"): \(text)") }
                XCTAssertEqual(says == [raw], text.contains("-1728"), text)
                XCTAssertFalse(sent.all.contains(SafariBridge.listAllWindowsScript), "no tab of another window is read or listed")
                for other in ["document 1", "window 2", "every window", "window id [0-9]"] {
                    XCTAssertFalse(sent.all.contains { $0.range(of: other, options: .regularExpression) != nil }, "\(command): \(other)")
                }
                let asked = sent.all.filter { $0 == SafariBridge.frontTabCountScript }.count
                if error != raw { XCTAssertEqual(asked, 0, "\(command)") }
                else if says == [raw] { XCTAssertGreaterThan(asked, 0, "\(command)") }
                else { XCTAssertEqual(asked, 1, "\(command): once it is known that nothing is there, nothing is asked again") }
            }
        }
    }

    /// What Safari is asked: the answers above are written by the test, so the question is held here.
    func testTheQuestionCountsTheTabsOfTheFrontWindow() {
        let lines = SafariBridge.frontTabCountScript.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        XCTAssertEqual(lines, ["tell application \"Safari\"", "if (count of windows) is 0 then return \"0\"",
                               "return \"1 \" & (count of tabs of window 1)", "end tell"])
    }

    /// `pdf` and the file dialog of `upload` work on the front window by its position. They look before they announce
    /// or do anything. The export has 50 ms and each answer takes 100, so that it could not go on to the keyboard without the look.
    // spectra-scenario: document-targeting / No tab in front / the two that drive a dialog
    func testPdfAndTheUploadDialogLookBeforeTheyStart() async throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("no-tab-\(UUID().uuidString).txt")
        try Data("x".utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        for (answer, says) in [("0", "Safari has no window"), ("1 0", "front window has no tab")] {
            for command in ["pdf", "upload"] {
                let sent = Sent()
                var thrown: Error?
                do {
                    try await DaemonRequestContext.$appleScriptRunner.withValue({ script in
                        sent.add(script)
                        try await Task.sleep(for: .milliseconds(100))
                        if script == SafariBridge.frontTabCountScript { return answer }
                        throw SafariBrowserError.appleScriptFailed("execution error: x (-1728)")
                    }) {
                        if command == "pdf" { try await PdfCommand.parse(["--allow-hid", "x.pdf"]).exportNative(to: file.path, deadline: .init(timeout: 0.05)) }
                        else { try await UploadCommand.parse(["--native", "input", file.path]).run() }
                    }
                } catch { thrown = error }
                XCTAssertTrue(thrown?.localizedDescription.contains(says) == true, "\(command): \(String(describing: thrown))")
                XCTAssertEqual(sent.all, [SafariBridge.frontTabCountScript], command)
            }
        }
    }

    /// The front window says nothing about a target that was named: the two go on to look for it.
    // spectra-scenario: document-targeting / No tab in front / a target that is named
    func testPdfAndTheUploadDialogDoNotLookInFrontForANamedTarget() async throws {
        for command in ["pdf", "upload"] {
            for target in [["--url", "nowhere"], ["--url", "nowhere", "--profile", "Work"], ["--profile", "Play"]] {
                let (sent, thrown) = try await dialogCommand(command, target) { script in
                    if script == SafariBridge.frontTabCountScript { return "1 0" }
                    if script == SafariBridge.listAllWindowsScript { return FakeEnumeration.sourceForm([.titledTabs(id: 7, profile: "Work", urls: ["https://w.example/"])]) }
                    throw SafariBrowserError.appleScriptFailed("execution error: x (-1728)")
                }
                XCTAssertFalse(sent.isEmpty, command)
                XCTAssertFalse(sent.contains(SafariBridge.frontTabCountScript), "\(command) \(target)")
                guard case SafariBrowserError.documentNotFound? = thrown as? SafariBrowserError else { XCTFail("\(command): \(String(describing: thrown))"); continue }
            }
        }
    }

    /// No answer to the question, and then no page: the error is the one of the page in front, without anybody's tabs.
    // spectra-scenario: document-targeting / No tab in front / the file dialog without an answer
    func testTheUploadDialogListsNoTabsWhenTheQuestionHasNoAnswer() async throws {
        let (sent, thrown) = try await dialogCommand("upload", []) { script in
            if script == SafariBridge.frontTabCountScript { throw SafariBrowserError.processTimedOut(command: "osascript", seconds: 2) }
            if script == SafariBridge.listAllWindowsScript { return FakeEnumeration.sourceForm([.titledTabs(id: 7, profile: "Work", urls: ["https://w.example/"])]) }
            throw SafariBrowserError.appleScriptFailed("execution error: x (-1728)")
        }
        XCTAssertTrue(thrown?.localizedDescription.contains("(-1728)") == true, String(describing: thrown))
        XCTAssertFalse(sent.contains(SafariBridge.listAllWindowsScript))
    }

    /// The page that is asked for before the dialog, and the one that the click is for. A window that was named is looked
    /// at itself, and not the one in front.
    // spectra-scenario: document-targeting / No tab in front / which page the file dialog is for
    func testTheUploadDialogIsForThePageInFrontOnlyWithoutATarget() async throws {
        let first = SafariBridge.ResolvedWindowTarget(windowIndex: 1, tabIndexInWindow: nil, windowID: 7)
        guard case .frontWindow = SafariBridge.clickTarget(for: first, named: .frontWindow, profile: nil) else { return XCTFail("the front window") }
        guard case .windowIndex(1) = SafariBridge.clickTarget(for: first, named: .windowIndex(1), profile: nil) else { return XCTFail("window 1") }
        // Window 1 has a page, window 99 is not there: it stops before it says that it uses the clipboard.
        let err = JSCommandRoundTripTests.FDCapture(STDERR_FILENO); err.start()
        let ran = try? await dialogCommand("upload", ["--window", "99"]) { script in
            if script == SafariBridge.listAllWindowsScript { return FakeEnumeration.sourceForm([.titledTabs(id: 7, profile: "Work", urls: ["https://w.example/"])]) }
            if script.contains("window 99") || script.contains("System Events") { throw SafariBrowserError.appleScriptFailed("execution error: x (-1719)") }
            return "https://w.example/"
        }
        let said = err.stop(), (sent, thrown) = try XCTUnwrap(ran)
        guard case SafariBrowserError.documentNotFound? = thrown as? SafariBrowserError else { return XCTFail(String(describing: thrown)) }
        XCTAssertFalse(said.contains(UploadCommand.nativeInterferenceWarning), said)
        XCTAssertFalse(sent.contains { $0.contains("System Events") || $0.contains("do JavaScript") }, "\(sent)")
        // The window goes away between the look and the worker. The error is about that window, and lists no page of another.
        for (target, names) in [([], "window id 7"), (["--window", "1"], "window 1 (window id 7 at command start)")] {
            let (sent, thrown) = try await dialogCommand("upload", target, dialog: { throw SafariBrowserError.appleScriptFailed("execution error: SB_WINDOW_GONE (9002)") }) { script in
                if script == SafariBridge.frontTabCountScript { throw SafariBrowserError.processTimedOut(command: "osascript", seconds: 2) }
                if script == SafariBridge.listAllWindowsScript { return FakeEnumeration.sourceForm([.titledTabs(id: 8, profile: "Work", urls: ["https://w.example/"])]) }
                return script.contains("get id of window") ? "7" : script.contains("set _id to") ? "7\u{1D}1" : script.contains("get index of window id") ? "1" : "https://w.example/"
            }
            let dialogs = sent.indices.filter { sent[$0].contains("System Events") }
            XCTAssertEqual(dialogs.count, 1, "\(target): \(sent)")
            guard case SafariBrowserError.documentNotFound(let pattern, let listed)? = thrown as? SafariBrowserError else { XCTFail("\(target): \(String(describing: thrown))"); continue }
            XCTAssertEqual(pattern, names, "\(target)")
            XCTAssertFalse(listed.contains { $0.contains("w.example") }, "\(target): \(listed)")
        }
    }

    /// The window has an id, so its page is asked for by that. The question has 2 seconds.
    // spectra-scenario: document-targeting / No tab in front / a window that has an id
    func testAWindowWithAnIDAndWithoutATabIsAskedAboutWithinTwoSeconds() async throws {
        let sent = Sent()
        do {
            _ = try await DaemonRequestContext.$current.withValue(DaemonRequestContext(probe: { _ in .clear }, environment: [:])) {
                try await DaemonRequestContext.$appleScriptRunner.withValue({ script in
                    sent.add(script)
                    if script == SafariBridge.frontTabCountScript {
                        XCTAssertEqual(SafariBridge.scriptTimeLimit, 2)
                        return "1 0"
                    }
                    if script.contains("get id of window 1") { return "71" }
                    throw SafariBrowserError.appleScriptFailed("execution error: x (-1728)")
                }) { try await SafariBridge.getCurrentURL(target: .frontWindow) }
            }
            XCTFail("there is no page")
        } catch {
            guard case SafariBrowserError.noTabInFront(windowIsOpen: true) = error else { return XCTFail("\(error)") }
        }
        XCTAssertTrue(sent.all.contains { $0.contains("window id 71") }, "\(sent.all)")
        XCTAssertTrue(sent.all.contains(SafariBridge.frontTabCountScript))
    }

    /// Runs one of the two that drive a dialog. Neither gets to the dialog: every answer for a page is an error. If one
    /// did, its script would be in `sent` and nothing would happen on the Mac (#544).
    private func dialogCommand(_ command: String, _ target: [String], dialog: @escaping @Sendable () throws -> Void = {}, answer: @escaping @Sendable (String) throws -> String) async throws -> (sent: [String], thrown: Error?) {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("no-tab-\(UUID().uuidString).txt")
        try Data("x".utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        let sent = Sent()
        do {
            try await DaemonRequestContext.$current.withValue(DaemonRequestContext(probe: { _ in .clear }, environment: [:])) {
                try await DaemonRequestContext.$appleScriptRunner.withValue({ script in sent.add(script); return try answer(script) }) {
                    try await SafariBridge.$systemEventsAnswer.withValue({}) {
                        try await SafariBridge.$fileDialogStandIn.withValue({ script in sent.add(script); return "" }) {
                            if command == "pdf" { try await PdfCommand.parse(["--allow-hid", "x.pdf"] + target).exportNative(to: file.path, deadline: .init(timeout: 5)) }
                            else {
                                try await UploadCommand.$fileDialog.withValue(NativeUploadRun.dialog { sent.add($0.makeScript()); try dialog() }) {
                                    try await UploadCommand.parse(["--native", "input", file.path] + target).run()
                                }
                            }
                        }
                    }
                }
            }
            return (sent.all, nil)
        } catch { return (sent.all, error) }
    }

    /// Where there is a tab, the two get to the dialog: what drives it is run once, as it is written (#570).
    func testTheTwoCommandsRunTheScriptOfTheFileDialog() async throws {
        for command in ["pdf", "upload"] {
            let safari = ExecSharedTargetTests.Fake()
            let ran = try await dialogCommand(command, ["--url", "w1.example/1"]) { script in
                let reply = try safari.respond(script)
                return script.contains("do JavaScript") ? "OK" : script.contains("index of window id") ? "1" : reply
            }
            // The stand-in answers nothing, so `pdf` stops there and looks for no panel.
            if command == "pdf" { XCTAssertTrue(ran.thrown?.localizedDescription.contains("did not say which window") == true, String(describing: ran.thrown)) }
            else { XCTAssertNil(ran.thrown, String(describing: ran.thrown)) }
            let dialog = ran.sent.filter { $0.contains(command == "pdf" ? "set pdfWindowID to" : "System Events") }
            XCTAssertEqual(dialog.count, 1, "\(command): \(ran.sent.map { $0.prefix(80) })")
            XCTAssertEqual(dialog.first?.contains("no-tab-"), command == "upload", "the path of the file is in the script of `upload` alone")
        }
    }

    /// The same with a marker when the window in front has no tab: nothing is marked, and it is asked once what is there.
    // spectra-scenario: document-targeting / No tab in front / a click with a marker
    func testAClickWithAMarkerAsksOnceWhatIsInFront() async throws {
        for (mode, answer, says) in [("--mark-tab", "1 0", "front window has no tab"), ("--mark-tab-persist", "1 0", "front window has no tab"), ("--mark-tab", "0", "Safari has no window")] {
            let sent = Sent()
            var thrown: Error?
            let context = DaemonRequestContext(probe: { _ in .clear }, environment: [:])
            do {
                try await DaemonRequestContext.$current.withValue(context) {
                    try await DaemonRequestContext.$appleScriptRunner.withValue({ script in
                        sent.add(script)
                        if script == SafariBridge.frontTabCountScript { return answer }
                        throw SafariBrowserError.appleScriptFailed("execution error: x (-1728)")
                    }) { try await ClickCommand.parse(["a", mode]).run() }
                }
            } catch { thrown = error }
            XCTAssertTrue(thrown?.localizedDescription.contains(says) == true, String(describing: thrown))
            XCTAssertEqual(sent.all.filter { $0 == SafariBridge.frontTabCountScript }.count, 1, mode)
            XCTAssertEqual(sent.all.last, SafariBridge.frontTabCountScript, "nothing is asked once it is known: \(sent.all.suffix(3))")
            XCTAssertFalse(sent.all.contains { $0.contains("document.title") || $0.contains(".click(") }, mode)
            XCTAssertEqual(context.diagnostics.filter { $0.contains("mark-tab") }, [], mode)
        }
    }

    /// `open --replace-tab` sets the page of a window without a tab; what Safari answers to a `set` of nothing is -10006.
    /// With `--profile` the window is one of that profile, and the front one says nothing about it.
    func testASetThatFindsNoPageIsExplainedAndAProfileIsNot() async throws {
        for (command, code, says) in [(["open", "https://a.example/", "--replace-tab"], -10006, "front window has no tab"),
                                      (["get", "url", "--profile", "Work"], -1728, "-1728")] {
            var thrown: Error?
            do {
                try await DaemonRequestContext.$appleScriptRunner.withValue({ script in
                    if script == SafariBridge.frontTabCountScript { return "1 0" }
                    if script.contains("set windowCount to count of windows") { return FakeEnumeration.sourceForm([.titledTabs(id: nil, profile: "Work", urls: ["https://w.example/"])]) }
                    throw SafariBrowserError.appleScriptFailed("execution error: x (\(code))")
                }) {
                    var parsed = try SafariBrowser.parseAsRoot(command)
                    if var parsed = parsed as? AsyncParsableCommand { try await parsed.run() } else { try parsed.run() }
                }
            } catch { thrown = error }
            XCTAssertTrue(thrown?.localizedDescription.contains(says) == true, "\(command): \(String(describing: thrown))")
        }
    }

    private final class Sent: @unchecked Sendable {
        private let lock = NSLock()
        private var scripts: [String] = []
        func add(_ script: String) { lock.withLock { scripts.append(script) } }
        var all: [String] { lock.withLock { scripts } }
    }

    // MARK: - Parser behavior

    func testParseWindowEnumeration_emptyListYieldsNoWindows() throws {
        // Safari with no windows returns `{}` — a 0-tab window emits a tab-less
        // shell record (see the density tests below). #355: an empty *text* is
        // not "no windows" any more; `WindowEnumerationDecoderTests` pins that.
        XCTAssertEqual(try SafariBridge.decodeWindowEnumeration("{}"), [])
    }

    // MARK: - Enumeration density (#88 re-verify findings 1 / 3 / 9)

    func testListAllWindowsScript_emitsShellRecordForZeroTabWindow() {
        // Dropping 0-tab windows entirely made the enumeration sparse, which
        // silently shifted every positional lookup after the hole. The guard
        // must have an else branch that still emits the window's slot.
        let s = SafariBridge.listAllWindowsScript
        let all = s.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        guard let shell = all.firstIndex(of: "set end of output to {w, winID, winName, 0, {}, {}}") else {
            return XCTFail("0-tab windows must emit a tab-less shell record (current tab 0, empty lists), not be skipped")
        }
        guard let guardStart = all.firstIndex(of: "if tabCount > 0 and winID is missing value then"),
              let idBranch = all.firstIndex(of: "else if tabCount > 0 then") else {
            return XCTFail("script missing the `if tabCount > 0` reading branches")
        }
        // The shell record only runs for 0-tab windows if it sits on the
        // `else` that ends the `if tabCount > 0 … else if tabCount > 0` chain.
        // #379: that `else` is the first bare `else` after the window-id
        // branch at the chain's own indentation; the shell branch's name read
        // has an inner `else` of its own, which must not be taken for it.
        let indent = { (line: Int) in s.components(separatedBy: "\n")[line].prefix { $0 == " " }.count }
        guard guardStart < idBranch, idBranch < shell,
              let chainElse = all[idBranch..<shell].indices.first(where: {
                  all[$0] == "else" && indent($0) == indent(idBranch)
              }) else {
            return XCTFail("shell record is not on the `if tabCount > 0` else path — it would run for every window")
        }
        XCTAssertFalse(
            all[chainElse..<shell].contains { $0.contains("current tab") },
            "the shell-record branch must stay free of `current tab` — that read is what raises -1728")
    }

    func testListAllWindowsScript_shellAndTabRecordsShareTheirShape() {
        // The script↔decoder contract, pinned structurally. Hand-written
        // fixtures elsewhere cannot catch a change to the script's own
        // emission: dropping the window id, or shifting the name into another
        // slot, would silently strip the window's profile and window id —
        // putting the window back outside `--profile` candidate lists and
        // reopening the sparsity hole (#88 verify r2). #355: the record is an
        // AppleScript list of six elements, and `decodeWindowEnumeration`
        // rejects any other count.
        let s = SafariBridge.listAllWindowsScript
        let emissions = s
            .components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { $0.hasPrefix("set end of output to {w,") }
        // #379: window record by id, window record by position (id `missing
        // value`), shell record.
        XCTAssertEqual(emissions.count, 3,
                       "expected exactly three emission sites (two window records + shell record), got \(emissions.count)")
        let elementCounts = emissions.map { emission -> Int in
            guard let open = emission.firstIndex(of: "{"), emission.hasSuffix("}") else { return -1 }
            // Count top-level commas of the record literal (`{}` items hold none).
            return emission[emission.index(after: open)..<emission.index(before: emission.endIndex)]
                .filter { $0 == "," }.count + 1
        }
        XCTAssertEqual(elementCounts, [6, 6, 6],
                       "all records must carry the same six elements — a shifted element silently drops profile / window id: \(emissions)")
        for emission in emissions {
            XCTAssertTrue(emission.hasPrefix("set end of output to {w, winID, winName, "),
                          "window number, id and name come first in every record: \(emission)")
        }
    }

    func testParseWindowEnumeration_rejectsMalformedZeroTabRecord() {
        // A truncated / corrupt shell record must NOT register a window —
        // conjuring a phantom candidate shifts every positional lookup after it
        // (Codex r2 finding 1). #355: it fails the enumeration instead of being
        // dropped, so no positional lookup runs on the list at all.
        let raw = #"{{1, 11, "", 1, {"https://a/"}, {""}}, {2, 0, 0, {}}, {3, 33, "", 1, {"https://c/"}, {""}}}"#
        XCTAssertThrowsError(try SafariBridge.decodeWindowEnumeration(raw))
    }

    func testPickNativeTarget_otherTargetKindsUnaffectedByTablessWindow() {
        // Density restored for ordinals must not disturb the target kinds that
        // address tabs directly (Codex r2 finding 2).
        let windows = [
            SafariBridge.WindowInfo(windowIndex: 1, currentTabIndex: 1, tabs: [],
                                    profile: nil, windowID: 11),
            SafariBridge.WindowInfo(windowIndex: 2, currentTabIndex: 1, tabs: [
                SafariBridge.TabInWindow(tabIndex: 1, url: "https://w2a/", title: "", isCurrent: true),
            ], profile: nil, windowID: 22),
        ]

        // .documentIndex counts real tabs only — the tab-less window consumes
        // no document ordinal.
        let doc1 = try? SafariBridge.pickNativeTarget(.documentIndex(1), in: windows)
        XCTAssertEqual(doc1?.windowIndex, 2, "document 1 must be window 2's only tab")

        // .urlMatch scans tabs, so the shell contributes no candidate.
        let byURL = try? SafariBridge.pickNativeTarget(
.urlMatch(.contains("w2a")), in: windows)
        XCTAssertEqual(byURL?.windowIndex, 2)

        // .frontWindow keeps naming the first window even when it has no tabs.
        // Silently skipping ahead to the first *non-empty* window would be a
        // wrong-target resolution dressed up as convenience.
        let front = try? SafariBridge.pickNativeTarget(.frontWindow, in: windows)
        XCTAssertEqual(front?.windowIndex, 1,
                       ".frontWindow must not skip past a tab-less first window")
    }

    func testParseWindowEnumeration_shellRecordYieldsTablessWindow() throws {
        let raw = FakeEnumeration.sourceForm([
            .init(id: 11, name: "", tabs: [(url: "https://a/", title: "")]),
            .init(id: 22, name: "個人 — (untitled)", tabs: []),
            .init(id: 33, name: "", tabs: [(url: "https://c/", title: "")]),
        ])
        let windows = try SafariBridge.decodeWindowEnumeration(raw)

        XCTAssertEqual(windows.map(\.windowIndex), [1, 2, 3],
                       "the 0-tab window must keep its slot so indices stay dense")
        XCTAssertTrue(windows[1].tabs.isEmpty,
                      "a shell record must not synthesise a phantom tab")
        XCTAssertEqual(windows[1].windowID, 22,
                       "window identity must survive on a tab-less window (#79 interop)")
        XCTAssertEqual(windows[1].profile, "個人",
                       "profile is parsed from the window name, which a 0-tab window still has")
    }

    func testPickNativeTarget_windowTabResolvesByPositionAcrossZeroTabHole() throws {
        // The regression this whole fix exists for: with the 0-tab window
        // present, `--window 3 --tab-in-window 2` must land on Safari window 3
        // — before the density fix it silently resolved to window 4.
        let windows = [
            SafariBridge.WindowInfo(windowIndex: 1, currentTabIndex: 1, tabs: [
                SafariBridge.TabInWindow(tabIndex: 1, url: "https://w1a/", title: "", isCurrent: true),
            ], profile: nil, windowID: 11),
            SafariBridge.WindowInfo(windowIndex: 2, currentTabIndex: 1, tabs: [],
                                    profile: nil, windowID: 22),
            SafariBridge.WindowInfo(windowIndex: 3, currentTabIndex: 1, tabs: [
                SafariBridge.TabInWindow(tabIndex: 1, url: "https://w3a/", title: "", isCurrent: true),
                SafariBridge.TabInWindow(tabIndex: 2, url: "https://w3b/", title: "", isCurrent: false),
            ], profile: nil, windowID: 33),
        ]

        let resolved = try SafariBridge.pickNativeTarget(.windowTab(window: 3, tabInWindow: 2), in: windows)
        XCTAssertEqual(resolved.windowIndex, 3,
                       "must resolve to Safari window 3, not shift past the 0-tab hole")
        XCTAssertEqual(resolved.tabIndexInWindow, 2)

        let byIndex = try SafariBridge.pickNativeTarget(.windowIndex(3), in: windows)
        XCTAssertEqual(byIndex.windowIndex, 3, "--window N must agree with --window N --tab-in-window M")
    }

    func testPickNativeTarget_zeroTabWindowTargetFailsHonestly() {
        // Targeting the 0-tab window itself must say "0 tabs", not claim the
        // window is missing (the old failure mode #86 set out to kill).
        let windows = [
            SafariBridge.WindowInfo(windowIndex: 1, currentTabIndex: 1, tabs: [
                SafariBridge.TabInWindow(tabIndex: 1, url: "https://w1a/", title: "", isCurrent: true),
            ], profile: nil, windowID: 11),
            SafariBridge.WindowInfo(windowIndex: 2, currentTabIndex: 1, tabs: [],
                                    profile: nil, windowID: 22),
        ]
        XCTAssertThrowsError(try SafariBridge.pickNativeTarget(.windowTab(window: 2, tabInWindow: 1), in: windows)) { error in
            guard case SafariBrowserError.documentNotFound(let pattern, _) = error else {
                return XCTFail("expected documentNotFound, got \(error)")
            }
            XCTAssertTrue(pattern.contains("0 tab"),
                          "error must name the real cause (window has 0 tabs), got: \(pattern)")
        }
    }

    func testPickNativeTarget_outOfRangeErrorIsSelfConsistent() {
        // D1: the pattern quotes the ordinal the caller typed, so the available
        // list must be labelled the same way. Printing "window 3 not found"
        // above "window 3: https://…" is a contradiction the user cannot act on.
        let windows = [
            SafariBridge.WindowInfo(windowIndex: 1, currentTabIndex: 1, tabs: [
                SafariBridge.TabInWindow(tabIndex: 1, url: "https://w1a/", title: "", isCurrent: true),
            ], profile: "個人", windowID: 11),
            SafariBridge.WindowInfo(windowIndex: 3, currentTabIndex: 1, tabs: [
                SafariBridge.TabInWindow(tabIndex: 1, url: "https://w3a/", title: "", isCurrent: true),
            ], profile: "個人", windowID: 33),
        ]
        // Profile filtering is the case where ordinal and Safari index legitimately
        // diverge; the summary must disambiguate rather than mix the two.
        XCTAssertThrowsError(
            try SafariBridge.pickNativeTarget(.windowTab(window: 3, tabInWindow: 1), in: windows, profile: "個人")
        ) { error in
            guard case SafariBrowserError.documentNotFound(let pattern, let available) = error else {
                return XCTFail("expected documentNotFound, got \(error)")
            }
            XCTAssertTrue(pattern.contains("window 3"))
            XCTAssertFalse(
                available.contains(where: { $0.hasPrefix("window 3:") }),
                "must not list `window 3` as available while claiming window 3 is not found: \(available)")
            XCTAssertTrue(
                available.contains(where: { $0.contains("Safari window 3") }),
                "the Safari index must still be surfaced for actionability: \(available)")
        }
    }

    // MARK: - #93 closeCurrentTab 0-tab guard

    func testCloseCurrentTabScript_guardsZeroTabsBeforeClosing() {
        // A 0-tab window used to reach `close current tab of window N`, whose
        // -1728 was translated into "window N not found" — the window plainly
        // exists, and that false negative is the one #86 removed from the
        // existence probe. Guard the count first, and say what is actually
        // wrong.
        let s = SafariBridge.closeTabScript(windowReference: "window 3", tab: nil, guardClause: nil)
        guard let body = guardBody(s, after: "if (count of tabs of window 3) = 0 then") else {
            return XCTFail("tab-count guard missing, unclosed, or no longer `= 0`")
        }
        XCTAssertTrue(
            body.contains("error") && body.contains("no tabs"),
            "the 0-tab case must fail with its real cause, not a missing-window error")
        guard let tabGuard = s.range(of: "count of tabs of window 3"),
              let close = s.range(of: "close current tab") else {
            return XCTFail("script missing guard / close")
        }
        XCTAssertLessThan(tabGuard.lowerBound, close.lowerBound,
                          "the guard must precede the close, or it guards nothing")
    }

    func testCloseCurrentTabScript_zeroWindowsGuardComesFirst() {
        // With no windows at all, `count of tabs of front window` would itself
        // raise -1728 — the guard has to be reachable to be useful.
        let s = SafariBridge.closeTabScript(windowReference: "front window", tab: nil, guardClause: nil)
        guard let winGuard = s.range(of: "if (count of windows) = 0 then"),
              let tabGuard = s.range(of: "count of tabs of front window") else {
            return XCTFail("script missing windows / tab guards")
        }
        XCTAssertLessThan(winGuard.lowerBound, tabGuard.lowerBound,
                          "zero-windows guard must precede the tab-count guard")
    }
}
