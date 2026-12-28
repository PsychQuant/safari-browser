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
        /// Another window, without a tab, comes to the front once it was read which tab is in front. With `true`, that is
        /// window 7 itself, whose tabs are gone.
        var emptyWindowComes: Bool?
        var emptyInFront = false
        /// What Safari then says is in front: a window without a tab, or no window at all.
        var emptyFront = "1 0"
        /// The second tab becomes the current one once it was read which one is.
        var switchesAfterTheAnchor = false
        /// The second tab becomes the current one before the first script that is bound to the one which was.
        var switchesBeforeTheScript = false
        /// Safari does not say the id of a window and its current tab.
        var hidesTheAnchor = false
        /// Window 7 is of this profile, and window 9 of another one is in front of it, with a page that is sent nothing.
        var profile: String?
        /// What was sent for window 9 or for the window in front, which it is with a profile.
        private(set) var strayed: [String] = []
        /// Everything that was sent.
        private(set) var sent: [String] = []
        /// The code that is sent goes through `osascript`, which takes composed characters apart.
        var decomposes = false
        /// This page is still loading: it runs no script, and Safari answers nothing.
        var loading: FakePage?
        /// What happens once the windows were listed for the first time.
        var afterTheList: (([FakePage]) -> Void)?
        /// Safari gives no window an id, and the profile has another window behind window 2, which is this one.
        var hidesTheIDs = false
        /// The list has no ids, and Safari says one when it is asked for the window afterwards.
        var saysTheIDWhenAsked = false
        /// The page of this tab does not answer from this script on.
        var silent: (tab: Int, from: Int)?
        /// The click closes this tab, and Safari answers it with "no such tab". The page that was clicked is kept.
        var closesUnderItsClick: Int?
        private(set) var closed: FakePage?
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
            if hidesTheIDs {
                if script == SafariBridge.listAllWindowsScript {
                    defer { afterTheList?(self.pages); afterTheList = nil }
                    return FakeEnumeration.sourceForm([.titledTabs(id: nil, profile: "Home", urls: ["https://home.example/"]), .titledTabs(id: nil, profile: profile, urls: self.pages.map(\.url)),
                                                       .titledTabs(id: nil, profile: profile, urls: ["https://behind.example/"])])
                }
                if script.contains("id of window") { return saysTheIDWhenAsked ? "7\u{1D}1" : "missing value" }
                guard script.contains("window 2") else { lock.withLock { strayed.append(script) }; return "" }
                guard self.pages.indices.contains(current - 1) else { throw SafariBrowserError.appleScriptFailed("execution error: Can’t get window 2. Invalid index. (-1719)") }
                let page = self.pages[current - 1]
                try checkTheAddress(of: page, as: script)
                defer { let n = lock.withLock { count += 1; return count }; after[n]?(self.pages) }
                return script.contains("do JavaScript") ? try page.respond(script) : page.url
            }
            if script == SafariBridge.tabAnchorScript(windowIndex: 1), profile == nil { return "7\u{1D}\(self.pages.count)" }
            if script == SafariBridge.frontTabCountScript { return emptyInFront ? emptyFront : "1 \(self.pages.count)" }
            if emptyInFront, script.contains("window 1") { throw SafariBrowserError.appleScriptFailed("execution error: (-1728)") }
            if hidesTheAnchor, script.contains("index of current tab of window id _id") { throw SafariBrowserError.appleScriptFailed("execution error: (-1728)") }
            if profile != nil, script != SafariBridge.listAllWindowsScript, script.contains("window id 9") || script.contains("window 1") || script.contains("front window") {
                lock.withLock { strayed.append(script) }
                return script == SafariBridge.windowAnchorScript(index: 1) ? "9\u{1D}1" : ""
            }
            if switchesAfterTheAnchor, script == SafariBridge.windowAnchorScript(index: 1) { defer { current = 2 }; return "7\u{1D}1" }
            if let gone = emptyWindowComes, script == SafariBridge.windowAnchorScript(index: 1) {
                defer { emptyInFront = true; if gone { lock.withLock { _pages = [] } } }
                return "7\u{1D}\(current)"
            }
            let pages = self.pages
            if script == SafariBridge.listAllWindowsScript {
                defer { afterTheList?(pages); afterTheList = nil }
                let mine = FakeEnumeration.Window.titledTabs(id: 7, profile: profile, urls: pages.map(\.url))
                return FakeEnumeration.sourceForm(profile == nil ? [mine] : [.titledTabs(id: 9, profile: "Home", urls: ["https://home.example/"]), mine])
            }
            if script == SafariBridge.tabURLsScript(windowID: 7), pages.isEmpty { throw SafariBrowserError.appleScriptFailed("execution error: (-1728)") }
            if script == SafariBridge.tabURLsScript(windowID: 7) { return "{" + pages.map { "\"\($0.url)\"" }.joined(separator: ", ") + "}" }
            if script == SafariBridge.windowAnchorScript(windowID: 7) || script == SafariBridge.windowAnchorScript(index: 1) { return "7\u{1D}\(current)" }
            if switchesBeforeTheScript, script.contains("(index of current tab of _w) is not") { current = 2 }
            let named = script.range(of: "tab [0-9]+ of (window id 7|_w)", options: .regularExpression).map { script[$0].split(separator: " ")[1] }
            if script.contains("(index of current tab of _w) is not"), !pages.isEmpty, !script.contains("is not \(current) then") {
                throw SafariBrowserError.appleScriptFailed("execution error: SB_TARGET_CHANGED (9001)")
            }
            guard let tab = named.map({ Int($0) ?? 0 }) ?? (script.contains("document of window id 7") || script.contains("document of window 1") ? current : nil), tab <= pages.count else {
                throw SafariBrowserError.appleScriptFailed("execution error: (-1719)")
            }
            guard pages.indices.contains(tab - 1) else { throw SafariBrowserError.appleScriptFailed("execution error: (-1728)") }
            let page = pages[tab - 1]
            try checkTheAddress(of: page, as: script)
            if script.contains("'RESTORED'") { lock.withLock { asked.append(tab) } }
            if loading === page, script.contains("do JavaScript") { return "" }
            if let silent, silent.tab == tab, lock.withLock({ count }) >= silent.from { throw SafariBrowserError.processTimedOut(command: "x", seconds: 30) }
            if closesUnderItsClick == tab, script.contains(".click()") {
                _ = try page.respond(script); closed = page; closesUnderItsClick = nil; close(tab)
                throw SafariBrowserError.appleScriptFailed("execution error: Can’t get tab \(tab) of window id 7. (-1728)")
            }
            defer { let n = lock.withLock { count += 1; return count }; after[n]?(pages) }
            return script.contains("do JavaScript") ? try page.respond(decomposes ? script.decomposedStringWithCanonicalMapping : script) : script.contains("source of") ? "source of \(page.url)" : page.url
        }
        private func checkTheAddress(of page: FakePage, as script: String) throws {
            if let named = script.range(of: "does not contain \"[^\"]*\"", options: .regularExpression),
               !page.url.contains(String(script[named].split(separator: "\"")[1])) {
                throw SafariBrowserError.appleScriptFailed("execution error: SB_TARGET_CHANGED (9001)")
            }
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
                if step == 1 {   // #545: it is not clicked in the other tab that matches
                    guard case .markedTabGone(let named) = error as? SafariBrowserError else { return XCTFail("\(mode): \(String(describing: error))") }
                    XCTAssertEqual(named, "it matched a.example")
                } else { XCTAssertNil(error, "\(mode) \(step): the click went well, whatever became of the title") }
                XCTAssertEqual(world.clicked(), [step == 1 ? "0" : "1", "0"], "\(mode) \(step)")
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

    /// #545: the click goes to the tab that was marked, or nowhere.
    // spectra-scenario: tab-ownership-marker / where the click goes / where the click goes
    func testTheClickGoesToTheTabThatWasMarked() async {
        let urls = [("https://x.example/", "X"), ("https://a.example/1", "One"), ("https://a.example/2", "Two")], byURL = ["--url", "a.example", "--first-match"]
        let byNumber = ["--window-id", "7", "--tab-in-window", "2"], byWindow = ["--window-id", "7"]
        let cases: [(name: String, target: [String], change: @Sendable (World, [FakePage]) -> Void, titles: [String], clicked: [String?])] = [
            ("a tab before it closes", byURL, { world, _ in world.close(1) }, ["One", "Two"], ["1", "0"]),
            ("a tab before it closes", byNumber, { world, _ in world.close(1) }, ["One", "Two"], ["1", "0"]),
            ("another page that matches", byURL, { $1[1].url = "https://a.example/other" }, ["X", "One", "Two"], ["0", "1", "0"]),
            // A document and a window that are named by their numbers: that tab is marked and clicked (#570).
            ("a tab before it closes", ["--document", "2"], { world, _ in world.close(1) }, ["One", "Two"], ["1", "0"]),
            ("a tab before it closes", ["--window", "1", "--tab-in-window", "2"], { world, _ in world.close(1) }, ["One", "Two"], ["1", "0"]),
            ("another tab becomes the current one", byWindow, { world, _ in world.current = 3 }, ["X", "One", "Two"], ["0", "1", "0"]),
            ("another tab becomes the current one", [], { world, _ in world.current = 3 }, ["X", "One", "Two"], ["0", "1", "0"]),
            ("it leaves the pattern", byURL, { $1[1].url = self.away }, ["X", "One", "Two"], ["0", "0", "0"]),
            ("it closes", byURL, { world, _ in world.close(2) }, ["X", "Two"], ["0", "0"]),
            ("it closes", byNumber, { world, _ in world.close(2) }, ["X", "Two"], ["0", "0"]),
            ("it closes", byWindow, { world, _ in world.close(2) }, ["X", "Two"], ["0", "0"]),
        ]
        for mode in ["--mark-tab", "--mark-tab-persist"] {
            for (name, target, change, titles, clicked) in cases {
                let world = World(urls), what = "\(mode) \(target): \(name)"; world.current = 2
                world.after[1] = { change(world, $0) }
                let error = await run(["click", "a", mode] + target, in: world)
                XCTAssertEqual(world.clicked(), clicked, what)
                let went = clicked.contains("1")
                if went { XCTAssertNil(error, what) } else {
                    switch error as? SafariBrowserError {
                    case .markedTabGone(let named): XCTAssertTrue(named.contains(target == byURL ? "it matched a.example" : "window id 7"), "\(what): \(named)")
                    default: XCTFail("\(what): \(String(describing: error))")
                    }
                }
                // That the clicked tab is the one that was marked shows where the marker stays.
                if mode == "--mark-tab-persist", went { XCTAssertEqual(world.titles(), zip(titles, clicked).map { $1 == "1" ? "\u{200B}\($0)\u{200B}" : $0 }, what) }
                if mode == "--mark-tab" {
                    XCTAssertEqual(world.titles(), titles, what)
                    XCTAssertEqual(said.count, name == "it closes" ? 1 : 0, what)
                }
                if went || mode == "--mark-tab" { XCTAssertTrue(world.pages.allSatisfy { $0.keys(withPrefix: "__sbr_").isEmpty }, "\(what): nothing stays in a page") }
                // The other tabs are never listed for a tab that has gone, and the target is looked up once.
                XCTAssertEqual(world.sent.filter { $0 == SafariBridge.listAllWindowsScript }.count, target == byURL || target.first == "--document" ? 1 : 0, what)
            }
        }
        // The last tab closes, so that nothing is at its place: that is no reason to list the tabs of every window.
        for mode in ["--mark-tab", "--mark-tab-persist"] {
            let last = World(Array(urls.prefix(2))), what = "\(mode): the last tab closes"; last.current = 2
            last.after[1] = { _ in last.close(2) }
            let error = await run(["click", "a", mode] + byNumber, in: last)
            guard case .markedTabGone = error as? SafariBrowserError else { return XCTFail("\(what): \(String(describing: error))") }
            XCTAssertEqual(last.clicked(), ["0"], what)
            XCTAssertFalse(last.sent.contains(SafariBridge.listAllWindowsScript), what)
            // The only tab closes, and its window with it. Without a flag there is nothing in front then, and it is not asked what is.
            for target in [byWindow, []] {
                let only = World([("https://a.example/1", "One")]); only.after[1] = { _ in only.close(1); only.emptyInFront = target.isEmpty; only.emptyFront = "0" }
                let gone = await run(["click", "a", mode] + target, in: only)
                guard case .markedTabGone(let named) = gone as? SafariBrowserError else { return XCTFail("\(mode) \(target): \(String(describing: gone))") }
                XCTAssertTrue(named.contains("window id 7"), named)
                XCTAssertEqual(said, mode == "--mark-tab" ? ["[mark-tab: title changed during operation; original not restored]\n"] : [], "\(target)")
                XCTAssertFalse(only.sent.contains(SafariBridge.listAllWindowsScript), "\(target): the tabs of other windows are not read")
            }
        }
        // It moves and changes its address: nothing says that it is the marked tab, so it is not clicked.
        for mode in ["--mark-tab", "--mark-tab-persist"] {
            let moved = World(urls); moved.after[1] = { $0[1].url = "https://a.example/other"; moved.close(1) }
            let error = await run(["click", "a", mode] + byNumber, in: moved)
            guard case .markedTabGone = error as? SafariBrowserError else { return XCTFail("\(mode): \(String(describing: error))") }
            XCTAssertEqual(moved.clicked(), ["0", "0"], mode); XCTAssertEqual(moved.titles(), ["\u{200B}One\u{200B}", "Two"], mode)
            XCTAssertEqual(said.count, mode == "--mark-tab" ? 1 : 0, mode)
        }
        // The same address, and another document: nothing tells that this is the page that was marked.
        for mode in ["--mark-tab", "--mark-tab-persist"] {
            let reloaded = world(); reloaded.after[1] = { $0[0].replaceDocument(); _ = $0[0].evaluate("var clicked = 0; var document = { title: 'One', querySelector: function(){ return { click: function(){ clicked++; } }; } };") }
            let error = await run(click + [mode], in: reloaded)
            guard case .markedTabGone(let named) = error as? SafariBrowserError else { return XCTFail("\(mode): \(String(describing: error))") }
            XCTAssertEqual(named, "it matched a.example", mode)
            XCTAssertEqual(reloaded.clicked(), ["0", "0"], mode); XCTAssertEqual(said.count, mode == "--mark-tab" ? 1 : 0, mode)
        }
    }

    /// A tab that is still loading runs no script and answers nothing. That is no click, and the marked tab is looked for on.
    // spectra-scenario: tab-ownership-marker / where the click goes / a tab that gives no answer
    func testATabThatAnswersNothingWasNotClicked() async {
        let urls = [("https://x.example/", "X"), ("https://a.example/1", "One"), ("https://a.example/2", "Two")]
        for mode in ["--mark-tab", "--mark-tab-persist"] {
            for target in [["--url", "a.example", "--first-match"], ["--window-id", "7", "--tab-in-window", "2"], ["--window-id", "7"], []] {
                let world = World(urls), what = "\(mode) \(target)"; world.current = 2
                world.after[1] = { world.loading = $0[1] }
                let error = await run(["click", "a", mode] + target, in: world)
                XCTAssertEqual(world.clicked(), ["0", "0", "0"], what)
                XCTAssertTrue(error?.localizedDescription.contains("gave no answer") == true && error?.localizedDescription.contains("it is not known whether this was done") == true, "\(what): \(String(describing: error))")
                // The tab before it closes, and one that is still loading comes to its place.
                let moved = World(urls); moved.current = 2
                moved.after[1] = { moved.loading = $0[2]; moved.close(1) }
                let found = await run(["click", "a", mode] + target, in: moved)
                XCTAssertNil(found, what); XCTAssertEqual(moved.clicked(), ["1", "0"], what)
            }
        }
    }

    /// The tab gives no answer to the mark: it has none, so nothing is clicked and no title is put back. The steps of
    /// `exec --mark-tab` run all the same, since one of them can wait for the page.
    // spectra-scenario: tab-ownership-marker / where the click goes / a tab that is still loading when it is to be marked
    func testATabThatIsStillLoadingIsNotMarked() async throws {
        for mode in ["--mark-tab", "--mark-tab-persist"] {
            let world = world(); world.loading = world.pages[0]
            let error = await run(click + [mode], in: world)
            XCTAssertTrue(error?.localizedDescription.contains("gave no answer when it was to be marked") == true && error?.localizedDescription.contains("so nothing was done") == true, "\(mode): \(String(describing: error))")
            XCTAssertEqual(world.clicked(), ["0", "0"], mode); XCTAssertEqual(world.titles(), ["One", "Two"], mode); XCTAssertEqual(said, [], mode)
        }
        for mode in [TargetOptions.MarkTabMode.ephemeral, .persist] {
            let world = world(), context = DaemonRequestContext(probe: { _ in .clear }, environment: [:]); world.loading = world.pages[0]
            let results = try await DaemonRequestContext.$current.withValue(context) {
                try await DaemonRequestContext.$appleScriptRunner.withValue({ try world.respond($0) }) {
                    try await SafariBridge.markTabIfRequested(target: .frontWindow, mode: mode) { () async throws -> String in "results" }
                }
            }
            XCTAssertEqual(results, "results"); XCTAssertEqual(world.titles(), ["One", "Two"])
            XCTAssertEqual(context.diagnostics, ["[mark-tab: the tab gave no answer, as one that is still loading does; its title was not marked]\n"])
        }
    }

    /// What the page says about a selector that it does not take is the error, and not that the element was clicked.
    // spectra-scenario: tab-ownership-marker / where the click goes / a selector that is not valid
    func testASelectorThatThePageRefusesIsAnError() async {
        for mode in ["--mark-tab", "--mark-tab-persist"] {
            let world = world(); _ = world.pages[0].evaluate("document.querySelector = function() { throw new SyntaxError('not a valid selector'); }")
            let error = await run(["click", "a[", "--url", "a.example", "--first-match", mode], in: world)
            guard case .appleScriptFailed(let text) = error as? SafariBrowserError else { return XCTFail("\(mode): \(String(describing: error))") }
            XCTAssertEqual(text, "JavaScript error: SyntaxError: not a valid selector")
            XCTAssertEqual(world.clicked(), ["0", "0"]); XCTAssertEqual(said, [])
            XCTAssertEqual(world.titles()[0], mode == "--mark-tab" ? "One" : "\u{200B}One\u{200B}")
        }
    }

    /// The tab leaves the pattern before it is marked: another one that matches is taken, once more, and that one is
    /// marked and clicked.
    // spectra-scenario: tab-ownership-marker / where the click goes / the tab leaves the pattern before it is marked
    func testATabThatLeavesThePatternBeforeTheMarkIsLookedUpOnceMore() async {
        let world = world(); world.afterTheList = { $0[0].url = self.away }
        let error = await run(click + ["--mark-tab"], in: world)
        XCTAssertNil(error); XCTAssertEqual(world.clicked(), ["0", "1"]); XCTAssertEqual(world.titles(), ["One", "Two"]); XCTAssertEqual(said, [])
        XCTAssertEqual(world.sent.filter { $0 == SafariBridge.listAllWindowsScript }.count, 2)
        XCTAssertEqual(world.sent.filter { $0.contains("querySelector") }.count, 1, "the click goes to that one at once")
    }

    /// The mark of a script that the daemon runs is put on the tab that `--url` names, and taken off it.
    // spectra-scenario: tab-ownership-marker / daemon-routed exec --mark-tab restores the title
    func testAScriptThatTheDaemonRunsMarksTheTabOfTheURLFlag() async throws {
        let world = World([("https://x.example/", "X"), ("https://a.example/1", " One ")]); world.pages.forEach { $0.transport = .daemon }
        var during: [String?] = []
        world.after[1] = { during = $0.map { $0.evaluate("document.title") } }
        let envelope: [String: Any] = ["steps": [], "targetArgs": ["--url", "a.example"], "maxSteps": 100, "markTab": "ephemeral"]
        let data = try JSONSerialization.data(withJSONObject: envelope), context = DaemonRequestContext(probe: { _ in .clear }, environment: [:])
        _ = try await DaemonRequestContext.$current.withValue(context) {
            try await DaemonRequestContext.$appleScriptRunner.withValue({ try world.respond($0) }) { try await DaemonDispatch.Handlers.execRunScript(paramsData: data) }
        }
        XCTAssertEqual(during, ["X", "\u{200B} One \u{200B}"]); XCTAssertEqual(world.titles(), ["X", " One "]); XCTAssertEqual(context.diagnostics, [])
    }

    /// The click closes its tab, and Safari answers that click itself with "no such tab". It cannot be told from a tab that
    /// had closed before, so the command fails; its error says both, and no other tab is clicked (#570).
    // spectra-scenario: tab-ownership-marker / where the click goes / Safari answers the click with "no such tab"
    func testAClickThatSafariAnswersWithNoSuchTabSaysWhatIsKnown() async throws {
        for mode in ["--mark-tab", "--mark-tab-persist"] {
            for target in [["--url", "a.example/1"], ["--window-id", "7", "--tab-in-window", "1"], ["--window-id", "7"]] {
                let world = world(), what = "\(mode) \(target)"; world.closesUnderItsClick = 1
                let error = await run(["click", "a", mode] + target, in: world)
                guard case .markedTabGone = error as? SafariBrowserError else { return XCTFail("\(what): \(String(describing: error))") }
                XCTAssertTrue(error?.localizedDescription.contains("It can have been clicked itself, when the click closed it or took it away.") == true, what)
                XCTAssertEqual(try XCTUnwrap(world.closed).evaluate("String(clicked)"), "1", what); XCTAssertEqual(world.clicked(), ["0"], what)
            }
        }
    }

    /// #531: the click closes its tab, the only one. It went well, and so did the steps of `exec --mark-tab`.
    // spectra-scenario: tab-ownership-marker / navigation mid-operation triggers warning / the click closes the tab
    func testAClickThatClosesTheOnlyTabWentWell() async throws {
        let line = ["[mark-tab: title changed during operation; original not restored]\n"]
        for target in [[], ["--window-id", "7"], ["--url", "a.example"]] {
            let world = World([("https://a.example/1", "One")]); world.after[2] = { _ in world.close(1) }
            let error = await run(["click", "a", "--mark-tab"] + target, in: world)
            XCTAssertNil(error, "\(target)"); XCTAssertEqual(said, line, "\(target)")
        }
        // A step of the daemon's `exec` does it: what the step answered comes back.
        let world = World([("https://a.example/1", "One")]), context = DaemonRequestContext(probe: { _ in .clear }, environment: [:])
        world.pages[0].transport = .daemon; world.after[2] = { _ in world.close(1) }
        let envelope: [String: Any] = ["steps": [["cmd": "click", "args": ["a"]]], "targetArgs": [String](), "maxSteps": 100, "markTab": "ephemeral"]
        let data = try JSONSerialization.data(withJSONObject: envelope)
        let reply = try await DaemonRequestContext.$current.withValue(context) {
            try await DaemonRequestContext.$appleScriptRunner.withValue({ try world.respond($0) }) { try await DaemonDispatch.Handlers.execRunScript(paramsData: data) }
        }
        let results = try XCTUnwrap((JSONSerialization.jsonObject(with: reply) as? [String: Any])?["results"] as? String)
        let steps = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(results.utf8)) as? [[String: Any]])
        XCTAssertEqual(steps.count, 1, results); XCTAssertEqual(steps.first?["status"] as? String, "ok", results)
        XCTAssertEqual(context.diagnostics, line)
    }

    /// #555: which tab is in front is read before anything is written. A window without a tab that comes to the front then
    /// changes nothing. When it is that window whose tabs are gone, nothing is marked.
    // spectra-scenario: tab-ownership-marker / ephemeral cleanup runs even on operation failure / another window comes to the front
    // spectra-scenario: tab-ownership-marker / ephemeral cleanup runs even on operation failure / the tab is gone before it is marked
    func testTheTabInFrontIsSettledBeforeItIsMarked() async {
        for mode in ["--mark-tab", "--mark-tab-persist"] {
            let world = World([("https://a.example/1", "One")]); world.emptyWindowComes = false
            var error = await run(["click", "a", mode], in: world)
            XCTAssertNil(error, mode); XCTAssertEqual(world.clicked(), ["1"]); XCTAssertEqual(said, [])
            XCTAssertEqual(world.titles(), [mode == "--mark-tab" ? "One" : "\u{200B}One\u{200B}"])
            let gone = World([("https://a.example/1", "One")]); gone.emptyWindowComes = true
            error = await run(["click", "a", mode], in: gone)
            guard case .anchoredTargetChanged(let named) = error as? SafariBrowserError else { return XCTFail("\(String(describing: error))") }
            XCTAssertTrue(named.contains("front window's current tab (window id 7 tab 1"), named); XCTAssertEqual(said, [])
            for one in [world, gone] { XCTAssertFalse(one.sent.contains(SafariBridge.listAllWindowsScript), "the tabs of other windows are not read") }
            // Another tab becomes the current one before the mark: neither is marked.
            let switched = self.world(), other = ["click", "a", mode]
            switched.switchesAfterTheAnchor = true
            error = await run(other, in: switched)
            guard case .anchoredTargetChanged = error as? SafariBrowserError else { return XCTFail("\(String(describing: error))") }
            XCTAssertEqual(switched.titles(), ["One", "Two"]); XCTAssertEqual(switched.clicked(), ["0", "0"]); XCTAssertEqual(said, [])
        }
    }

    /// Safari does not say the id of the window: at the next step another tab can be at that position, so nothing is marked
    /// and nothing clicked. The steps of `exec --mark-tab` run all the same.
    // spectra-scenario: tab-ownership-marker / where the click goes / a window without an id
    // spectra-scenario: js-execution / Safari gives no id for the windows of a profile / a click
    func testATabOfAWindowWithoutAnIdIsNotMarked() async throws {
        let targets: [(args: [String], profile: String?)] = [([], nil), (["--window", "1"], nil), ([], "Work"), (["--window", "1"], "Work"), (["--url", "a.example"], "Work"), (["--document", "1"], "Work"), (["--url", "a.example"], nil), (["--document", "2"], nil)]
        func world(_ profile: String?, listed: Bool = false) -> World {
            let world = World([("https://a.example/1", "One")]); world.profile = profile; world.hidesTheIDs = profile != nil || listed; world.hidesTheAnchor = true
            return world
        }
        for mode in ["--mark-tab", "--mark-tab-persist"] {
            for (args, profile) in targets {
                let listed = args.first == "--url" || args.first == "--document", one = world(profile, listed: listed), what = "\(mode) \(args) \(profile ?? "")", all = ["click", "a", mode] + args + (profile.map { ["--profile", $0] } ?? [])
                let error = await run(all, in: one)
                XCTAssertTrue(error?.localizedDescription.contains("Safari did not say which window or tab this is, so it was not marked and nothing was done") == true, "\(what): \(String(describing: error))")
                XCTAssertEqual(one.clicked(), ["0"], what); XCTAssertEqual(one.titles(), ["One"], what); XCTAssertEqual(said, [], what); XCTAssertEqual(one.strayed, [], what)
                // Without a marker it is clicked, by its position. The number of its window is not counted within the profile
                // a second time, which would be the window behind it (#573).
                let plain = world(profile, listed: listed), clicked = await run(all.filter { $0 != mode }, in: plain)
                XCTAssertNil(clicked, what); XCTAssertEqual(plain.clicked(), ["1"], what); XCTAssertEqual(plain.strayed, [], what)
            }
        }
        // An id that is said only afterwards can be that of another window: it is not taken.
        for args in [["--url", "a.example"], ["--document", "2"]] {
            let one = world(nil, listed: true); one.saysTheIDWhenAsked = true
            let error = await run(["click", "a", "--mark-tab"] + args, in: one)
            XCTAssertTrue(error?.localizedDescription.contains("Safari did not say which window") == true, "\(args): \(String(describing: error))")
            XCTAssertEqual(one.clicked(), ["0"], "\(args)"); XCTAssertEqual(one.titles(), ["One"], "\(args)")
        }
        // What is not there has the error that it has without a marker.
        for front in ["1 0", "0"] {
            let none = world(nil); none.emptyInFront = true; none.emptyFront = front
            let error = await run(["click", "a", "--mark-tab"], in: none)
            XCTAssertEqual(error?.localizedDescription, SafariBrowserError.noTabInFront(windowIsOpen: front != "0").localizedDescription)
        }
        for mode in [TargetOptions.MarkTabMode.ephemeral, .persist] {
            let one = world(nil), context = DaemonRequestContext(probe: { _ in .clear }, environment: [:])
            let results = try await DaemonRequestContext.$current.withValue(context) {
                try await DaemonRequestContext.$appleScriptRunner.withValue({ try one.respond($0) }) {
                    try await SafariBridge.markTabIfRequested(target: .frontWindow, mode: mode) { () async throws -> String in "results" }
                }
            }
            XCTAssertEqual(results, "results"); XCTAssertEqual(one.titles(), ["One"])
            XCTAssertEqual(context.diagnostics, ["[mark-tab: Safari did not say which window or tab this is; its title was not marked]\n"])
        }
    }

    /// #534: with a profile alone, the tab is the current one of the window of that profile, also when a link opens in
    /// another tab. The window of another profile, which is in front, is asked for nothing.
    // spectra-scenario: tab-ownership-marker / The tab leaves the pattern while it is marked / a tab that is not named by its address
    func testWithAProfileAloneTheMarkerIsTakenOffInItsWindow() async {
        for (mode, titles) in [("--mark-tab", ["One", "Two"]), ("--mark-tab-persist", ["\u{200B}One\u{200B}", "Two"])] {
            let world = world(); world.profile = "Work"; world.after[2] = { _ in world.current = 2 }
            let error = await run(["click", "a", mode, "--profile", "Work"], in: world)
            XCTAssertNil(error, mode); XCTAssertEqual(world.titles(), titles, mode); XCTAssertEqual(world.clicked(), ["1", "0"]); XCTAssertEqual(said, [])
            XCTAssertEqual(world.strayed, [], mode); XCTAssertEqual(world.asked, mode == "--mark-tab" ? [1] : [], "the tab that is in front now is not asked")
            // Its window is not the one in front, and the error does not say that it is.
            let closes = self.world(); closes.profile = "Work"; closes.after[1] = { _ in closes.close(1) }
            let lost = await run(["click", "a", mode, "--profile", "Work"], in: closes)
            guard case .markedTabGone(let named) = lost as? SafariBrowserError else { return XCTFail("\(mode): \(String(describing: lost))") }
            XCTAssertEqual(named, "the current tab of the front window of profile \"Work\" (window id 7 tab 1 at command start)")
            // A window that is named by its id has to be of the profile. In another one nothing is marked or clicked.
            let other = self.world(); other.profile = "Work"
            let refused = await run(["click", "a", mode, "--window-id", "7", "--profile", "Home"], in: other)
            XCTAssertNotNil(refused, mode); XCTAssertEqual(other.titles(), ["One", "Two"], mode); XCTAssertEqual(other.clicked(), ["0", "0"], mode)
        }
    }

    /// With `--profile` alone, a command that is bound to the current tab names the window of that profile when the tab
    /// changed: another window can be in front of it.
    // spectra-scenario: document-targeting / A tab that changed under a profile / another window in front
    func testTheErrorOfATabThatChangedNamesTheWindowOfTheProfile() async {
        for command in [["js", "1"], ["wait", "--js", "true"], ["wait", "--for-url", "a.example"]] {
            for (profile, named) in [("Work", "the current tab of the front window of profile \"Work\""), (nil, "the front window's current tab")] {
                let world = world(); world.profile = profile; world.switchesBeforeTheScript = true
                let error = await run(command + (profile.map { ["--profile", $0] } ?? []), in: world)
                guard case .anchoredTargetChanged(let target) = error as? SafariBrowserError else { XCTFail("\(command) \(profile ?? ""): \(String(describing: error))"); continue }
                XCTAssertEqual(target, named + " (window id 7 tab 1 at command start)", "\(command)")
                XCTAssertFalse(error?.localizedDescription.contains("loaded") == true, "\(command): that is said of a marked tab only")
                XCTAssertEqual(world.strayed, [], "\(command)")
            }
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
