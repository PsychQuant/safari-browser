import ArgumentParser
import Foundation
import XCTest
@testable import SafariBrowser

/// The Spaces of a test: the one that the person looks at is `current`, and `space` says where each window is. The Mac that
/// runs the test is not asked, so it may change its Space meanwhile (#550).
enum Spaces {
    static let current: UInt64 = 7
    static func run<T>(_ space: @escaping @Sendable (Int, Int?) -> UInt64?, _ body: () async throws -> T) async rethrows -> T {
        try await SafariBridge.$shownSpaces.withValue({ [current] }) {
            try await SafariBridge.$windowSpaces.withValue({ position, id in space(position, id).map { [$0] } }, operation: body)
        }
    }
}

/// #351 (folded into #352): `open --new-tab` created the tab in another window.
///
/// - `--window N`: the script ran `activate` and then `tell window N`. `window N` is a z-order position, and activating
///   Safari can bring another window forward first, so N named a different window (three misses on a real Safari with
///   several windows while Safari was not frontmost). The script reads `id of window N` first and uses only that.
/// - `--profile`: `OpenCommand` resolved the profile's window through `resolveToConcreteTarget`, whose window-level
///   result is `.windowIndex(<position>)` — the id the enumeration had read was dropped (`concreteTarget`), and the
///   position was looked up again after `activate`. It now takes the id from `resolveNativeTarget`.
/// - `--window-id W` (#352): `tell window id W`.
///
/// Since #494 the tab is made behind the current one and nothing comes forward without `--foreground`; what that changes
/// is in `ForegroundTests`. The tests of raising a window here ask for it.
final class OpenNewTabWindowTests: XCTestCase, @unchecked Sendable {
    typealias Fake = WindowIDCommandTests.TwoProfileFake

    /// The tests of this class say themselves which Space is looked at. Without that the Mac is asked. The person can change
    /// the Space in between (#550), so an answer counts when the Mac says the same before and after it.
    func testWithoutATestTheMacIsAskedForItsSpaces() {
        for _ in 1...50 {
            let before = WindowSpaces.shown(), asked = SafariBridge.shownSpaces()
            if before == WindowSpaces.shown() { return XCTAssertEqual(asked, before) }
        }
        XCTFail("the Space changed fifty times")
    }

    // MARK: 3.2 the script

    func testAWindowNumberIsTurnedIntoAnIdBeforeSafariIsActivated() throws {
        let script = SafariBridge.openURLInNewTabScript("https://a.example/", window: .index(2), foreground: true)
        // the part that creates a tab (the one before it makes a new document when there is no window)
        let creating = try XCTUnwrap(script.components(separatedBy: "end if\n").last, script)
        let idRead = try XCTUnwrap(creating.range(of: "set _w to id of window 2"), script)
        let activate = try XCTUnwrap(creating.range(of: "activate"), script)
        XCTAssertLessThan(idRead.lowerBound, activate.lowerBound, "the window must be pinned before activate can reorder windows:\n\(script)")
        XCTAssertTrue(creating.contains("tell window id _w"), script)
        XCTAssertFalse(script.contains("tell window 2"), "the tab must not be created in a position looked up after activate:\n\(script)")
    }

    func testAWindowIdIsUsedAsIs() {
        for foreground in [false, true] {
            let script = SafariBridge.openURLInNewTabScript("https://a.example/", window: .id(9005), foreground: foreground)
            XCTAssertTrue(script.contains("tell window id 9005\n"), script)
            XCTAssertFalse(script.contains("front window"), script)
            XCTAssertFalse(script.contains("make new document"), "a missing id must fail, not open a window:\n\(script)")
        }
    }

    /// The default path (no target) keeps the front window, as before.
    func testNoWindowKeepsTheFrontWindow() {
        let script = SafariBridge.openURLInNewTabScript("https://a.example/", window: .front)
        XCTAssertTrue(script.contains("set _w to id of front window\n"), script)
    }

    /// Each variant compiles (compile only, nothing runs; same check as `JSInlineProtocolTests`).
    func testEveryVariantCompiles() {
        for foreground in [false, true] {
            let scripts = [SafariBridge.NewTabWindow.front, .index(2), .id(9005)].flatMap {
                [SafariBridge.openURLInNewTabScript("https://a.example/\"x", window: $0, foreground: foreground),
                 SafariBridge.openNewTabScript(window: $0, foreground: foreground)]
            } + [SafariBridge.openURLInNewWindowScript("https://a.example/\"x", foreground: foreground)]
            for script in scripts {
                var error: NSDictionary?
                XCTAssertTrue(NSAppleScript(source: script)?.compileAndReturnError(&error) ?? false, "\(script)\n\(String(describing: error))")
            }
        }
    }

    /// The URL still goes through AppleScript escaping.
    func testTheURLIsEscaped() {
        let script = SafariBridge.openURLInNewTabScript("https://a.example/\"x\\y", window: .index(1))
        XCTAssertTrue(script.contains("https://a.example/\\\"x\\\\y"), script)
    }

    // MARK: 3.1 / 3.3 what `open` sends

    private func open(_ args: [String], on fake: Fake) async throws {
        let command = try OpenCommand.parse(args)
        let context = DaemonRequestContext(probe: { _ in .clear }, environment: [:])
        try await DaemonRequestContext.$current.withValue(context) {
            try await WindowDialogObservation.$provider.withValue({ WindowDialogObservation.unavailable(reason: "test") }) {
                try await DaemonRequestContext.$appleScriptRunner.withValue({ try fake.respond($0) }) {
                    try await command.run()
                }
            }
        }
    }

    private func newTabScripts(_ fake: Fake) -> [String] { fake.scripts.filter { $0.contains("make new tab") } }

    func testNewTabWithAWindowIDCreatesTheTabThereWithoutActivating() async throws {
        let fake = Fake()
        try await open(["https://n.example/", "--new-tab", "--window-id", "202"], on: fake)
        XCTAssertEqual(newTabScripts(fake),
                       [SafariBridge.openURLInNewTabScript("https://n.example/", window: .id(202))])
    }

    func testNewTabWithAWindowIDOutsideTheProfileOpensNothing() async throws {
        let fake = Fake()
        do {
            try await open(["https://n.example/", "--new-tab", "--window-id", "202", "--profile", "個人"], on: fake)
            XCTFail("window 202 is not in 個人")
        } catch SafariBrowserError.documentNotFound {}
        XCTAssertEqual(newTabScripts(fake), [])
    }

    /// The id the profile-scoped enumeration read is the one the tab is created in (not a position read again after
    /// `activate`).
    func testNewTabWithAProfileUsesTheEnumerationsWindowID() async throws {
        for (args, id) in [(["--profile", "Work"], 202), (["--profile", "個人", "--window", "1"], 101)] {
            let fake = Fake()
            try await open(["https://n.example/", "--new-tab"] + args, on: fake)
            XCTAssertEqual(newTabScripts(fake), [SafariBridge.openURLInNewTabScript("https://n.example/", window: .id(id))], "\(args)")
        }
    }

    func testNewTabWithAWindowNumberPinsItBeforeActivate() async throws {
        let fake = Fake()
        try await open(["https://n.example/", "--new-tab", "--window", "2"], on: fake)
        XCTAssertEqual(newTabScripts(fake), [SafariBridge.openURLInNewTabScript("https://n.example/", window: .index(2))])
    }

    func testNewTabRejectsTargetsOtherThanTheWindowFlagsAndProfile() {
        for args in [["--url", "x"], ["--url-exact", "https://x/"], ["--url-endswith", "/x"], ["--url-regex", "x"],
                     ["--tab", "1"], ["--document", "1"], ["--window", "1", "--tab-in-window", "1"]] {
            XCTAssertThrowsError(try OpenCommand.parse(["https://n.example/", "--new-tab"] + args), "\(args)") { error in
                let text = OpenCommand.message(for: error)
                XCTAssertTrue(text.contains("--window-id") && text.contains("--profile"), "\(args): \(text)")
            }
        }
    }

    /// 3.1: `open` without `--new-tab` navigates the tab a targeting flag names. `--window-id` and the URL flags that
    /// `open`'s own check used to leave out (safari-browser#233) no longer fall through to opening a new tab.
    func testOpenWithATargetNavigatesThatTabInsteadOfOpeningANewOne() async throws {
        for (args, ref) in [(["--window-id", "202"], "document of window id 202"),
                            (["--url-endswith", "work.example/1"], "window id 202")] {
            let fake = Fake()
            try await open(["https://n.example/"] + args, on: fake)
            XCTAssertEqual(newTabScripts(fake), [], "\(args)")
            XCTAssertTrue(fake.scripts.contains { $0.contains("window.location.href") && $0.contains(ref) },
                          "\(args):\n\(fake.scripts.joined(separator: "\n---\n"))")
        }
    }

    // MARK: #360 — `--profile` names whose windows, not which tab

    /// The script itself, not the generator's own text.
    private func assertOneNewTab(_ fake: Fake, in window: Int, at url: String, line: UInt = #line) {
        let scripts = newTabScripts(fake)
        XCTAssertEqual(scripts.count, 1, line: line)
        XCTAssertEqual(tabsMade(fake), 1, line: line)
        XCTAssertTrue(scripts.allSatisfy { $0.contains("tell window id \(window)") && $0.contains(url) && !$0.contains("front window") }, "\(scripts)", line: line)
        // The address goes to the tab that is made, and no page that was open gets it.
        XCTAssertEqual(navigations(fake), [], line: line)
        let sent = fake.scripts.joined(separator: "\n").components(separatedBy: url)
        XCTAssertEqual(sent.count, 2, "the address is sent once", line: line)
        XCTAssertTrue(sent[0].hasSuffix("make new tab with properties {URL:\""), sent[0], line: line)
        // The innermost window the tab is made in, not only one that the script names somewhere.
        let place = sent[0].range(of: "tell ", options: .backwards).map { sent[0][$0.lowerBound...] } ?? ""
        XCTAssertTrue(place.hasPrefix("tell window id \(window)\n"), String(place), line: line)
    }

    /// Scripts that would put another page in a tab that is open.
    private func navigations(_ fake: Fake) -> [String] { fake.scripts.filter { $0.contains("window.location.href") || $0.contains("set URL") } }

    /// Tabs and windows that the scripts would make, counted in the text: one script can make two.
    private func tabsMade(_ fake: Fake) -> Int {
        fake.scripts.joined(separator: "\n").components(separatedBy: "make new ").count - 1
    }

    /// The id of a window in front is read, however the script names the window.
    private static func readsAnID(_ script: String) -> Bool {
        script.range(of: #"\bid of (the )?(first |front )?window\b(?! id)"#, options: .regularExpression) != nil
    }

    /// The order in which `--replace-tab` without a target works: the id, the tab, then Safari to the front (#360).
    // spectra-scenario: document-targeting / open --replace-tab reads the id of the front window once / the front window has id 101
    func testReplaceTabNavigatesBeforeSafariIsActivated() async throws {
        let fake = Fake()
        let quiet = Fake()
        try await openUnderDialog(["https://n.example/", "--replace-tab"], state: .clear, on: quiet)
        XCTAssertEqual(quiet.scripts.filter(Self.readsAnID).count, 1, "\(quiet.scripts)")
        let loads = navigations(quiet)
        XCTAssertEqual(loads.count, 1, "\(quiet.scripts)")
        XCTAssertTrue(loads.allSatisfy { $0.contains("window id 101") && !$0.contains("window 1") }, "\(loads)")
        XCTAssertFalse(quiet.scripts.contains { $0.contains("activate") }, "\(quiet.scripts)")
        try await openUnderDialog(["https://n.example/", "--replace-tab", "--foreground"], state: .clear, on: fake)
        let read = try XCTUnwrap(fake.scripts.firstIndex { $0.contains("set _id to id of window 1") })
        let went = try XCTUnwrap(fake.scripts.firstIndex { $0.contains("window.location.href") })
        XCTAssertLessThan(read, went)
        let script = fake.scripts[went]
        XCTAssertLessThan(try XCTUnwrap(script.range(of: "window.location.href")).lowerBound, try XCTUnwrap(script.range(of: "activate")).lowerBound, script)
        XCTAssertFalse(fake.scripts[..<went].contains { $0.contains("activate") })
        XCTAssertEqual(fake.scripts.filter(Self.readsAnID).count, 1, "\(fake.scripts)")
        XCTAssertTrue(script.contains("window id 101"), script)
        XCTAssertFalse(script.contains("window 1"), script)
    }

    // spectra-scenario: navigation / Open URL with only a profile keeps the profile's current tab / the page is not open
    func testAProfileAloneOpensANewTabInThatProfile() async throws {
        let fake = Fake()
        try await open(["https://n.example/", "--profile", "Work"], on: fake)
        XCTAssertEqual(navigations(fake), [])
        assertOneNewTab(fake, in: 202, at: "https://n.example/")
    }

    // spectra-scenario: navigation / Open URL with only a profile keeps the profile's current tab / the page is open there
    func testAProfileAloneFocusesTheTabThatShowsThePage() async throws {
        let fake = Fake()
        try await SafariBridge.$windowSpaces.withValue({ _, _ in nil }) { try await open(["https://own.example/2", "--profile", "個人", "--foreground"], on: fake) }
        XCTAssertEqual(navigations(fake), [])
        XCTAssertEqual(tabsMade(fake), 0)
        let focus = fake.scripts.filter { $0.contains("set current tab of") }
        XCTAssertEqual(focus.count, 1)
        XCTAssertTrue(focus.allSatisfy { $0.makesCurrent(tab: 2, ofWindow: 101) && $0.contains("set index of window id 101 to 1") && $0.contains("activate") }, "\(focus)")
    }

    // spectra-scenario: human-emulation / Open URL that is already open
    /// The window is behind another one: raising it must not make the tab switch land in the other window.
    func testATabInABackgroundWindowIsFocusedByItsWindowsID() async throws {
        let fake = Fake()
        try await SafariBridge.$windowSpaces.withValue({ _, _ in nil }) { try await open(["https://work.example/2", "--foreground"], on: fake) }
        XCTAssertEqual(tabsMade(fake), 0)
        XCTAssertEqual(navigations(fake), [])
        let focus = fake.scripts.filter { $0.contains("set current tab of") }
        XCTAssertEqual(focus.count, 1)
        XCTAssertTrue(focus.allSatisfy { $0.makesCurrent(tab: 2, ofWindow: 202) && $0.contains("set index of window id 202 to 1") }, "\(focus)")
        for window in [SafariBridge.ActingWindow.id(202), .position(2)] {
            let script = SafariBridge.focusExistingScript(window: window, tab: 2, url: "https://work.example/2", raise: true)
            let tab = try XCTUnwrap(script.range(of: "set current tab")), raise = try XCTUnwrap(script.range(of: "set index"))
            XCTAssertLessThan(tab.lowerBound, raise.lowerBound, "raising renumbers the windows")
            var error: NSDictionary?
            XCTAssertTrue(NSAppleScript(source: script)!.compileAndReturnError(&error), "\(error ?? [:])")
        }
    }

    /// What `open` itself writes to standard error.
    private func said(by run: () async throws -> Void) async throws -> String {
        let err = JSCommandRoundTripTests.FDCapture(STDERR_FILENO); err.start()
        do { try await run() } catch { _ = err.stop(); throw error }
        return err.stop()
    }

    /// The page is in window 202 behind the front one, 101, which is here. The person sees Space 7 on one display and 8 on
    /// the other.
    // spectra-scenario: human-emulation / The Space of a window is read / which windows count as being here
    // spectra-scenario: human-emulation / Space detection unavailable falls back to same-Space behavior / not known
    func testAWindowIsHereWhenOneOfItsSpacesIsShown() async throws {
        let note = "note: open could not tell in which macOS Space window 2 is", raised = "warning: open --focus-existing raised window 2"
        for (shown, of, isRaised, isUnknown) in [([7, 8], [7], true, false), ([7, 8], [8], true, false), ([7], [1, 7, 9], true, false), ([7, 8], [9], false, false),
                                                 ([7], nil, true, true), (nil, [7], true, true), (nil, nil, true, true)] as [(Set<UInt64>?, Set<UInt64>?, Bool, Bool)] {
            let fake = Fake(), what = "\(String(describing: shown)) \(String(describing: of))"
            let printed = try await said {
                try await SafariBridge.$shownSpaces.withValue({ shown }) {
                    try await SafariBridge.$windowSpaces.withValue({ _, id in id == 202 ? of : [7] }) { try await open(["https://work.example/2", "--foreground"], on: fake) }
                }
            }
            XCTAssertEqual(printed.contains(raised), isRaised, "\(what): \(printed)")
            XCTAssertEqual(printed.contains(note), isUnknown, "\(what): \(printed)")
            XCTAssertEqual(newTabScripts(fake), isRaised ? [] : [SafariBridge.openURLInNewTabScript("https://work.example/2", window: .front, foreground: true)], what)
        }
        // With the front window in another Space as well a new tab would not be here either, so the page is used where it is.
        // When its Space is not known, the tab is made, and that is said.
        for (front, isMade) in [([9], false), ([7], true), (nil, true)] as [(Set<UInt64>?, Bool)] {
            let fake = Fake(), what = String(describing: front)
            let printed = try await said {
                try await SafariBridge.$shownSpaces.withValue({ [7, 8] }) {
                    try await SafariBridge.$windowSpaces.withValue({ _, id in id == 202 ? [9] : front }) { try await open(["https://work.example/2", "--foreground"], on: fake) }
                }
            }
            XCTAssertEqual(newTabScripts(fake).count, isMade ? 1 : 0, what)
            XCTAssertEqual(fake.scripts.filter { $0.makesCurrent(tab: 2, ofWindow: 202) }.count, isMade ? 0 : 1, what)
            if !isMade { XCTAssertFalse(fake.scripts.contains { $0.contains("activate") || $0.contains("set index") }, "\(fake.scripts)") }
            XCTAssertTrue(printed.contains(isMade ? "opening a new tab in the front window.\n" : "found the page in window 2, in a different macOS Space"), "\(what): \(printed)")
            XCTAssertEqual(printed.contains("note: open could not tell in which macOS Space window 1 is"), front == nil, "\(what): \(printed)")
        }
        // With a profile the tab goes to the front window of that profile, and the note says so.
        var ofTheProfile = ""
        try await SafariBridge.$shownSpaces.withValue({ [7, 8] }) {
            try await SafariBridge.$windowSpaces.withValue({ _, id in id == 202 ? [9] : [7] }) {
                try await DaemonRequestContext.$appleScriptRunner.withValue({ try Fake().respond($0) }) {
                    _ = try? await SafariBridge.focusExistingTab(Self.behind, action: .crossSpaceNewTab, url: "https://work.example/2", profile: "Work",
                                                                newTabWindow: { .front }, warnWriter: { ofTheProfile += $0 })
                }
            }
        }
        XCTAssertTrue(ofTheProfile.contains("opening a new tab in the front window of the profile.\n"), ofTheProfile)
        // In the front window nothing is raised over another one, so nothing is said.
        let front = try await said { try await SafariBridge.$windowSpaces.withValue({ _, _ in nil }) { try await open(["https://own.example/2", "--foreground"], on: Fake()) } }
        XCTAssertFalse(front.contains("could not tell"), front)
    }

    private static let behind = SafariBridge.TabMatch(window: 2, windowID: 202, tabInWindow: 2, isCurrent: false, wouldGetTheNewTab: false)

    /// What is said and sent when a window is raised, and when it is not.
    func testRaisingAWindowAndLeavingOneAloneAreBothSaid() async throws {
        for (action, line, sends) in [(SafariBridge.FocusAction.sameSpaceRaise, "warning: open --focus-existing raised window 2 to front", true),
                                      (.crossSpaceNewTab, "note: open --focus-existing found a match in a different macOS Space", true),
                                      (.crossSpaceTabSwitch, "note: open --focus-existing found the page in window 2, in a different macOS Space", true),
                                      (.sameWindowTabSwitch, "", true), (.noop, "", true)] {
            let fake = Fake(), said = ExecSubprocessOutputTests.Output()
            try await DaemonRequestContext.$appleScriptRunner.withValue({ try fake.respond($0) }) {
                try await SafariBridge.focusExistingTab(Self.behind, action: action, url: "https://work.example/2", warnWriter: { said.append($0) })
            }
            XCTAssertTrue(line.isEmpty ? said.text.isEmpty : said.text.hasPrefix(line), said.text)
            XCTAssertEqual(!fake.scripts.isEmpty, sends)
            XCTAssertEqual(fake.scripts.contains { $0.contains("set index of window id 202 to 1") && $0.contains("activate") }, [.sameSpaceRaise, .sameWindowTabSwitch, .noop].contains(action), "\(fake.scripts)")
            XCTAssertEqual(fake.scripts.contains { $0.makesCurrent(tab: 2, ofWindow: 202) },
                           action != .crossSpaceNewTab, "\(fake.scripts)")
        }
    }

    // spectra-scenario: non-interference / Layer 4 — cross-Space target triggers new-tab fallback
    // spectra-scenario: human-emulation / Cross-Space target falls back to new tab
    // spectra-scenario: non-interference / Layer 3 — cross-window raise emits stderr warning
    // spectra-scenario: human-emulation / Cross-window same-Space raise emits warning
    /// Without `--profile`: the page is open only behind the front window, in another Space.
    func testAPageOpenOnlyInAnotherSpaceGetsANewTabInFront() async throws {
        let page = "https://work.example/2"
        for (space, elsewhere) in [(UInt64.max, true), (Spaces.current, false)] {
            let fake = Fake()
            let printed = try await said { try await Spaces.run({ _, id in id == 202 ? space : Spaces.current }) { try await open([page, "--foreground"], on: fake) } }
            XCTAssertTrue(printed.hasPrefix(elsewhere ? "note: open --focus-existing found a match in a different macOS Space — leaving that tab undisturbed"
                                                      : "warning: open --focus-existing raised window 2 to front"), printed)
            XCTAssertEqual(navigations(fake), [])
            XCTAssertEqual(newTabScripts(fake).count, elsewhere ? 1 : 0, "\(fake.scripts)")
            if elsewhere {
                // Written out here: what makes the script cannot also say what it should be.
                let parts = try XCTUnwrap(newTabScripts(fake).first).components(separatedBy: "make new tab with properties {URL:\"\(page)\"}")
                XCTAssertEqual(parts.count, 2, "\(fake.scripts)")
                let place = parts[0].range(of: "tell ", options: .backwards).map { parts[0][$0.lowerBound...] } ?? ""
                XCTAssertTrue(place.hasPrefix("tell window id _w\n") && parts[0].contains("set _w to id of front window\n"), parts[0])
            }
            XCTAssertEqual(fake.scripts.contains { $0.contains("set current tab of window id 202") }, !elsewhere, "\(fake.scripts)")
            XCTAssertEqual(fake.scripts.contains { $0.contains("set index of window id 202") }, !elsewhere, "\(fake.scripts)")
        }
    }

    /// The tab was closed and nothing took its place: the window is not raised, and nothing says that it was.
    func testATabThatIsGoneRaisesNothing() async throws {
        final class Box: @unchecked Sendable { var text = "" }
        let said = Box(), sent = Box()
        do {
            // Only a switch to the tab fails: a window raised by a script of its own would go through.
            try await DaemonRequestContext.$appleScriptRunner.withValue({ script in
                sent.text += script + "\n"
                if script.contains("tab 2 of") { throw SafariBrowserError.appleScriptFailed("Can’t get tab 2. (-1719)") }
                return ""
            }) {
                try await SafariBridge.focusExistingTab(Self.behind, action: .sameSpaceRaise, url: "https://work.example/2", warnWriter: { said.text += $0 })
            }
            XCTFail("the switch failed")
        } catch {}
        let tab = try XCTUnwrap(sent.text.range(of: "tab 2 of")), raise = sent.text.range(of: "set index")
        XCTAssertTrue(raise.map { tab.lowerBound < $0.lowerBound } ?? true, sent.text)
        XCTAssertEqual(said.text, "")
    }

    // spectra-scenario: navigation / Open URL with only a profile keeps the profile's current tab / another profile has the page
    func testATabOfAnotherProfileIsNotFocused() async throws {
        let fake = Fake()
        try await open(["https://own.example/2", "--profile", "Work"], on: fake)
        XCTAssertEqual(navigations(fake), [])
        assertOneNewTab(fake, in: 202, at: "https://own.example/2")
        XCTAssertFalse(fake.scripts.contains { $0.contains("set current tab of") || $0.contains("set index") }, "window 101 is left alone")
    }

    /// Work has two windows, 202 in front of 303, and the window in front of both is another profile's.
    private func openInWork(_ url: String, inAnotherSpace: Set<Int>, _ tabs: (front: [String], back: [String])) async throws -> Fake {
        let fake = Fake(windows: [(101, "個人", ["https://own.example/1"]), (202, "Work", tabs.front), (303, "Work", tabs.back)])
        try await Spaces.run({ _, id in id.map(inAnotherSpace.contains) == true ? .max : Spaces.current }) {
            try await open([url, "--profile", "Work", "--foreground"], on: fake)
        }
        XCTAssertEqual(navigations(fake), [])
        return fake
    }

    // spectra-scenario: navigation / Open URL with only a profile keeps the profile's current tab / a window in another Space
    /// The new tab goes to the profile's front window, not to the front window, which is another profile's.
    func testATabInAnotherSpaceIsLeftAloneAndTheNewOneIsMadeInItsProfile() async throws {
        let page = "https://work.example/2"
        let fake = try await openInWork(page, inAnotherSpace: [303], (["https://work.example/1"], [page]))
        assertOneNewTab(fake, in: 202, at: page)
        XCTAssertFalse(fake.scripts.contains { $0.contains("set current tab of") || $0.contains("set index of window id 303") }, "nothing is switched or raised there")
    }

    // spectra-scenario: navigation / Open URL with only a profile keeps the profile's current tab / open twice
    func testATabInTheCurrentSpaceComesFirst() async throws {
        let page = "https://work.example/2"
        let fake = try await openInWork(page, inAnotherSpace: [202], ([page], ["https://work.example/1", page]))
        XCTAssertEqual(tabsMade(fake), 0)
        XCTAssertEqual(fake.scripts.filter { $0.makesCurrent(tab: 2, ofWindow: 303) && $0.contains("set index of window id 303") }.count, 1, "\(fake.scripts)")
    }

    // spectra-scenario: navigation / Open URL with only a profile keeps the profile's current tab / already where the new tab would go
    /// A new tab would be made in the very window that shows the page.
    func testATabWhereTheNewOneWouldGoIsFocusedInAnySpace() async throws {
        let page = "https://work.example/2"
        let fake = try await openInWork(page, inAnotherSpace: [202, 303], (["https://work.example/1", page], [page]))
        XCTAssertEqual(tabsMade(fake), 0)
        XCTAssertEqual(fake.scripts.filter { $0.makesCurrent(tab: 2, ofWindow: 202) }.count, 1, "\(fake.scripts)")
        XCTAssertFalse(fake.scripts.contains { $0.contains("set index") || $0.contains("activate") }, "a window in another Space is not raised")
    }

    // spectra-scenario: navigation / Open URL with only a profile keeps the profile's current tab / no window of the profile is here
    func testAPageIsUsedWhereItIsWhenNoWindowOfTheProfileIsHere() async throws {
        let page = "https://work.example/2"
        let fake = try await openInWork(page, inAnotherSpace: [202, 303], (["https://work.example/1"], [page]))
        XCTAssertEqual(tabsMade(fake), 0)
        XCTAssertEqual(fake.scripts.filter { $0.contains("set current tab") }.count, 0, "it is the current one there already: \(fake.scripts)")
        XCTAssertFalse(fake.scripts.contains { $0.contains("set index") || $0.contains("activate") }, "\(fake.scripts)")
        // Behind another tab it becomes the current one of its window, which is not raised (#570).
        let behind = try await openInWork(page, inAnotherSpace: [202, 303], (["https://work.example/1"], ["https://work.example/3", page]))
        XCTAssertEqual(tabsMade(behind), 0)
        XCTAssertEqual(behind.scripts.filter { $0.contains("set current tab") }.map { $0.makesCurrent(tab: 2, ofWindow: 303) }, [true], "\(behind.scripts)")
        XCTAssertFalse(behind.scripts.contains { $0.contains("set index") || $0.contains("activate") }, "\(behind.scripts)")
    }

    // spectra-scenario: navigation / The front window is in another Space and has the page / the current tab and another one
    /// Without `--profile` the new tab would go to the front window. When that is in another Space, `open` says so; in
    /// this Space it is silent.
    func testAPageOfAFrontWindowInAnotherSpaceIsNotPassedOverInSilence() async throws {
        for (page, switched) in [("https://own.example/1", false), ("https://own.example/2", true)] {
            for space in [UInt64.max, Spaces.current] {
                let fake = Fake()
                let printed = try await said { try await Spaces.run({ _, _ in space }) { try await open([page, "--foreground"], on: fake) } }
                XCTAssertEqual(tabsMade(fake), 0)
                let sets = fake.scripts.filter { $0.contains("set current tab") }
                XCTAssertEqual(sets.count, switched || space == Spaces.current ? 1 : 0, "\(sets)")
                XCTAssertTrue(sets.allSatisfy { $0.makesCurrent(tab: switched ? 2 : 1, ofWindow: 101) }, "\(sets)")
                XCTAssertEqual(fake.scripts.contains { $0.contains("set index") && $0.contains("activate") }, space == Spaces.current, "only what is in this Space comes forward")
                XCTAssertEqual(printed, space == Spaces.current ? "" : """
                    note: open --focus-existing found the page in window 1, in a different macOS Space — \
                    its tab is the current one there, and the window was not raised.\n
                    """, page)
            }
        }
    }

    /// The Space is asked by the id of the window: the position may be another window's by then.
    func testTheSpaceIsAskedByTheWindowsID() async throws {
        let asked = ExecSubprocessOutputTests.Output(), fake = Fake()
        try await Spaces.run({ asked.append("\($0) \($1 ?? 0);"); return nil }) {
            try await open(["https://work.example/2", "--foreground"], on: fake)
        }
        XCTAssertEqual(asked.text, "2 202;")
    }

    /// When the Space in front cannot be read there is nothing to compare with: no window is asked, and the page counts as
    /// one that is here.
    func testWithoutTheSpaceInFrontNoWindowIsAskedForItsOwn() async throws {
        let asked = ExecSubprocessOutputTests.Output(), fake = Fake()
        try await Spaces.run({ asked.append("\($0) \($1 ?? 0);"); return 8 }) {
            try await SafariBridge.$shownSpaces.withValue({ nil }) { try await open(["https://work.example/2", "--foreground"], on: fake) }
        }
        XCTAssertEqual(asked.text, "")
        XCTAssertTrue(fake.scripts.contains { $0.contains("set index") && $0.contains("activate") })
    }

    /// The page is open twice in one window, and the second of them is the tab that is shown.
    func testTheTabThatIsShownComesBeforeAnEarlierOne() {
        let windows = [SafariBridge.WindowInfo(windowIndex: 1, currentTabIndex: 2, tabs: [
            .init(tabIndex: 1, url: "https://a.example/", title: "", isCurrent: false),
            .init(tabIndex: 2, url: "https://a.example/", title: "", isCurrent: true)])]
        XCTAssertEqual(SafariBridge.findExactMatch(url: "https://a.example/", in: windows)?.tabInWindow, 2)
    }

    func testReplaceTabOrATabFlagStillNavigatesInTheProfile() async throws {
        for args in [["--replace-tab"], ["--url", "work.example/2"], ["--window", "1"]] {
            let fake = Fake()
            try await open(["https://n.example/", "--profile", "Work"] + args, on: fake)
            XCTAssertEqual(navigations(fake).count, 1, "\(args)")
            XCTAssertTrue(navigations(fake).allSatisfy { $0.contains("window id 202") }, "\(args) \(navigations(fake))")
        }
    }

    // MARK: #360 — a page under a dialog is not navigated away

    /// `state` is that of `window`, `others` that of every other window.
    private func openUnderDialog(_ args: [String], state: BlockingDialogState, window: BlockingDialogGate.WindowKey = .id(202), others: BlockingDialogState = .clear, on fake: Fake) async throws {
        let command = try OpenCommand.parse(args)
        try await DaemonRequestContext.$current.withValue(DaemonRequestContext(probe: { $0 == window ? state : others }, environment: [:])) {
            try await DaemonRequestContext.$appleScriptRunner.withValue({ script in
                let reply = try fake.respond(script)
                return script.contains("set _id to id of window 1") ? "101\u{1D}1" : reply // window 101 is in front
            }) { try await command.run() }
        }
    }

    // spectra-scenario: blocking-dialog-probe / open does not navigate a page under a dialog / a save panel
    func testAPageUnderADialogIsNotNavigated() async throws {
        let dialog = BlockingDialogState.present(.init(message: "Save as\nreport.pdf", buttons: ["Cancel", "Save"]))
        for args in [["--replace-tab"], ["--window-id", "202"], ["--url", "work.example/2"]] {
            let fake = Fake(), window = args == ["--replace-tab"] ? 101 : 202
            do {
                try await openUnderDialog(["https://n.example/"] + args, state: dialog, window: .id(window), on: fake)
                XCTFail("\(args): the dialog would be gone")
            } catch let error as NavigationUnderDialog {
                XCTAssertTrue(error.localizedDescription.contains("`safari-browser dialog list --window-id \(window)`"), error.localizedDescription)
                let text = error.localizedDescription
                XCTAssertTrue(text.contains("Nothing was navigated") && text.contains("--new-tab") && text.contains("Save as") && text.contains("report.pdf"), text)
            }
            XCTAssertFalse(fake.scripts.contains { $0.contains("https://n.example/") }, "\(args)")
        }
    }

    // spectra-scenario: blocking-dialog-probe / back, forward and reload do not leave a page under a dialog / each of the three
    /// They run JavaScript in the page, and no command does that while a dialog is known in the window (#126, #455).
    func testBackForwardAndReloadDoNotLeaveAPageUnderADialog() async throws {
        let dialog = BlockingDialogState.present(.init(message: "Save as\nreport.pdf", buttons: ["Cancel", "Save"]))
        for (name, js) in [("back", "history.back()"), ("forward", "history.forward()"), ("reload", "location.reload()")] {
            for (flags, window) in [(["--window-id", "202"], BlockingDialogGate.WindowKey.id(202)), (["--window", "2"], .id(202)), (["--url", "work.example/2"], .id(202)), ([], .id(101))] {
                for (state, others, leaves) in [(dialog, BlockingDialogState.clear, false), (.unprobed, dialog, true), (.accessibilityDenied, .accessibilityDenied, true)] {
                    let fake = Fake(), command = try XCTUnwrap(SafariBrowser.parseAsRoot([name] + flags) as? any AsyncParsableCommand)
                    let probe: @Sendable (BlockingDialogGate.WindowKey) -> BlockingDialogState = { $0 == window ? state : others }
                    var refused: Error?
                    do {
                        try await DaemonRequestContext.$current.withValue(DaemonRequestContext(probe: probe, environment: [:])) {
                            // Window 2 is the one with the id 202, the front window that with 101; the stand-in does not say so by itself.
                            try await DaemonRequestContext.$appleScriptRunner.withValue({
                                $0.contains("set _id to id of window 2") ? "202\u{1D}1" : $0.hasSuffix("to get id of window 1") ? "101" : try fake.respond($0)
                            }) {
                                var command = command
                                try await command.run()
                            }
                        }
                    } catch { refused = error }
                    XCTAssertEqual(fake.scripts.contains { $0.contains(js) }, leaves, "\(name) \(flags) \(state)")
                    let text = refused?.localizedDescription ?? ""
                    if leaves { XCTAssertNil(refused, "\(name) \(flags): \(text)") } else { XCTAssertTrue(text.contains("Save as") && text.contains("Cancel"), "\(name) \(flags): \(text)") }
                }
            }
        }
    }

    // spectra-scenario: blocking-dialog-probe / open does not navigate a page under a dialog / nothing known, or a new tab
    func testAnUnknownStateAndANewTabGoOn() async throws {
        let dialog = BlockingDialogState.present(.init(message: "x", buttons: []))
        let fake = Fake() // window 202 is not known; window 101 has a dialog
        try await openUnderDialog(["https://n.example/", "--window-id", "202"], state: .unprobed, others: dialog, on: fake)
        XCTAssertEqual(navigations(fake).count, 1)
        XCTAssertTrue(navigations(fake).allSatisfy { $0.contains("window id 202") }, "\(navigations(fake))")
        let front = Fake() // looked at and navigated by the same id, whichever window is raised in between
        try await openUnderDialog(["https://n.example/", "--replace-tab"], state: .present(.init(message: "x", buttons: [])), on: front)
        XCTAssertTrue(navigations(front).count == 1 && navigations(front)[0].contains("document of window id 101"), "\(navigations(front))")
        let elsewhere = Fake() // the dialog is on another window
        try await openUnderDialog(["https://n.example/", "--window-id", "202"], state: .present(.init(message: "x", buttons: [])), window: .id(101), on: elsewhere)
        XCTAssertEqual(navigations(elsewhere).count, 1)
        let other = Fake() // the same two windows; a new tab in the one with the dialog
        try await openUnderDialog(["https://n.example/", "--new-tab", "--window-id", "101"], state: .unprobed, others: dialog, on: other)
        assertOneNewTab(other, in: 101, at: "https://n.example/")
    }
}
