import ArgumentParser
import XCTest
@testable import SafariBrowser

/// #476: the tab that `--url` named leaves the pattern in the middle of a command, while another tab matches it. The
/// title or the source must be that of the tab that was named, or of none.
final class MarkedTabNavigatesTests: XCTestCase, @unchecked Sendable {
    /// Window 7 with a tab for each page. A page runs the code it is sent, after the address was checked as the script asks.
    private final class World: @unchecked Sendable {
        private let lock = NSLock()
        private var _pages: [FakePage], _errors: [String] = []
        /// Called with the pages after the Nth script that ran in one or read its source.
        var after: [Int: ([FakePage]) -> Void] = [:]
        private var count = 0
        /// The tab that window 7 shows.
        var current = 1
        /// Another window, without a tab, comes to the front after it was read which tab was marked. With `true`, that is
        /// window 7 itself, whose tabs are gone.
        var emptyWindowComes: Bool?
        private var emptyInFront = false
        /// What Safari then says is in front: a window without a tab, or no window at all.
        var emptyFront = "1 0"
        /// Everything that was sent.
        private(set) var sent: [String] = []
        /// The code that is sent goes through `osascript`, which takes composed characters apart.
        var decomposes = false
        /// The page of this tab does not answer from this script on.
        var silent: (tab: Int, from: Int)?
        /// The tabs that were sent the code which puts the title back.
        private(set) var asked: [Int] = []
        var pages: [FakePage] { lock.withLock { _pages } }

        init(_ tabs: [(url: String, title: String)]) {
            _pages = tabs.map { tab in
                let page = FakePage(); page.url = tab.url
                _ = page.evaluate("var clicked = 0; var document = { title: '\(tab.title)', querySelector: function(){ return { click: function(){ clicked++; } }; } };")
                return page
            }
        }
        /// Takes a tab out of the window.
        func close(_ tab: Int) { lock.withLock { _ = _pages.remove(at: tab - 1) } }

        func respond(_ script: String) throws -> String {
            lock.withLock { sent.append(script) }
            if script == SafariBridge.frontTabCountScript { return emptyInFront ? emptyFront : "1 \(self.pages.count)" }
            if emptyInFront, script.contains("window 1") { throw SafariBrowserError.appleScriptFailed("execution error: (-1728)") }
            if let gone = emptyWindowComes, script == SafariBridge.windowAnchorScript(index: 1) {
                defer { emptyInFront = true; if gone { lock.withLock { _pages = [] } } }
                return "7\u{1D}\(current)"
            }
            let pages = self.pages
            if script == SafariBridge.listAllWindowsScript { return FakeEnumeration.sourceForm([.titledTabs(id: 7, profile: nil, urls: pages.map(\.url))]) }
            if script == SafariBridge.tabURLsScript(windowID: 7) { return "{" + pages.map { "\"\($0.url)\"" }.joined(separator: ", ") + "}" }
            if script == SafariBridge.windowAnchorScript(windowID: 7) || script == SafariBridge.windowAnchorScript(index: 1) { return "7\u{1D}\(current)" }
            let named = script.range(of: "tab [0-9]+ of window id 7", options: .regularExpression).map { script[$0].split(separator: " ")[1] }
            guard let tab = named.map({ Int($0) ?? 0 }) ?? (script.contains("document of window id 7") || script.contains("document of window 1") ? current : nil), tab <= pages.count else {
                throw SafariBrowserError.appleScriptFailed("execution error: (-1719)")
            }
            guard pages.indices.contains(tab - 1) else { throw SafariBrowserError.appleScriptFailed("execution error: (-1728)") }
            let page = pages[tab - 1]
            if let named = script.range(of: "does not contain \"[^\"]*\"", options: .regularExpression),
               !page.url.contains(String(script[named].split(separator: "\"")[1])) {
                throw SafariBrowserError.appleScriptFailed("execution error: SB_TARGET_CHANGED (9001)")
            }
            if script.contains("'RESTORED'") { lock.withLock { asked.append(tab) } }
            if let silent, silent.tab == tab, lock.withLock({ count }) >= silent.from { throw SafariBrowserError.processTimedOut(command: "x", seconds: 30) }
            defer { let n = lock.withLock { count += 1; return count }; after[n]?(pages) }
            return script.contains("do JavaScript") ? try page.respond(decomposes ? script.decomposedStringWithCanonicalMapping : script) : script.contains("source of") ? "source of \(page.url)" : page.url
        }
        func titles() -> [String?] { pages.map { $0.evaluate("document.title") } }
        func clicked() -> [String?] { pages.map { $0.evaluate("String(clicked)") } }
    }

    /// The lines about the title that the last run wrote.
    private var said: [String] = []

    /// With `clientIsGone` as the daemon runs it: before each script it asks whether somebody still wants it.
    private func run(_ args: [String], in world: World) async -> Error? {
        await run(in: world) {
            var command = try XCTUnwrap(try SafariBrowser.parseAsRoot(args) as? AsyncParsableCommand)
            try await command.run()
        }
    }

    @discardableResult
    private func run(in world: World, clientIsGone: @escaping @Sendable () -> Bool = { false }, _ body: () async throws -> Void) async -> Error? {
        let context = DaemonRequestContext(probe: { _ in .clear }, environment: [:], clientIsGone: clientIsGone)
        defer { said = context.diagnostics.filter { $0.contains("mark-tab") } }
        do {
            try await DaemonRequestContext.$current.withValue(context) {
                try await DaemonRequestContext.$appleScriptRunner.withValue({ try DaemonRequestContext.checkStillWanted(); return try world.respond($0) }, operation: body)
            }
            return nil
        } catch { return error }
    }

    private let away = "https://elsewhere.example/"
    private func world() -> World { World([("https://a.example/1", "One"), ("https://a.example/2", "Two")]) }
    private let click = ["click", "a", "--url", "a.example", "--first-match"]

    // spectra-scenario: tab-ownership-marker / The tab leaves the pattern while it is marked / no other tab gets the title
    func testNoOtherTabGetsTheTitle() async {
        for mode in ["--mark-tab", "--mark-tab-persist"] {
            for step in 1...(mode == "--mark-tab" ? 3 : 2) {  // mark, click, take off
                let world = world()
                world.after[step] = { $0[0].url = self.away; _ = $0[0].evaluate("document.title = 'Away'") }
                let error = await run(click + [mode], in: world)
                XCTAssertNil(error, "\(mode) \(step): the click went well, whatever became of the title")
                let titles = world.titles()
                XCTAssertEqual(titles[0], "Away", "\(mode) \(step)")
                XCTAssertTrue(titles[1] == "Two", "\(mode) \(step): \(titles)")
            }
        }
    }

    // spectra-scenario: tab-ownership-marker / The tab leaves the pattern while it is marked / the marker is taken off where it was put
    // spectra-scenario: tab-ownership-marker / navigation mid-operation triggers warning
    // spectra-scenario: tab-ownership-marker / idempotent unwrap when title still matches
    func testTheMarkerIsTakenOffTheTabItWasPutOn() async {
        // The address changes and the title does not, as a page does that changes its address by itself.
        let left = world(); left.after[2] = { $0[0].url = self.away }
        var error = await run(click + ["--mark-tab"], in: left)
        XCTAssertNil(error); XCTAssertEqual(left.titles(), ["One", "Two"]); XCTAssertEqual(said, [])
        // A tab before it closes: it is found by its address.
        let moved = World([("https://x.example/", "X"), ("https://a.example/1", "One")]); moved.after[2] = { _ in moved.close(1) }
        error = await run(["click", "a", "--url", "a.example", "--mark-tab"], in: moved)
        XCTAssertNil(error); XCTAssertEqual(moved.titles(), ["One"])
        // It goes elsewhere for good, and no other tab matches: the click went well all the same.
        let gone = World([("https://a.example/1", "One")]); gone.after[2] = { $0[0].url = self.away; _ = $0[0].evaluate("document.title = 'Away'") }
        error = await run(["click", "a", "--url", "a.example", "--mark-tab"], in: gone)
        XCTAssertNil(error, "the outcome is that of the click"); XCTAssertEqual(gone.titles(), ["Away"])
        XCTAssertEqual(said, ["[mark-tab: title changed during operation; original not restored]\n"])
        // Nothing happens to it.
        let still = world()
        error = await run(click + ["--mark-tab"], in: still)
        XCTAssertNil(error); XCTAssertEqual(still.titles(), ["One", "Two"]); XCTAssertEqual(still.clicked(), ["1", "0"]); XCTAssertEqual(said, [])
    }

    /// A window without a tab comes to the front between the mark and the click. The marked tab is still in its window, and
    /// its title is put back there. When it is gone, the line says so, and no other window is read.
    // spectra-scenario: tab-ownership-marker / ephemeral cleanup runs even on operation failure / another window comes to the front
    // spectra-scenario: tab-ownership-marker / ephemeral cleanup runs even on operation failure / the marked tab is gone
    // spectra-scenario: document-targeting / No tab in front / a marked tab that goes away
    func testAMarkedTabIsLookedForInItsWindowWhenNoTabIsInFront() async {
        for (gone, front) in [(false, "1 0"), (true, "1 0"), (true, "0")] {  // the last: its window was closed, and no other is there
            let world = World([("https://a.example/1", "One")]); world.emptyWindowComes = gone; world.emptyFront = front
            let error = await run(["click", "a", "--mark-tab"], in: world)
            XCTAssertEqual(error?.localizedDescription, SafariBrowserError.noTabInFront(windowIsOpen: front != "0").localizedDescription)
            XCTAssertEqual(world.titles(), gone ? [] : ["One"])
            XCTAssertEqual(world.asked, gone ? [] : [1])
            XCTAssertEqual(said, gone ? ["[mark-tab: title changed during operation; original not restored]\n"] : [])
            XCTAssertEqual(world.sent.filter { $0 == SafariBridge.frontTabCountScript }.count, 1, "it is asked once what is in front")
            XCTAssertFalse(world.sent.contains(SafariBridge.listAllWindowsScript), "the tabs of other windows are not read")
        }
    }

    /// What was left in the page of the tab that was marked tells which one it is, not its place, address or title.
    // spectra-scenario: tab-ownership-marker / The tab leaves the pattern while it is marked / it is told by what was left in it
    func testTheMarkedTabIsToldByWhatWasLeftInIt() async {
        let mark = "\u{200B}"
        // The tab before it closes, and another tab that matches comes to its place.
        let shifted = World([("https://x.example/", "X"), ("https://a.example/1", "One"), ("https://a.example/2", "Two")])
        shifted.after[2] = { _ in shifted.close(1) }
        var error = await run(click + ["--mark-tab"], in: shifted)
        XCTAssertNil(error); XCTAssertEqual(shifted.titles(), ["One", "Two"]); XCTAssertEqual(said, [])
        // The same, and the page changed its address: the place shows another tab, and it has neither its old address nor one that matches.
        let lost = World([("https://x.example/", "X"), ("https://a.example/1", "One"), ("https://b.example/2", "Two")])
        lost.after[2] = { $0[1].url = self.away; lost.close(1) }
        error = await run(["click", "a", "--url", "a.example", "--mark-tab"], in: lost)
        XCTAssertNil(error); XCTAssertEqual(lost.titles(), [mark + "One" + mark, "Two"]); XCTAssertEqual(said.count, 1)
        // It moved and shows another address that the pattern matches; and one that no pattern named moved with its address.
        for (args, address) in [(["--url", "a.example"], "https://a.example/other"), (["--window-id", "7", "--tab-in-window", "2"], "https://a.example/1")] {
            let moved = World([("https://x.example/", "X"), ("https://a.example/1", "One"), ("https://b.example/2", "Two")])
            moved.after[2] = { $0[1].url = address; moved.close(1) }
            error = await run(["click", "a", "--mark-tab"] + args, in: moved)
            XCTAssertNil(error); XCTAssertEqual(moved.titles(), ["One", "Two"], address); XCTAssertEqual(said, [])
        }
        // Another tab with the same title, which has a marker of its own, and comes to match alone.
        let twin = World([("https://a.example/1", "Dash"), ("https://a.example/2", mark + "Dash" + mark)])
        twin.after[2] = { $0[0].url = self.away }
        error = await run(click + ["--mark-tab"], in: twin)
        XCTAssertNil(error); XCTAssertEqual(twin.titles(), ["Dash", mark + "Dash" + mark]); XCTAssertEqual(said, [])
        // It had a marker before: it keeps it, and nothing is said.
        let kept = World([("https://a.example/1", mark + "One" + mark)])
        error = await run(["click", "a", "--url", "a.example", "--mark-tab"], in: kept)
        XCTAssertNil(error); XCTAssertEqual(kept.titles(), [mark + "One" + mark]); XCTAssertEqual(said, [])
        for world in [shifted, twin, kept] { XCTAssertTrue(world.pages.allSatisfy { $0.keys(withPrefix: "__sbr_").isEmpty }, "nothing stays in a page") }
    }

    /// The client leaves during the click and a tab before the marked one closes, so its place shows another tab that
    /// matches. The title is put back in the tab that was marked, not in the one that a lookup of the address would take.
    // spectra-scenario: persistent-daemon / A title that is put back after the client left / the marked tab moved
    func testTheMarkedTabThatMovedGetsItsTitleBackAfterTheClientLeft() async throws {
        final class Client: @unchecked Sendable { var gone = false }
        let client = Client(), world = World([("https://x.example/", "X"), ("https://a.example/1", "One"), ("https://a.example/2", "Two")])
        world.after[2] = { _ in world.close(1); client.gone = true }
        // The daemon runs the script itself, so it is there to put the title back. A `click` of its own is not, once it has ended.
        let request: [String: Any] = ["steps": [["cmd": "click", "args": ["a"]]], "targetArgs": ["--url", "a.example", "--first-match"], "markTab": "ephemeral"]
        let data = try JSONSerialization.data(withJSONObject: request)
        await run(in: world, clientIsGone: { client.gone }) { _ = try await DaemonDispatch.Handlers.execRunScript(paramsData: data) }
        XCTAssertEqual(world.titles(), ["One", "Two"]); XCTAssertEqual(world.clicked(), ["1", "0"])
        XCTAssertEqual(world.asked, [2, 1], "its place first, and then the tab with its address"); XCTAssertEqual(said, [])
    }

    // spectra-scenario: tab-ownership-marker / The tab leaves the pattern while it is marked / a title with accents
    func testATitleWithAccentsIsPutBackAsItWas() async {
        for title in ["Caf\u{E9}", "\u{30C7}\u{30FC}\u{30BF}", "\u{D55C}\u{AE00}"] {
            let world = World([("https://a.example/1", title)]); world.decomposes = true
            let error = await run(["click", "a", "--url", "a.example", "--mark-tab"], in: world)
            XCTAssertNil(error); XCTAssertEqual(said, [], title)
            XCTAssertEqual(world.titles().map { $0.map { Array($0.unicodeScalars) } }, [Array(title.unicodeScalars)], "each character as it was")
        }
    }

    // spectra-scenario: tab-ownership-marker / The tab leaves the pattern while it is marked / a tab that is not named by its address
    func testTheMarkerIsTakenOffWhenAnotherTabBecomesTheCurrentOne() async {
        for target in [["--window-id", "7"], []] {
            let world = world(); world.after[2] = { _ in world.current = 2 }   // the click opens the page in another tab
            let error = await run(["click", "a", "--mark-tab"] + target, in: world)
            XCTAssertNil(error, "\(target)"); XCTAssertEqual(world.titles(), ["One", "Two"], "\(target)"); XCTAssertEqual(said, [])
            XCTAssertEqual(world.asked, [1])
        }
    }

    // spectra-scenario: tab-ownership-marker / The tab leaves the pattern while it is marked / a page that does not answer
    func testAPageThatDoesNotAnswerIsAskedOnce() async {
        let world = world(); world.silent = (1, 2)
        let error = await run(click + ["--mark-tab"], in: world)
        XCTAssertNil(error, "the click was done"); XCTAssertEqual(world.asked, [1]); XCTAssertEqual(said.count, 1)
    }

    // spectra-scenario: document-targeting / The tab leaves the pattern before its source is read / the source of the named page
    func testTheSourceIsThatOfAPageThatMatches() async {
        // The address changes between the list of the windows and the read: the read checks it and looks once more.
        let expression = try! SafariBridge.UrlMatcher.regex(NSRegularExpression(pattern: "^https://a\\.example/"))
        for (matcher, second, fails) in [(SafariBridge.UrlMatcher.contains("a.example"), "https://a.example/2", false), (.contains("a.example"), "https://b.example/2", true),
                                         (expression, "https://a.example/2", false), (expression, "https://b.example/2", true)] {
            let world = World([("https://a.example/1", "One"), (second, "Two")])
            let context = DaemonRequestContext(probe: { _ in .clear }, environment: [:])
            var read: String?, thrown: Error?
            do {
                read = try await DaemonRequestContext.$current.withValue(context) {
                    try await DaemonRequestContext.$appleScriptRunner.withValue({ script in
                        let answer = try world.respond(script)
                        if script == SafariBridge.listAllWindowsScript { world.pages[0].url = self.away }
                        return answer
                    }) { try await SafariBridge.getCurrentSource(target: .urlMatch(matcher), firstMatch: true) }
                }
            } catch { thrown = error }
            XCTAssertEqual(read, fails ? nil : "source of https://a.example/2", "\(second)")
            guard fails else { continue }
            guard case .targetTabChanged = thrown as? SafariBrowserError else { return XCTFail("\(String(describing: thrown))") }
        }
    }
}
