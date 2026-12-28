import ArgumentParser
import Foundation
import XCTest
@testable import SafariBrowser

/// #354: the commands that take the targeting flags read `--window N`'s id once at command start, and every
/// later AppleScript names `window id W` — even when another window is raised to position N mid-command.
final class WindowPinCommandTests: XCTestCase {

    /// `of window 2`, `window 2 tab 1`… — a window named by its position. `window id 5822` is not.
    private static let positional = try! NSRegularExpression(pattern: #"window (?!id )[0-9]"#)

    private func namesAPosition(_ script: String) -> Bool {
        Self.positional.firstMatch(in: script, range: NSRange(script.startIndex..., in: script)) != nil
    }

    /// Runs `args` with `--window 2` while the last window is raised to the front after the first script, and
    /// requires the command to finish: `expect` checks the error it returned (none, by default).
    @discardableResult
    private func runRaised<C: AsyncParsableCommand>(
        _ type: C.Type, _ args: [String], answer: String = "OK",
        expect: (Error?) -> Bool = { $0 == nil },
        file: StaticString = #filePath, line: UInt = #line
    ) async -> PinFakeSafari {
        let fake = PinFakeSafari()
        fake.raiseAfterScripts = 1
        fake.answer = answer
        let error = await fake.run(type, args)
        XCTAssertTrue(expect(error), "\(C.self) \(args): \(String(describing: error))\n\(fake.transcript)", file: file, line: line)
        XCTAssertTrue(fake.scripts.first.map(PinFakeSafari.isIndexAnchor) == true,
                      "the id is read first:\n\(fake.transcript)", file: file, line: line)
        let after = fake.scripts(afterFirst: PinFakeSafari.isIndexAnchor)
        XCTAssertFalse(after.isEmpty, "nothing after the pin:\n\(fake.transcript)", file: file, line: line)
        XCTAssertFalse(after.contains(where: namesAPosition), "a later script names a position:\n\(fake.transcript)",
                       file: file, line: line)
        XCTAssertTrue(after.contains { $0.contains("window id 5822") }, "window 2 was id 5822:\n\(fake.transcript)",
                      file: file, line: line)
        return fake
    }

    private static let snapshotJSON = #"{"refs":["@e1 button \"Go\""],"json":[]}"#

    // MARK: 2.1 the commands

    func testReadCommandsFollowTheWindowThatWasNNotThePosition() async {
        await runRaised(GetURL.self, ["--window", "2"])
        await runRaised(GetTitle.self, ["--window", "2"])
        await runRaised(GetText.self, ["#log", "--window", "2"])
        await runRaised(GetSource.self, ["--window", "2"])
        await runRaised(IsVisible.self, ["#a", "--window", "2"])
        await runRaised(SnapshotCommand.self, ["--window", "2"], answer: Self.snapshotJSON)
        await runRaised(SnapshotCommand.self, ["--page", "--window", "2"])
        await runRaised(StorageLocalGet.self, ["k", "--window", "2"])
        await runRaised(CookiesGet.self, ["--window", "2"])
        await runRaised(ConsoleCommand.self, ["--window", "2"])
        // The fake's title carries no marker: "unmarked" is exit 1, the answer this probe gives.
        await runRaised(TabIsMarkedCommand.self, ["--window", "2"], expect: { ($0 as? ExitCode)?.rawValue == 1 })
    }

    func testActionCommandsFollowTheWindowThatWasNNotThePosition() async {
        await runRaised(ClickCommand.self, ["#go", "--window", "2"])
        await runRaised(FillCommand.self, ["#q", "x", "--window", "2"])
        await runRaised(PressCommand.self, ["Enter", "--window", "2"])
        await runRaised(BackCommand.self, ["--window", "2"])
        await runRaised(ScrollCommand.self, ["down", "--window", "2"])
        await runRaised(StorageLocalSet.self, ["k", "v", "--window", "2"])
        await runRaised(TabUnmarkCommand.self, ["--window", "2"])
        await runRaised(SetMedia.self, ["dark", "--window", "2"])
    }

    func testATabOfAWindowNumberIsAddressedByIDAndTab() async {
        let fake = PinFakeSafari()
        fake.raiseAfterScripts = 1
        await fake.run(GetURL.self, ["--window", "1", "--tab-in-window", "2"])
        let after = fake.scripts(afterFirst: PinFakeSafari.isIndexAnchor)
        XCTAssertTrue(after.contains { $0.contains("tab 2 of window id 4711") }, fake.transcript)
        XCTAssertFalse(after.contains(where: namesAPosition), fake.transcript)
    }

    /// With `--profile` the id comes from one enumeration, which is the profile check for the whole command: the
    /// wrap, the click and the unwrap of `click --mark-tab` address that id and never count windows again. Before
    /// #354 each of those calls enumerated, and the window raised after the first one became the profile's
    /// window 1 for the later calls.
    func testWithAProfileEveryLaterStepNamesTheIDWithoutCountingAgain() async {
        let fake = PinFakeSafari()
        fake.raiseAfterScripts = 1
        let error = await fake.run(ClickCommand.self, ["#go", "--mark-tab", "--window", "1", "--profile", "Work"])
        XCTAssertNil(error, fake.transcript)
        XCTAssertTrue(fake.scripts.first.map(PinFakeSafari.isEnumeration) == true, fake.transcript)
        XCTAssertEqual(fake.scripts.filter(PinFakeSafari.isEnumeration).count, 1, fake.transcript)
        let targeted = fake.scripts.filter { !PinFakeSafari.isEnumeration($0) }
        XCTAssertGreaterThanOrEqual(targeted.count, 3, "title read, click, title read back:\n\(fake.transcript)")
        XCTAssertTrue(targeted.allSatisfy { $0.contains("window id 5822") || $0 == SafariBridge.windowAnchorScript(windowID: 5822) }, fake.transcript)
        XCTAssertFalse(targeted.contains(where: namesAPosition), fake.transcript)
    }

    /// The pin under `--profile` reads no dialog state; the command's own first step does (verify F31).
    func testThePinItselfDoesNotProbeForDialogs() async throws {
        let fake = PinFakeSafari()
        let options = try TargetOptions.parse(["--window", "1", "--profile", "Work"])
        _ = try await fake.drive { try await options.pinWindowAtStart(for: .reads) }
        XCTAssertEqual(fake.probes, 0)
    }

    /// The id cannot be read: the scripts are the positional ones they always were.
    func testAnUnreadableIDLeavesTheOldPositionalScripts() async {
        let fake = PinFakeSafari()
        let error = await fake.run(GetURL.self, ["--window", "9"])
        guard case SafariBrowserError.documentNotFound(let pattern, _)? = error else {
            return XCTFail("expected the old targeting miss, got \(String(describing: error))\n\(fake.transcript)")
        }
        XCTAssertEqual(pattern, "window 9")
        XCTAssertTrue(fake.scripts.contains { $0.contains("window 9") && !PinFakeSafari.isIndexAnchor($0) }, fake.transcript)
    }

    // MARK: 2.2 --mark-tab

    /// The id is read before the title is read and wrapped, so the wrap, the click and the unwrap all name it.
    func testClickMarkTabPinsBeforeTheWrap() async {
        let fake = await runRaised(ClickCommand.self, ["#go", "--mark-tab", "--window", "2"])
        let titleScripts = fake.scripts.filter { $0.contains("document.title") }
        XCTAssertFalse(titleScripts.isEmpty, "the marker read and wrote the title:\n\(fake.transcript)")
        XCTAssertTrue(titleScripts.allSatisfy { $0.contains("window id 5822") }, fake.transcript)
    }

    // MARK: 2.3 open

    func testOpenWithAWindowNumberReadsTheReferenceByIDAndActivatesLast() async {
        let fake = PinFakeSafari()
        fake.raiseAfterScripts = 1
        await fake.run(OpenCommand.self, ["https://example.com/b", "--window", "2", "--foreground"])
        let after = fake.scripts(afterFirst: PinFakeSafari.isIndexAnchor)
        guard let navigate = after.first(where: { $0.contains("window.location.href") }) else {
            return XCTFail("no navigation:\n\(fake.transcript)")
        }
        XCTAssertTrue(navigate.contains("get name of document of window id 5822"), navigate)
        let activate = navigate.range(of: "activate")
        let href = navigate.range(of: "window.location.href")
        XCTAssertNotNil(activate)
        if let activate, let href { XCTAssertGreaterThan(activate.lowerBound, href.lowerBound, "activate comes last:\n\(navigate)") }
        XCTAssertFalse(navigate.contains("make new document"), navigate)
        XCTAssertFalse(after.contains(where: namesAPosition), fake.transcript)
    }

    /// #377 item 7 — navigation, Scenario "Window number whose window closes before the navigation": the pinned
    /// window closes between the pin and the navigation. The command fails naming window 2 and its id, and neither
    /// the window now in position 2 nor a new document receives the URL.
    func testOpenWithAWindowNumberWhoseWindowClosesBeforeTheNavigationFailsClosed() async {
        let fake = PinFakeSafari()
        fake.closeAfterScripts = (1, 5822)
        let error = await fake.run(OpenCommand.self, ["https://example.com/b", "--window", "2"])
        guard case SafariBrowserError.documentNotFound(let pattern, _)? = error else {
            return XCTFail("expected a targeting miss, got \(String(describing: error))\n\(fake.transcript)")
        }
        XCTAssertEqual(pattern, "window 2 (window id 5822 at command start)")
        XCTAssertTrue(fake.scripts.contains(where: PinFakeSafari.isIndexAnchor), fake.transcript)
        let after = fake.scripts(afterFirst: PinFakeSafari.isIndexAnchor)
        XCTAssertFalse(after.isEmpty, "the navigation was attempted:\n\(fake.transcript)")
        XCTAssertFalse(after.contains(where: namesAPosition), "nothing after the pin names a position:\n\(fake.transcript)")
        XCTAssertFalse(after.contains { $0.contains("window id 6933") }, "the window now in position 2 is not addressed:\n\(fake.transcript)")
        // Nor does it fall back to another window: the front one, the first document, or another id.
        for other in ["front window", "document 1", "window id 4711"] {
            XCTAssertFalse(after.contains { $0.contains(other) }, "`\(other)` is addressed after the pin:\n\(fake.transcript)")
        }
        XCTAssertFalse(fake.scripts.contains { $0.contains("make new document") || $0.contains("make new tab") },
                       "no window or tab is created:\n\(fake.transcript)")
    }

    func testOpenWithAWindowNumberAndNoWindowStillMakesANewDocument() async {
        let fake = PinFakeSafari(windows: [])
        await fake.run(OpenCommand.self, ["https://example.com/b", "--window", "1"])
        XCTAssertTrue(fake.scripts.contains { $0.contains("make new document") }, fake.transcript)
    }

    func testOpenNewTabWithAWindowNumberKeepsItsOwnReadBeforeActivate() async {
        let fake = PinFakeSafari()
        await fake.run(OpenCommand.self, ["https://example.com/b", "--new-tab", "--window", "2", "--foreground"])
        XCTAssertFalse(fake.scripts.contains(where: PinFakeSafari.isIndexAnchor),
                       "--new-tab is not pinned at command start:\n\(fake.transcript)")
        XCTAssertTrue(fake.scripts.contains { $0.contains("id of window 2") && $0.contains("activate") }, fake.transcript)
    }

    // MARK: 2.4 upload --js

    // spectra-scenario: document-targeting / A window raised mid-command does not redirect later steps / upload without a flag while a window is raised
    func testUploadOnTheJavaScriptPathAddressesTheID() async throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("pin-\(UUID().uuidString).txt")
        try Data("hello".utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        for flag in [["--js"], []] {
            await runRaised(UploadCommand.self, flag + ["input[type=file]", file.path, "--window", "2"])
        }
    }

    // MARK: 3 exec

    private final class Recorder: StepDispatcher, @unchecked Sendable {
        private let lock = NSLock()
        private var calls: [[String]] = []
        var shared: [[String]] { lock.withLock { calls } }
        func dispatch(cmd: String, args: [String], sharedTargetArgs: [String]) async throws -> String {
            lock.withLock { calls.append(sharedTargetArgs) }
            return "x"
        }
    }

    /// The daemon route: the request carries `--window-id W`, read once before the script is sent.
    func testExecSendsTheDaemonTheWindowIDReadOnceBeforeRouting() async throws {
        let fake = PinFakeSafari()
        final class Box: @unchecked Sendable { var args: [String]? }
        let box = Box()
        try await fake.drive {
            try await ExecCommand.parse(["--window", "2"]).execute(
                source: ##"[{"cmd":"get url"},{"cmd":"js","args":["1"]}]"##, pacingEnabled: false, daemonOptedIn: true
            ) { command, steps in
                box.args = command.daemonEnvelope(steps: steps)["targetArgs"] as? [String]
                return "[]"
            }
        }
        XCTAssertEqual(box.args, ["--window-id", "5822", "--pinned-from-window", "2"])
        XCTAssertEqual(fake.scripts.count, 1, fake.transcript)
        XCTAssertTrue(fake.scripts.first.map(PinFakeSafari.isIndexAnchor) == true, fake.transcript)
    }

    /// The step-by-step route: every step gets the same `--window-id W`, and windows are counted once.
    func testExecGivesEveryLocalStepTheWindowIDReadOnce() async throws {
        let fake = PinFakeSafari()
        fake.raiseAfterScripts = 1
        let recorder = Recorder()
        try await fake.drive {
            try await ExecCommand.parse(["--window", "2", "--tab-in-window", "1"]).execute(
                source: ##"[{"cmd":"get url"},{"cmd":"get title"},{"cmd":"js","args":["1"]}]"##,
                pacingEnabled: false, daemonOptedIn: false, viaDaemon: { _, _ in XCTFail("not sent"); return nil },
                stepDispatcher: recorder)
        }
        XCTAssertEqual(recorder.shared.count, 3)
        for args in recorder.shared {
            XCTAssertEqual(args, ["--window-id", "5822", "--pinned-from-window", "2", "--tab-in-window", "1"])
        }
        XCTAssertEqual(fake.scripts.count, 1, "one read for the whole run:\n\(fake.transcript)")
    }

    /// `exec`'s own read failed. It says nothing: every step gets `--window N` to read again at its own start, and the
    /// daemon makes one more attempt, so a note from here could be untrue by then (#377 item 3).
    func testExecLeavesTheNoteToWhoeverReadsTheIdAgain() async throws {
        let source = ##"[{"cmd":"get url"}]"##
        let silent = SafariBrowserError.appleScriptFailed("execution error: Safari got an error: AppleEvent timed out. (-1712)")

        let local = PinFakeSafari()
        local.anchorError = silent
        let recorder = Recorder()
        var localNotes: [String] = []
        try await local.drive {
            try await ExecCommand.parse(["--window", "2"]).execute(
                source: source, pacingEnabled: false, daemonOptedIn: false,
                viaDaemon: { _, _ in XCTFail("not sent"); return nil },
                note: { localNotes.append($0) }, environment: [:], stepDispatcher: recorder)
        }
        XCTAssertEqual(localNotes, [])
        XCTAssertEqual(recorder.shared, [["--window", "2"]])
        XCTAssertEqual(local.diagnostics, [], "through the seam, not the request context")

        let remote = PinFakeSafari()
        remote.anchorError = silent
        var remoteNotes: [String] = []
        var sent: [String] = []
        try await remote.drive {
            try await ExecCommand.parse(["--window", "2"]).execute(
                source: source, pacingEnabled: false, daemonOptedIn: true,
                viaDaemon: { command, _ in sent = ScriptInterpreter.encodeTargetArgs(command.target); return "[]" },
                note: { remoteNotes.append($0) }, environment: [:])
        }
        XCTAssertEqual(sent, ["--window", "2"], "the daemon receives the position and makes its own attempt")
        XCTAssertEqual(remoteNotes, [])
        XCTAssertEqual(remote.diagnostics, [])

        // The daemon was tried and declined (no socket, an older daemon): the script runs step by step after
        // all, and each of them speaks for itself.
        let declined = PinFakeSafari()
        declined.anchorError = silent
        let declinedRecorder = Recorder()
        var declinedNotes: [String] = []
        try await declined.drive {
            try await ExecCommand.parse(["--window", "2"]).execute(
                source: source, pacingEnabled: false, daemonOptedIn: true,
                viaDaemon: { _, _ in nil },
                note: { declinedNotes.append($0) }, environment: [:], stepDispatcher: declinedRecorder)
        }
        XCTAssertEqual(declinedNotes, [])
        XCTAssertEqual(declinedRecorder.shared, [["--window", "2"]])
    }

    /// `exec` could not read the id, and its steps can: each finds the window that is number 2 then. When more than one
    /// step does that, one line says so. It holds whether the attempts of the steps succeed or not (#563).
    // spectra-scenario: script-exec / exec cannot read the id of its window / two steps
    func testExecSaysThatEachStepLooksForTheWindowItself() async throws {
        let step = ##"{"cmd":"get url"}"##, own = ##"{"cmd":"get url","args":["--window-id","9"]}"##
        func wait(_ arguments: String) -> String { "[\(step)," + ##"{"cmd":"wait","args":[\##(arguments)]}]"## }
        func whole(_ command: String) -> String { "[\(step)," + ##"{"cmd":"\##(command)"}]"## }
        func checked(_ command: String, _ when: String) -> String { "[\(step)," + ##"{"cmd":"\##(command)","\##(when)":{"js":"true","equals":"x"}}]"## }
        for (source, daemon, said) in [("[\(step),\(step)]", false, true), ("[\(step),\(step)]", true, true), ("[\(step),\(own)]", false, false), ("[\(step)]", false, false),
                                       // To wait for a time, no window is looked up.
                                       (wait(##""1000""##), false, false), (wait(##""--jitter","cauchy""##), false, false),
                                       (wait(##""--js","true""##), false, true), (wait(##""--js=true""##), false, true), (wait(##""--for-url=x""##), false, true),
                                       (whole("wait 1000"), false, false), (whole("wait --js true"), false, true), (whole("documents"), false, false), (whole("documents --json"), false, false),
                                       // A check looks its window up by itself, also at a step that has no window to look up (#570).
                                       (checked("documents", "before"), false, true), (checked("documents", "after"), false, true), (checked("wait 1000", "before"), false, true),
                                       (checked("get url --window-id 9", "before"), false, false), ("[" + checked("get url", "after").dropFirst(step.count + 2), false, true),
                                       (whole("get url --window-id 9"), false, false), (whole("screenshot"), false, false), (whole("open https://a.example/"), false, false)] {
            let fake = PinFakeSafari(), recorder = Recorder()
            fake.anchorError = SafariBrowserError.appleScriptFailed("execution error: Safari got an error: AppleEvent timed out. (-1712)")
            var notes: [String] = []
            try await fake.drive {
                try await ExecCommand.parse(["--window", "2"]).execute(
                    source: source, pacingEnabled: false, daemonOptedIn: daemon, viaDaemon: { _, _ in nil },
                    note: { notes.append($0); XCTAssertEqual(recorder.shared, [], "before the first step") }, environment: [:], stepDispatcher: recorder)
            }
            XCTAssertEqual(notes.count, said ? 1 : 0, "\(source): \(notes)")
            if said, !notes.isEmpty {
                XCTAssertTrue(notes[0].hasPrefix("note: the id of window 2 could not be read before the first step (no such window or tab, or Safari did not answer in time), so each step that uses it, and each check of a step, looks up which window is number 2 then."), notes[0])
                XCTAssertTrue(notes[0].contains("they can act in different windows. `--window-id` names one window for all steps; `\(ProgramName.running) documents --json` shows the ids, as window_id."), notes[0])
                let row = DocumentsCommand.jsonRows([.init(index: 1, window: 1, tabInWindow: 1, title: "t", url: "https://a.example/", isCurrent: true, windowID: 7)], observation: .unavailable(reason: "disabled"))
                XCTAssertEqual(row.first?["window_id"] as? Int, 7, "what the note names is there")
            }
        }
        // The daemon ran the whole script: it makes one attempt for all steps, and speaks for itself.
        let fake = PinFakeSafari(); var notes: [String] = []
        fake.anchorError = SafariBrowserError.appleScriptFailed("execution error: Safari got an error: AppleEvent timed out. (-1712)")
        try await fake.drive {
            try await ExecCommand.parse(["--window", "2"]).execute(source: "[\(step),\(step)]", pacingEnabled: false, daemonOptedIn: true, viaDaemon: { _, _ in "[]" }, note: { notes.append($0) }, environment: [:])
        }
        XCTAssertEqual(notes, [])
    }

    /// In the daemon: a step's own `--window N` is pinned at the start of that step; the shared `--window-id`
    /// is used as it is, without another read.
    func testAnInProcessStepPinsItsOwnWindowNumber() async throws {
        let fake = PinFakeSafari()
        fake.raiseAfterScripts = 1
        let dispatcher = InProcessStepDispatcher()
        let own = try await fake.drive {
            try await dispatcher.dispatch(cmd: "get url", args: ["--window", "2"], sharedTargetArgs: ["--window-id", "4711"])
        }
        XCTAssertEqual(own, "https://work.example/a1", "the step read window 5822, which was window 2 when it started")
        XCTAssertTrue(fake.scripts.first.map(PinFakeSafari.isIndexAnchor) == true, fake.transcript)
        let after = fake.scripts(afterFirst: PinFakeSafari.isIndexAnchor)
        XCTAssertTrue(after.contains { $0.contains("URL of") && $0.contains("window id 5822") }, fake.transcript)
        XCTAssertFalse(after.contains(where: namesAPosition), fake.transcript)

        let shared = PinFakeSafari()
        let viaShared = try await shared.drive {
            try await InProcessStepDispatcher().dispatch(
                cmd: "get url", args: [], sharedTargetArgs: ["--window-id", "5822", "--pinned-from-window", "2"])
        }
        XCTAssertEqual(viaShared, "https://work.example/a1")
        XCTAssertFalse(shared.scripts.contains(where: PinFakeSafari.isIndexAnchor), shared.transcript)
        XCTAssertTrue(shared.scripts.contains { $0.contains("URL of") }, "the step did read:\n\(shared.transcript)")
        XCTAssertTrue(shared.scripts.allSatisfy { $0.contains("window id 5822") }, shared.transcript)
    }

    /// A pinned window that closes between two steps: the next step fails naming `--window 2`, not the window
    /// now at position 2.
    func testAnExecStepAfterThePinnedWindowClosedNamesTheWindowNumber() async throws {
        let fake = PinFakeSafari()
        fake.closeAfterScripts = (1, 5822)
        let dispatcher = InProcessStepDispatcher()
        do {
            _ = try await fake.drive {
                try await dispatcher.dispatch(cmd: "get url", args: [],
                                              sharedTargetArgs: ["--window-id", "5822", "--pinned-from-window", "2"])
            }
            _ = try await fake.drive {
                try await dispatcher.dispatch(cmd: "get url", args: [],
                                              sharedTargetArgs: ["--window-id", "5822", "--pinned-from-window", "2"])
            }
            XCTFail("the second step must miss:\n\(fake.transcript)")
        } catch SafariBrowserError.documentNotFound(let pattern, _) {
            XCTAssertEqual(pattern, "window 2 (window id 5822 at command start)")
        }
    }

    // MARK: 2.5 tripwire

    /// Every command STRUCT that composes `TargetOptions` calls `pinWindowAtStart()`, or is a known exception
    /// with its reason, so a new command cannot go back to counting `--window N` at every Apple event unnoticed.
    /// A shape check, not a proof: it cannot see a command that pins and then reads `self.target` again (the
    /// driven tests above are what catch that).
    func testEveryCommandStructWithATargetPinsTheWindowExceptTheKnownOnes() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/SafariBrowser/Commands")
        let known: [String: String] = [
            "JSCommand": "anchors --window N itself (resolveToAnchoredTarget, #180), with the current-tab check",
            "WaitCommand": "anchors --window N itself (resolveToAnchoredTarget, #168)",
            "SavePDFCommand": "anchors --window N itself (resolveToAnchoredTarget, #344)",
            "CloseCommand": "window-level primitive: #353",
            "ScreenshotCommand": "window-level primitive: #353",
            "PdfCommand": "window-level primitive: #353",
            "TabsCommand": "lists the window's tabs by the id one enumeration read",
            "TabSwitchCommand": "`tab <N>` is one Apple event (by position with --window, by the front window's id read just before it with no flag (#367), by the enumeration's id with --profile); `tab new` reads the id itself (#351, #352)",
            "TabFocusCommand": "resolves once and switches by the id the resolver read (#352)",
            "DocumentsCommand": "lists every tab and reads no single target",
            "PDFCacheGet": "reads one tab URL through its injected seam; nothing after it addresses the window",
        ]
        let optionGroup = try NSRegularExpression(pattern: #"@OptionGroup var \w+: TargetOptions"#)
        var missing: [String] = []
        var seen: Set<String> = []
        for file in try FileManager.default.contentsOfDirectory(atPath: root.path).sorted() where file.hasSuffix(".swift") {
            let text = try String(contentsOf: root.appendingPathComponent(file), encoding: .utf8)
            var structs = text.components(separatedBy: "\nstruct ")
            structs.removeFirst()
            for block in structs {
                let name = String(block.prefix { $0.isLetter || $0.isNumber || $0 == "_" })
                guard optionGroup.firstMatch(in: block, range: NSRange(block.startIndex..., in: block)) != nil else { continue }
                seen.insert(name)
                // A call, with or without the `note:` argument `exec` passes. Comments and string literals are
                // blanked first, so a mention of the call in either does not count as a call (#377 item 5).
                if Self.pinsTheWindow(block) { continue }
                if known[name] == nil { missing.append("\(file): \(name)") }
            }
        }
        XCTAssertEqual(missing, [], "a command struct with a target that never pins --window N")
        XCTAssertEqual(Set(known.keys).subtracting(seen), [], "a known exception that no longer exists")
    }

    /// #377 item 5: whether a command struct's source calls `pinWindowAtStart`, with or without the `note:`
    /// argument `exec` passes, in its code: a mention in a comment or a string literal does not count.
    static func pinsTheWindow(_ block: String) -> Bool {
        code(block).contains(".pinWindowAtStart(")
    }

    func testTheShapeCheckCountsOnlyACallInCode() {
        XCTAssertTrue(Self.pinsTheWindow("func run() async throws {\n    try await target.pinWindowAtStart()\n}"))
        XCTAssertTrue(Self.pinsTheWindow("try await target.pinWindowAtStart(note: n) // pins"))
        XCTAssertFalse(Self.pinsTheWindow("// try await target.pinWindowAtStart()\nlet x = 1"))
        XCTAssertFalse(Self.pinsTheWindow("/* target.pinWindowAtStart() */ let x = 1"))
        XCTAssertFalse(Self.pinsTheWindow("let help = \"call target.pinWindowAtStart() first\""))
        XCTAssertFalse(Self.pinsTheWindow("let doc = #\"target.pinWindowAtStart()\"#"))
    }

    /// #377 item 5: Swift source with its comments and the contents of its string literals replaced by spaces,
    /// so a shape check reads only code. Handles `//` and nested `/* */` comments, `"…"` and `"""…"""` literals
    /// with backslash escapes, and raw strings (`#"…"#`). Interpolations inside a literal are blanked with it.
    /// Not handled: a string literal inside an interpolation (`"\(f("x"))"`). Its quotes end and reopen the outer
    /// literal, so text after it can be read as code (a mention would count as a call) or code blanked (a call
    /// would be missed). No command source has one today.
    static func code(_ source: String) -> String {
        let c = Array(source)
        var out = c
        var i = 0
        func blank(_ k: Int) { if c[k] != "\n" { out[k] = " " } }
        func at(_ k: Int, _ text: String) -> Bool {
            let t = Array(text)
            return k + t.count <= c.count && Array(c[k..<(k + t.count)]) == t
        }
        while i < c.count {
            if at(i, "//") {
                while i < c.count && c[i] != "\n" { blank(i); i += 1 }
            } else if at(i, "/*") {
                var depth = 0
                repeat {
                    if at(i, "/*") { depth += 1; blank(i); blank(i + 1); i += 2 }
                    else if at(i, "*/") { depth -= 1; blank(i); blank(i + 1); i += 2 }
                    else { blank(i); i += 1 }
                } while depth > 0 && i < c.count
            } else if c[i] == "#" || c[i] == "\"" {
                var hashes = 0
                var k = i
                while k < c.count && c[k] == "#" { hashes += 1; k += 1 }
                guard k < c.count, c[k] == "\"" else { i += 1; continue }
                let multi = at(k, "\"\"\"")
                let open = multi ? 3 : 1
                let close = String(repeating: "\"", count: open) + String(repeating: "#", count: hashes)
                k += open
                while k < c.count && !at(k, close) {
                    if hashes == 0 && c[k] == "\\" { blank(k); k += 1 }
                    if k < c.count { blank(k); k += 1 }
                }
                i = min(c.count, k + close.count)
            } else {
                i += 1
            }
        }
        return String(out)
    }

    func testTheShapeCheckReadsCodeNotCommentsOrStrings() {
        XCTAssertTrue(Self.code("let t = try await target.pinWindowAtStart()").contains(".pinWindowAtStart("))
        for text in [
            "// calls target.pinWindowAtStart() later",
            "/* target.pinWindowAtStart() */",
            "/* outer /* inner */ target.pinWindowAtStart() */",
            "let s = \".pinWindowAtStart(\"",
            "let s = \"\\\" .pinWindowAtStart(\"",
            "let s = #\"\".pinWindowAtStart(\"\"#",
            "let s = \"\"\"\n.pinWindowAtStart(\n\"\"\"",
        ] {
            XCTAssertFalse(Self.code(text).contains(".pinWindowAtStart("), text)
        }
        XCTAssertTrue(Self.code("let s = \"x\" // note\nlet t = try await target.pinWindowAtStart()").contains(".pinWindowAtStart("))
    }
}
