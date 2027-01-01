import ArgumentParser
import XCTest
@testable import SafariBrowser

/// #287: with several windows, a command that names none of them does nothing.
final class WindowChoiceTests: XCTestCase {
    private static let one: [PinFakeSafari.Window] = [(4711, "Home", ["https://home.example/1"])]

    @discardableResult
    private func run(_ words: [String], windows: [PinFakeSafari.Window] = PinFakeSafari.threeWindows, preferred: String? = nil,
                     required: Bool = true) async throws -> (error: String?, fake: PinFakeSafari) {
        let fake = PinFakeSafari(windows: windows)
        var said: String?
        let setting = preferred.map { PreferredProfile.Setting.named(.init(name: $0, source: .environment)) } ?? .none
        try await PreferredProfile.$setting.withValue(setting) {
            var command = try SafariBrowser.parseAsRoot(words)
            do {
                try await WindowChoice.$isRequired.withValue(required) {
                    try await fake.drive { if var command = command as? AsyncParsableCommand { try await command.run() } else { try command.run() } }
                }
            } catch { said = (error as? ExitCode).map { "exit \($0.rawValue)" } ?? (error is ValidationError ? SafariBrowser.message(for: error) : error.localizedDescription) }
        }
        return (said, fake)
    }

    /// Only the two questions which windows there are.
    private static func askedOnlyForWindows(_ fake: PinFakeSafari) -> Bool {
        fake.scripts.count == 2 && fake.scripts[0] == WindowChoice.idsScript && PinFakeSafari.isEnumeration(fake.scripts[1])
    }

    /// Each public command with arguments that it accepts, and what it is with several windows open.
    private static let a = "#a", file = #filePath, png = NSTemporaryDirectory() + "sb287.png"
    private static let stopped: [[String]] = [
        ["back"], ["forward"], ["reload"], ["close"], ["click", a], ["dblclick", a], ["check", a], ["uncheck", a], ["drag", a, a], ["hover", a], ["focus", a],
        ["mouse", "move", "1", "2"], ["mouse", "down"], ["mouse", "up"], ["mouse", "wheel", "5"], ["press", "Enter"], ["fill", a, "x"], ["type", a, "x"], ["select", a, "x"],
        ["find", "text", "x", "click"], ["scroll", "down"], ["scrollintoview", a], ["highlight", a], ["set", "media", "dark"], ["js", "1"],
        ["wait", "--js", "1"], ["wait", "--for-url", "x"], ["upload", "input", file], ["cookies", "get"], ["cookies", "set", "k", "v"], ["cookies", "clear"],
        ["storage", "local", "get", "k"], ["storage", "local", "set", "k", "v"], ["storage", "local", "remove", "k"], ["storage", "local", "clear"],
        ["storage", "session", "get", "k"], ["storage", "session", "set", "k", "v"], ["storage", "session", "remove", "k"], ["storage", "session", "clear"],
        ["console"], ["errors"], ["get", "url"], ["get", "title"], ["get", "text"], ["get", "source"], ["get", "html", a], ["get", "value", a], ["get", "attr", a, "x"],
        ["get", "count", a], ["get", "box", a], ["is", "visible", a], ["is", "exists", a], ["is", "enabled", a], ["is", "checked", a], ["snapshot"], ["screenshot", png],
        ["pdf", "--allow-hid", png], ["save-image", "--element", a, png], ["tabs"], ["tab", "2"], ["tab", "new"], ["tab", "focus"], ["tab", "is-marked"], ["tab", "unmark"],
        ["open", "https://a.example/"], ["open", "https://home.example/1"], ["open", "https://a.example/", "--new-tab"], ["open", "https://a.example/", "--replace-tab"],
        ["open", "https://a.example/", "--foreground"], ["open", "https://a.example/", "--new-window"],
    ]
    /// Those that do not work on the window in front, or have no flag to name one. A closed list.
    private static let others: Set<String> = [
        "bookmarks", "cloud-tabs", "config", "daemon.logs", "daemon.start", "daemon.status", "daemon.stop", "dialog.dismiss", "dialog.list", "dialog.save-pdf", "documents", "downloads", "help",
        "history", "is.dialog", "pdf-cache.get", "pdf-cache.list", "save-pdf", "script.list", "script.save", "script.show", "settings.show", "setup",
        "exec", "script.run", // each step for itself
    ]

    // spectra-scenario: document-targeting / Several windows need a target / each command without a target
    func testEachCommandWithoutATargetIsStopped() async throws {
        // `screenshot` asks for its permission, and for a desktop that is not locked, before it looks for a window.
        let skip = "SAFARI_BROWSER_SKIP_SR_PREFLIGHT", before = ProcessInfo.processInfo.environment[skip]
        setenv(skip, "1", 1)
        defer { if let before { setenv(skip, before, 1) } else { unsetenv(skip) } }
        let hasDesktop = (try? GUISession.live.requireAvailable()) != nil
        for words in Self.stopped where hasDesktop || words[0] != "screenshot" {
            let (error, fake) = try await run(words)
            // The words of these two are on stderr.
            if words == ["tab", "is-marked"] || words == ["tab", "unmark"] { XCTAssertEqual(error, "exit 2", "\(words)"); XCTAssertTrue(Self.askedOnlyForWindows(fake)); continue }
            // Ends here: without the check, the next ones would act.
            guard Self.askedOnlyForWindows(fake) else { return XCTFail("\(words) \(fake.transcript)") }
            XCTAssertTrue(error?.contains("Safari has 3 windows, and this command does not say which one") == true, "\(words): \(error ?? "")")
        }
    }

    /// A new command has to be in one of the two lists.
    func testEveryCommandIsInOneOfTheLists() throws {
        let names = try String(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Fixtures/mcp-tool-names.txt"), encoding: .utf8).split(separator: "\n").map { $0.dropFirst("safari.".count) }
        for name in names {
            let words = name.split(separator: ".").map(String.init)
            let isStopped = Self.stopped.contains { Array($0.prefix(words.count)) == words }
            XCTAssertNotEqual(isStopped, Self.others.contains(String(name)), String(name))
        }
    }

    // spectra-scenario: document-targeting / Several windows need a target / a target, or one window
    // spectra-scenario: document-targeting / Default targeting with no flags
    // spectra-scenario: tab-management / List tabs of front window
    func testATargetOrOneWindowIsEnough() async throws {
        for flags in [["--window", "1"], ["--window-id", "5822"], ["--url", "work.example/b1"], ["--profile", "Work"], ["--document", "1"]] {
            let (error, fake) = try await run(["click", "#a"] + flags)
            XCTAssertNil(error, "\(flags)")
            XCTAssertFalse(fake.scripts.contains(WindowChoice.idsScript), "\(flags): not asked")
        }
        // The commands that work on a window ask for themselves.
        for words in [["tabs", "--window", "2"], ["tab", "1", "--window", "2"], ["tab", "new", "--window-id", "5822"], ["tabs", "--profile", "Work"]] {
            let (error, fake) = try await run(words)
            XCTAssertNil(error, "\(words)")
            XCTAssertFalse(fake.scripts.contains(WindowChoice.idsScript), "\(words): not asked")
        }
        let preferred = try await run(["click", "#a"], preferred: "Work")
        XCTAssertNil(preferred.error)
        XCTAssertTrue(preferred.fake.scripts.contains { $0.contains("window id 5822") }, preferred.fake.transcript)
        let single = try await run(["click", "#a"], windows: Self.one)
        XCTAssertNil(single.error)
        XCTAssertFalse(single.fake.scripts.contains(where: PinFakeSafari.isEnumeration), "one short question is all it costs")
        // A window without a tab, as that of the settings, is none to choose.
        let settings = try await run(["click", "#a"], windows: Self.one + [(9, "", [])])
        XCTAssertNil(settings.error)
        // Nor when it is in front.
        for (words, touched) in [(["tabs"], "window id 4711"), (["tab", "1"], "window id 4711"), (["tab", "new"], "window id 4711")] {
            let behind = try await run(words, windows: [(9, "", [])] + Self.one)
            XCTAssertNil(behind.error, "\(words)")
            XCTAssertTrue(behind.fake.scripts.last?.contains(touched) == true, "\(words) \(behind.fake.transcript)")
        }
        let any = try await run(["open", "https://a.example/", "--new-window", "--allow-unscoped-window"])
        XCTAssertNil(any.error)
        XCTAssertFalse(any.fake.scripts.isEmpty || any.fake.scripts.contains(WindowChoice.idsScript), any.fake.transcript)
        // Of one profile as well.
        let same = try await run(["get", "url"], windows: Self.one + [(5822, "Home", ["https://home.example/2"])])
        XCTAssertTrue(same.error?.contains("Safari has 2 windows") == true, same.error ?? "nil")
        let replace = try await run(["open", "https://a.example/", "--replace-tab"], windows: Self.one)
        XCTAssertNil(replace.error)
        XCTAssertEqual(replace.fake.scripts.filter { $0 == WindowChoice.idsScript }.count, 1, "asked once")
        let word = try await run(["tab", "banana"])
        XCTAssertEqual([word.error?.contains("Expected a tab number") == true, word.fake.scripts.isEmpty], [true, true])
        let list = try await run(["documents", "--json"])
        XCTAssertNil(list.error)
    }

    // spectra-scenario: document-targeting / Several windows need a target / the list of windows in the error
    func testTheErrorListsTheWindowsAndNothingOfTheirPages() async throws {
        let message = try await run(["get", "url"]).error ?? ""
        for part in ["--window-id 4711  (in front, profile \"Home\", 3 tabs)", "--window-id 6933  (profile \"Work\", 1 tab)", "--url", "--profile", "safari-browser config"] {
            XCTAssertTrue(message.contains(part), "\(part): \(message)")
        }
        let secret = try await run(["get", "url"], windows: [(1, "Home", ["https://x.test/PRIVATE-A"]), (2, "Work", ["https://y.test/PRIVATE-B"])]).error ?? ""
        for part in ["PRIVATE", "x.test", "y.test"] { XCTAssertFalse(secret.isEmpty || secret.contains(part), secret) }
        let many = WindowNotNamed(use: .page, windows: (1...15).map { .init(id: $0 == 2 ? nil : 100 + $0, index: $0, profile: nil, tabs: 2) }).message
        XCTAssertTrue(many.contains("  window 2, without an id  (2 tabs)") && many.contains("and 3 more") && !many.contains("113"), many)
    }

    // spectra-scenario: document-targeting / Several windows need a target / what the error advises
    func testTheErrorAdvisesWhatTheCommandTakes() async throws {
        for (words, has, lacks) in [(["tabs"], "Name one of them, or a profile", "--url"), (["tab", "2"], "Name one of them, or a profile", "--url"),
                                    (["open", "https://a.example/"], "Add --new-tab and the flag", "Name one of them"), (["open", "https://a.example/", "--new-tab"], "Add --new-tab", "--url"),
                                    (["open", "https://a.example/", "--new-window"], "--allow-unscoped-window", "Name one of them"), (["open", "https://a.example/", "--replace-tab"], "--url", "--new-tab")] {
            let text = try await run(words).error ?? ""
            XCTAssertTrue(text.contains(has) && !text.contains(lacks), "\(words): \(text)")
        }
    }

    // spectra-scenario: document-targeting / Several windows need a target / the number of windows changes
    func testARefusalIsNotTakenBackWhenAWindowCloses() async throws {
        for (ids, left, said) in [("ids:5822,4711,", Self.one, "it did not account for all of them"), ("ids:5822,4711,9,", Self.one + [(9, "", [])], "it did not account for all of them"),
                                    // Another window has opened in the place of the one that closed.
                                    ("ids:5822,4711,", Self.one + [(9, "", [])], "it did not account for all of them"), ("ids:4711,5822,", [], "it did not account for all of them"),
                                    ("", Self.one, "did not say which windows"), ("2", Self.one, "did not say which windows"), ("ids:missing value,", Self.one, "did not say which windows"), ("ids:4711,,", Self.one, "did not say which windows"), ("ids:0,", Self.one, "did not say which windows"), ("ids:4711,-1,", Self.one, "did not say which windows"),
                                    ("ids:4711,4711,", Self.one, "did not say which windows"), ("ids:4711,9223372036854775808,", Self.one, "did not say which windows"),
                                    // It is not known which of the two has no id now.
                                    ("ids:4711,9,", Self.one + [(0, "", [])], "it did not account for all of them"),
                                    ("ids:4711,9,", Self.one + [(9, "", []), (0, "", [])], "it did not account for all of them"),
                                    ("ids:4711,9,", Self.one + [(9, "", []), (-1, "", [])], "it did not account for all of them")] {
            let fake = PinFakeSafari(windows: left)
            let sent = Sent()
            do {
                try await WindowChoice.$isRequired.withValue(true) {
                    try await fake.drive {
                        try await DaemonRequestContext.$appleScriptRunner.withValue({
                            sent.add($0)
                            return $0 == WindowChoice.idsScript ? ids : try fake.respond($0)
                        }) {
                            var close = try CloseCommand.parse([])
                            try await close.run()
                        }
                    }
                }
                XCTFail("\(ids): the tab that is left was closed")
            } catch { XCTAssertTrue(error.localizedDescription.contains(said), "\(ids): \(error.localizedDescription)") }
            XCTAssertTrue(sent.all.allSatisfy { $0 == WindowChoice.idsScript || PinFakeSafari.isEnumeration($0) }, "\(sent.all)")
        }
    }

    /// The one window that there was is meant, also when another one is in front by then.
    func testTheOneWindowIsTheOneThatWasThere() async throws {
        for words in [["tabs"], ["tab", "1"]] {
            let fake = PinFakeSafari(windows: Self.one), sent = Sent()
            do {
                try await WindowChoice.$isRequired.withValue(true) {
                    try await fake.drive {
                        try await DaemonRequestContext.$appleScriptRunner.withValue({
                            sent.add($0)
                            return $0 == WindowChoice.idsScript ? "ids:77," : try fake.respond($0)
                        }) {
                            var command = try XCTUnwrap(try SafariBrowser.parseAsRoot(words) as? AsyncParsableCommand)
                            try await command.run()
                        }
                    }
                }
                XCTFail("\(words): the other window was taken")
            } catch { XCTAssertTrue(error.localizedDescription.contains("window id 77 (front window)"), "\(words): \(error.localizedDescription)") }
            XCTAssertFalse(sent.all.contains { $0.contains("window id 4711") }, "\(sent.all)")
        }
    }

    // spectra-scenario: document-targeting / Several windows need a target / open under a preferred profile
    func testOpenStaysInThePreferredProfile() async throws {
        for flags in [[], ["--foreground"], ["--new-tab"], ["--new-tab", "--foreground"]] {
            // The page is open already, in a window of another profile.
            let (error, fake) = try await run(["open", "https://home.example/1"] + flags, preferred: "Work")
            XCTAssertNil(error, "\(flags)")
            XCTAssertTrue(fake.scripts.contains { $0.contains("window id 5822") && $0.contains("make new tab") }, "\(flags) \(fake.transcript)")
            XCTAssertFalse(fake.scripts.contains { $0.contains("4711") || $0.contains("front window") || $0 == WindowChoice.idsScript }, "\(flags) \(fake.transcript)")
            let (none, untouched) = try await run(["open", "https://home.example/1"] + flags, preferred: "School")
            XCTAssertNotNil(none, "\(flags)")
            XCTAssertTrue(untouched.scripts.allSatisfy(PinFakeSafari.isEnumeration), "\(flags) \(untouched.transcript)")
        }
        XCTAssertThrowsError(try OpenCommand.parse(["https://a.example/", "--new-tab", "--new-window", "--allow-unscoped-window"]))
    }

    private final class Sent: @unchecked Sendable {
        private let lock = NSLock()
        private var scripts: [String] = []
        var all: [String] { lock.withLock { scripts } }
        func add(_ script: String) { lock.withLock { scripts.append(script) } }
    }

    // spectra-scenario: document-targeting / Several windows need a target / Safari does not answer
    func testWithoutAnAnswerNothingIsDone() async throws {
        for script in [WindowChoice.idsScript, "set windowCount to count of windows"] {
            let fake = PinFakeSafari()
            let sent = Sent()
            var said: (any Error)?
            do {
                try await WindowChoice.$isRequired.withValue(true) {
                    try await fake.drive {
                        try await DaemonRequestContext.$appleScriptRunner.withValue({
                            sent.add($0)
                            if $0.contains(script) { throw SafariBrowserError.processTimedOut(command: "osascript", seconds: 5) }
                            return try fake.respond($0)
                        }) {
                            var click = try ClickCommand.parse(["#a"])
                            try await click.run()
                        }
                    }
                }
            } catch { said = error }
            guard case SafariBrowserError.processTimedOut? = said as? SafariBrowserError else { return XCTFail("\(script): \(String(describing: said))") }
            XCTAssertTrue(sent.all.last?.contains(script) == true && sent.all.count <= 2, "nothing is sent after it: \(sent.all)")
        }
    }

    /// The person should not have to guess what Safari waits for.
    func testAnAnswerThatADialogHoldsBackNamesTheDialog() async throws {
        let context = DaemonRequestContext(probe: { _ in .present(.init(message: "確定離開？", buttons: ["好"])) }, environment: [:])
        var said: (any Error)?
        do {
            try await WindowChoice.$isRequired.withValue(true) {
                try await DaemonRequestContext.$current.withValue(context) {
                    try await DaemonRequestContext.$appleScriptRunner.withValue({ _ in throw SafariBrowserError.processTimedOut(command: "osascript", seconds: 5) }) {
                        var click = try ClickCommand.parse(["#a"])
                        try await click.run()
                    }
                }
            }
        } catch { said = error }
        XCTAssertTrue(said?.localizedDescription.contains("確定離開？") == true, "\(String(describing: said))")
    }

    /// Each command keeps to the profile that is set: no script names a window of another one, and none the front one.
    func testEachCommandKeepsToThePreferredProfile() async throws {
        let skip = "SAFARI_BROWSER_SKIP_SR_PREFLIGHT", before = ProcessInfo.processInfo.environment[skip]
        setenv(skip, "1", 1)
        defer { if let before { setenv(skip, before, 1) } else { unsetenv(skip) } }
        for words in Self.stopped where !["screenshot", "pdf"].contains(words[0]) && !words.contains("--new-window") {
            let (_, fake) = try await run(words, preferred: "Work")
            XCTAssertFalse(fake.scripts.contains(WindowChoice.idsScript), "\(words)")
            for script in fake.scripts where !PinFakeSafari.isEnumeration(script) {
                XCTAssertFalse(["window id 4711", "front window", "window 1 ", "window 1\n", "document 1"].contains(where: script.contains), "\(words): \(script)")
            }
        }
    }

    // spectra-scenario: document-targeting / Several windows need a target / the steps of a script
    func testAStepIsStoppedForItself() async throws {
        let steps = try ScriptInterpreter.parseScript(source: ##"[{"cmd": "click", "args": ["#a"], "onError": "continue"}, {"cmd": "click", "args": ["#a", "--window-id", "4711"]}, {"cmd": "documents"}]"##, maxSteps: 9)
        let fake = PinFakeSafari()
        let results = try await WindowChoice.$isRequired.withValue(true) {
            try await fake.drive { try await ScriptInterpreter(dispatcher: InProcessStepDispatcher()).runSteps(steps, target: try TargetOptions.parse([])) }
        }
        XCTAssertEqual(results.map(\.errorCode), ["windowNotNamed", nil, nil], "\(results)")
        let shared = try await WindowChoice.$isRequired.withValue(true) {
            try await PinFakeSafari().drive { try await ScriptInterpreter(dispatcher: InProcessStepDispatcher()).runSteps(steps, target: try TargetOptions.parse(["--profile", "Home"])) }
        }
        XCTAssertEqual(shared.map(\.errorCode), [nil, nil, nil], "\(shared)")
    }

    func testTestsOfOtherThingsAreNotStopped() async throws {
        XCTAssertFalse(WindowChoice.isRequired)
        XCTAssertTrue(WindowChoice.isRequired(inProcess: "safari-browser"), "the program does")
        let (error, _) = try await run(["click", "#a"], required: false)
        XCTAssertNil(error)
    }
}
