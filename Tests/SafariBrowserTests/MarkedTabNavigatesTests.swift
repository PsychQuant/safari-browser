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
            let pages = self.pages
            if script == SafariBridge.listAllWindowsScript { return FakeEnumeration.sourceForm([.titledTabs(id: 7, profile: nil, urls: pages.map(\.url))]) }
            guard let found = script.range(of: "tab [0-9]+ of window id 7", options: .regularExpression),
                  let tab = script[found].split(separator: " ").dropFirst().first.flatMap({ Int($0) }), tab <= pages.count else {
                throw SafariBrowserError.appleScriptFailed("execution error: (-1719)")
            }
            let page = pages[tab - 1]
            if let named = script.range(of: "does not contain \"[^\"]*\"", options: .regularExpression),
               !page.url.contains(String(script[named].split(separator: "\"")[1])) {
                throw SafariBrowserError.appleScriptFailed("execution error: SB_TARGET_CHANGED (9001)")
            }
            defer { let n = lock.withLock { count += 1; return count }; after[n]?(pages) }
            return script.contains("do JavaScript") ? try page.respond(script) : "source of \(page.url)"
        }
        func titles() -> [String?] { pages.map { $0.evaluate("document.title") } }
        func clicked() -> [String?] { pages.map { $0.evaluate("String(clicked)") } }
    }

    /// The lines about the title that the last run wrote.
    private var said: [String] = []

    private func run(_ args: [String], in world: World) async -> Error? {
        let context = DaemonRequestContext(probe: { _ in .clear }, environment: [:])
        defer { said = context.diagnostics.filter { $0.contains("mark-tab") } }
        do {
            try await DaemonRequestContext.$current.withValue(context) {
                try await DaemonRequestContext.$appleScriptRunner.withValue({ try world.respond($0) }) {
                    var command = try XCTUnwrap(try SafariBrowser.parseAsRoot(args) as? AsyncParsableCommand)
                    try await command.run()
                }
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

    // spectra-scenario: document-targeting / The tab leaves the pattern before its source is read / the source of the named page
    func testTheSourceIsThatOfAPageThatMatches() async {
        // The address changes between the list of the windows and the read: the read checks it and looks once more.
        for (second, fails) in [("https://a.example/2", false), ("https://b.example/2", true)] {
            let world = World([("https://a.example/1", "One"), (second, "Two")])
            let context = DaemonRequestContext(probe: { _ in .clear }, environment: [:])
            var read: String?, thrown: Error?
            do {
                read = try await DaemonRequestContext.$current.withValue(context) {
                    try await DaemonRequestContext.$appleScriptRunner.withValue({ script in
                        let answer = try world.respond(script)
                        if script == SafariBridge.listAllWindowsScript { world.pages[0].url = self.away }
                        return answer
                    }) { try await SafariBridge.getCurrentSource(target: .urlMatch(.contains("a.example")), firstMatch: true) }
                }
            } catch { thrown = error }
            XCTAssertEqual(read, fails ? nil : "source of https://a.example/2", "\(second)")
            guard fails else { continue }
            guard case .targetTabChanged = thrown as? SafariBrowserError else { return XCTFail("\(String(describing: thrown))") }
        }
    }
}
