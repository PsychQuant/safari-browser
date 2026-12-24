import ArgumentParser
import XCTest
@testable import SafariBrowser

/// #494, #350: what the person is looking at stays, unless a flag asks for something else: no command brings Safari or a
/// window forward, and no page is put in place of the one in the front window. A command that would then act on the
/// person's page because it names no tab is stopped.
final class ForegroundTests: XCTestCase, @unchecked Sendable {
    typealias Fake = WindowIDCommandTests.TwoProfileFake

    /// Answers the scripts that say where a new tab is, on top of the fake. The front window is 101, its tab 1 is shown.
    private func respond(_ fake: Fake) -> @Sendable (String) throws -> String {
        { script in
            let reply = try fake.respond(script)
            if script.contains("set _id to id of window 1") { return "101\u{1D}1" }
            guard script.contains("make new ") else { return reply }
            return script.contains("window id 202") ? "202,2\n" : "101,3\n"
        }
    }

    private struct Ran { var out = "", err = "", error: Error? }

    /// Runs one command after another with one file of notes, as processes of their own would.
    private func run(_ commands: [[String]], on fake: Fake = Fake(), at minutes: [Double] = [], file: String? = nil) async -> [Ran] {
        let notes = file ?? NSTemporaryDirectory() + "sb-notes-\(UUID().uuidString).json"
        defer { if file == nil { try? FileManager.default.removeItem(atPath: notes) } }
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
                                try await DaemonRequestContext.$appleScriptRunner.withValue(respond(fake)) {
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

    // spectra-scenario: non-interference / A page is opened behind what the person is looking at / a new window
    /// Safari puts a new window in front of its others. The one that was there goes back; Safari itself is not activated.
    func testANewWindowGoesBehindTheOneThatWasInFront() throws {
        let script = SafariBridge.openURLInNewWindowScript(Self.page, foreground: false)
        XCTAssertFalse(script.contains("activate"), script)
        let made = try XCTUnwrap(script.range(of: "make new document")), front = try XCTUnwrap(script.range(of: "set _front to id of front window"))
        let back = try XCTUnwrap(script.range(of: "set index of window id _front to 1"))
        XCTAssertTrue(front.lowerBound < made.lowerBound && made.lowerBound < back.lowerBound, script)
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
                $0.contains("set current tab of window id 202 to tab 2 of window id 202") && !$0.contains("activate") && !$0.contains("set index")
            }, "\(args): \(forward(fake))")
        }
    }

    // spectra-scenario: navigation / --foreground brings the page to the front / every way to open one
    func testTheFlagBringsThePageForward() async throws {
        for (args, _) in Self.quiet where args[0] != "close" && args != ["open", "https://own.example/1"] {
            let fake = Fake(), ran = await run([args + ["--foreground"]], on: fake)[0]
            XCTAssertNil(ran.error, "\(args): \(String(describing: ran.error))")
            // `open` of a page in the front window switches the tab there, as before; everything else activates Safari last.
            let expected = args == ["open", "https://own.example/2"] ? "set current tab" : "activate"
            XCTAssertEqual(forward(fake).filter { $0.contains(expected) }.count, 1, "\(args): \(forward(fake))")
        }
        XCTAssertTrue(SafariBridge.openURLInNewWindowScript(Self.page, foreground: true).contains("activate"))
        let fake = Fake()
        _ = await run([["tab", "focus", "--url", "work.example/1", "--foreground"]], on: fake)
        XCTAssertTrue(forward(fake).contains { $0.contains("set index of window id 202 to 1") && $0.contains("activate") }, "the tab is current already; the window is raised")
    }

    // spectra-scenario: navigation / Close tab / one behind the current tab
    func testATabBehindTheCurrentOneIsClosedWhereItIs() async throws {
        for (args, place) in [(["--url", "own.example/2"], "close tab 2 of window 1"), (["--url", "work.example/1"], "close current tab of window 2"), (["--window", "2"], "close current tab of window 2")] {
            let fake = Fake(), ran = await run([["close"] + args], on: fake)[0]
            XCTAssertNil(ran.error)
            let closing = fake.scripts.filter { $0.contains(" close ") }
            XCTAssertEqual(closing.count, 1, "\(args)")
            XCTAssertTrue(closing.allSatisfy { $0.contains(place + "\n") }, "\(args): \(closing)")
        }
    }

    /// The places in the source that can bring something forward. A new one has to be added here, with its reason.
    // spectra-scenario: non-interference / Only what a flag asks for can bring Safari forward / the places in the source
    func testNoOtherPlaceInTheSourceBringsAnythingForward() throws {
        let allowed: [String: Int] = [
            // focusTabScript 3, showScript 3, openURL without a window 1, new tab 4, new window 2, the tab switch of the
            // native commands 1, tab N 1, the file dialog 1
            "SafariBridge.swift": 16,
            "ProfileWindow.swift": 1, // `--new-window --profile --allow-hid`
            "UploadCommand.swift": 3, // `--native`: two, and the text of an error
            "PdfCommand.swift": 2, // `--allow-hid`
        ]
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Sources")
        var found: [String: Int] = [:]
        let word = try NSRegularExpression(pattern: #"(?<![.\w])activate(?![\w(])|set index of |set current tab |set frontmost|AXRaise"#)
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

    // MARK: a command that names no tab

    // spectra-scenario: non-interference / A command that names no tab after a page was opened behind / one that changes the page
    func testAChangeWithoutATargetIsStoppedAndSaysHowToNameTheTab() async throws {
        for next in [["click", "#go"], ["fill", "#q", "x"], ["js", "1"], ["reload"], ["close"], ["upload", "input", #filePath]] {
            for profile in [[], ["--profile", "個人"]] {
                let fake = Fake(), ran = await run([["open", Self.page] + profile, next + profile], on: fake)
                let error = ran[1].error?.localizedDescription ?? ""
                XCTAssertTrue(error.contains("--window-id 101 --tab-in-window 3") && error.contains("--window 1") && error.contains("Nothing was sent"), "\(next + profile): \(error)")
                XCTAssertFalse(fake.scripts.contains { $0.contains("do JavaScript") || $0.contains("close ") }, "\(next + profile)")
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
        let ran = await run([["open", Self.page], ["get", "url"]])
        XCTAssertNil(ran[1].error)
        XCTAssertEqual(ran[1].out, "https://own.example/1\n")
        XCTAssertTrue(ran[1].err.contains("reads the tab that is in front now") && ran[1].err.contains("--window-id 101 --tab-in-window 3"), ran[1].err)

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
                                                         (TabFocusCommand.self, "--foreground"), (UploadCommand.self, "--native")]
        for (command, flag) in commands {
            let help = command.helpMessage(columns: 200)
            let words = help[(help.range(of: flag + " ") ?? help.startIndex..<help.startIndex).lowerBound...].split(whereSeparator: \.isWhitespace).prefix(70).joined(separator: " ")
            XCTAssertTrue(words.contains("agent should ask the person"), "\(command): \(words)")
        }
    }

    // spectra-scenario: non-interference / A command that names no tab after a page was opened behind / when it does not count
    func testWhenACommandWithoutATargetGoesOn() async throws {
        let open = ["open", Self.page], reload = ["reload"]
        let cases: [(String, [[String]], [Double])] = [
            ("nothing was opened behind", [reload], []),
            ("the page that was opened is the one in front", [["open", "https://own.example/1"], reload], []),
            ("half an hour later", [open, reload], [0, 30]),
            ("the page was shown afterwards", [open, ["open", Self.page, "--foreground"], reload], []),
            ("a tab of the front window was chosen", [open, ["tab", "2"], reload], []),
            ("the tab was opened in another profile", [["open", Self.page, "--profile", "Work"], ["reload", "--profile", "個人"]], []),
        ]
        for (name, commands, minutes) in cases {
            let ran = await run(commands, at: minutes)
            XCTAssertFalse(ran.last?.error is BackgroundTabNotNamed, name)
        }
        let late = await run([open, reload], at: [0, 29.9])
        XCTAssertTrue(late[1].error is BackgroundTabNotNamed, "just before half an hour")
        let gone = Fake(windows: [(101, "個人", ["https://own.example/1"])])
        let closed = await run([open, reload], on: gone)
        XCTAssertFalse(closed[1].error is BackgroundTabNotNamed, "tab 3 is gone: the window has one tab")
    }

    /// Without a note no question goes to Safari, and the notes hold nothing about the page.
    func testTheNotesHoldOnlyWhereTheTabIs() async throws {
        let file = NSTemporaryDirectory() + "sb-notes-\(UUID().uuidString).json"
        defer { try? FileManager.default.removeItem(atPath: file) }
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
    func testTheStepsOfExecAreStoppedOneByOne() {
        for (cmd, args, changes) in [("click", ["#a"], true), ("js", ["1"], true), ("storage local set", ["a", "b"], true), ("storage local get", ["a"], false),
                                     ("get url", [], false), ("get text", [], false), ("press", ["Enter"], true), ("documents", [], false)] as [(String, [String], Bool)] {
            XCTAssertEqual(InProcessStepDispatcher.changesThePage(cmd: cmd, args: args), changes, cmd)
        }
    }

    // MARK: upload

    // spectra-scenario: file-upload / Upload without a flag goes through JavaScript / whatever permissions there are
    func testAnUploadWithoutAFlagOpensNoDialog() async throws {
        let fake = Fake()
        _ = await run([["upload", "input", #filePath, "--window-id", "202"]], on: fake)
        XCTAssertFalse(fake.scripts.isEmpty)
        XCTAssertFalse(fake.scripts.contains { $0.contains("System Events") || $0.contains("activate") || $0.contains("set index") }, "\(fake.scripts)")
    }
}
