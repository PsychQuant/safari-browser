import Foundation
import JavaScriptCore
import XCTest
@testable import SafariBrowser

/// #475, #480: the tab that `wait` watches while tabs close, move and navigate. A wait ends well only for the tab it
/// was given: otherwise the caller goes on as if that page were ready, and nothing says that it was another one.
final class WaitFollowsItsTabTests: XCTestCase, @unchecked Sendable {
    typealias Window = (id: Int?, profile: String, urls: [String])

    /// A Safari whose windows change between two reads. The checks of the URL that a script makes are made, on the tab
    /// that it names.
    final class World: @unchecked Sendable {
        private let lock = NSLock()
        private var _windows: [Window]
        private var _conditionsRunIn: [String] = []
        private var _enumerations = 0
        private var reads = 0
        /// Changes the windows after the Nth read of a poll: the list of URLs, or the condition.
        var after: [Int: @Sendable (inout [Window]) -> Void] = [:]
        /// Changes the windows after the Nth list of all windows.
        var afterList: [Int: @Sendable (inout [Window]) -> Void] = [:]
        private var _pages: [String] = []
        /// The URL of each page that was read by itself: its address, the condition, or whether it is hidden.
        var pages: [String] { lock.withLock { _pages } }
        /// What each page says about whether it is hidden, with the answer to the condition.
        var state = "visible"
        /// Every condition runs into the time limit of its script.
        var hangs = false
        /// The windows have ids, and Safari does not say which of their tabs is the current one.
        var currentTabIsUnreadable = false
        /// Whether the condition is one that Safari can run.
        var parses = true
        private var _askedForVisibility: [String] = []
        /// The URL of each tab that was asked, by itself, whether it is hidden.
        var askedForVisibility: [String] { lock.withLock { _askedForVisibility } }
        private var lookups = 0
        private var _lookupsBeforeTheQuestion: [Int] = []
        /// For each such question: how many windows were looked up by their number after the poll before it.
        var lookupsBeforeTheQuestion: [Int] { lock.withLock { _lookupsBeforeTheQuestion } }
        private var _diagnosed = 0
        /// How often a script that ran out of time was followed by the question about its tab.
        var diagnosed: Int { lock.withLock { _diagnosed } }
        func diagnose() -> String { lock.withLock { _diagnosed += 1 }; return "" }
        /// The page where the condition holds, by the end of its URL.
        var holdsIn = "/b"

        init(_ windows: [Window]) { _windows = windows }
        /// The URL of each tab that the condition ran in.
        var conditionsRunIn: [String] { lock.withLock { _conditionsRunIn } }
        var enumerations: Int { lock.withLock { _enumerations } }

        private func number(_ pattern: String, in script: String) -> Int? {
            script.range(of: pattern, options: .regularExpression)
                .flatMap { script[$0].split(whereSeparator: { !$0.isNumber }).last }.flatMap { Int($0) }
        }

        private func read() { reads += 1; after[reads]?(&_windows) }

        func respond(_ script: String) throws -> String {
            lock.lock(); defer { lock.unlock() }
            let gone = SafariBrowserError.appleScriptFailed("execution error: Invalid index. (-1719)")
            if script == SafariBridge.listAllWindowsScript {
                _enumerations += 1
                defer { afterList[_enumerations]?(&_windows) }
                return FakeEnumeration.sourceForm(_windows.map { .titledTabs(id: $0.id, profile: $0.profile, urls: $0.urls) })
            }
            if let id = number("URL of every tab of window id [0-9]+", in: script) {
                guard let window = _windows.first(where: { $0.id == id }) else { throw gone }
                defer { read() }
                return "{" + window.urls.map(FakeEnumeration.quote).joined(separator: ", ") + "}"
            }
            if script.contains("(_id as text)") {  // the id and the current tab, or the number of tabs: no page is read
                let named = number("id of window [0-9]+", in: script).map { $0 <= _windows.count ? _windows[$0 - 1] : nil }
                    ?? number("set _id to [0-9]+", in: script).flatMap { id in _windows.first { $0.id == id } }
                guard !currentTabIsUnreadable, let named, let id = named.id else { throw gone }
                return "\(id)\u{1D}\(script.contains("count of tabs") ? named.urls.count : 1)"
            }
            if let n = number("to get id of window [0-9]+", in: script) {  // no page is read here either
                lookups += 1
                guard n <= _windows.count, let id = _windows[n - 1].id else { throw gone }
                return String(id)
            }
            let window: Window?, tab: Int?
            if let id = number("window id [0-9]+", in: script) {
                window = _windows.first { $0.id == id }
                tab = number("tab [0-9]+ of", in: script) ?? (script.contains("document of window id") ? 1 : nil)
            } else {
                let n = number("(of|document of) window [0-9]+", in: script) ?? 1
                window = n <= _windows.count ? _windows[n - 1] : nil; tab = number("tab [0-9]+ of window [0-9]+", in: script) == nil ? 1
                    : number("tab [0-9]+ of", in: script)
            }
            guard let window, let tab, tab >= 1, tab <= window.urls.count else { throw gone }
            let url = window.urls[tab - 1]
            _pages.append(url)
            defer { lookups = 0 }
            if script.hasSuffix("return _v") { _askedForVisibility.append(url); _lookupsBeforeTheQuestion.append(lookups); return "" }
            if let found = script.range(of: "does not contain \"[^\"]*\"", options: .regularExpression),
               !url.contains(String(script[found].split(separator: "\"")[1])) {
                throw SafariBrowserError.appleScriptFailed("execution error: SB_TARGET_CHANGED (9001)")
            }
            guard script.contains("do JavaScript") else { defer { read() }; return url }
            if hangs { throw SafariBrowserError.processTimedOut(command: "osascript -e " + script, seconds: 30) }
            defer { read() }
            _conditionsRunIn.append(url)
            let answer = !parses ? "" : url.hasSuffix(holdsIn) ? "true|" + state : "|" + state
            return script.contains("set _u to URL of") ? url + "\u{1D}" + answer : answer
        }
    }

    private let z = "https://z.example/", a = "https://plaud.example/a", b = "https://plaud.example/b", y = "https://y.example/"

    /// Runs the wait on a clock that only its sleeps move. Nil when it ended well.
    /// The timeouts here are multiples of the 500 ms between polls: a rest below one nanosecond would never pass.
    private func run(_ args: [String], in world: World,
                     probe: @escaping @Sendable (BlockingDialogGate.WindowKey) -> BlockingDialogState = { _ in .clear }) async throws -> SafariBrowserError? {
        let context = DaemonRequestContext(probe: probe, environment: [:])
        let clock = WaitCommandRoundTripTests.VirtualClock()
        let command = try WaitCommand.parse(args)
        do {
            try await DaemonRequestContext.$current.withValue(context) {
                try await DaemonRequestContext.$appleScriptRunner.withValue({ try world.respond($0) }) {
                    // Asked after a script that ran out of time, past the runner above: it would reach the real Safari.
                    try await BackgroundTabDiagnostics.$query.withValue({ _ in world.diagnose() }) {
                        try await command.run(sleep: { clock.advance(nanoseconds: $0) }, now: { clock.now })
                    }
                }
            }
            return nil
        } catch { return try XCTUnwrap(error as? SafariBrowserError, "\(error)") }
    }

    private func assertChanged(_ error: SafariBrowserError?, _ why: String, file: StaticString = #filePath, line: UInt = #line) {
        guard case .anchoredTargetChanged(let target) = error else {
            return XCTFail("\(why): \(String(describing: error))", file: file, line: line)
        }
        XCTAssertTrue(target.contains("plaud"), target, file: file, line: line)
    }

    private func assertTimeout(_ error: SafariBrowserError?, _ why: String, file: StaticString = #filePath, line: UInt = #line) {
        guard case .timeout = error else { return XCTFail("\(why): \(String(describing: error))", file: file, line: line) }
    }

    private let watched = ["--js", "window.ready", "--url", "plaud", "--timeout", "2000"]

    // MARK: - #475: wait --js and a tab named by its URL

    // spectra-scenario: wait / the wait stays with the tab that was resolved / the tab leaves the pattern
    func testATabThatLeavesThePatternFailsTheWaitAlsoWhenAnotherTabMatches() async throws {
        for urls in [[a, b], [a, y, b], [a, z]] {
            let world = World([(101, "P", urls)])
            world.after[2] = { $0[0].urls[0] = "https://login.example/" }
            assertChanged(try await run(watched + ["--first-match"], in: world), "\(urls)")
            XCTAssertEqual(world.conditionsRunIn, [a], "\(urls)")
            XCTAssertEqual(world.enumerations, 1, "\(urls)")
        }
    }

    // spectra-scenario: wait / the wait stays with the tab that was resolved / a tab before it closes
    func testATabThatMovedIsFollowedAndNotTheOneInItsPlace() async throws {
        let world = World([(101, "P", [z, a, b])])
        world.after[2] = { $0[0].urls.removeFirst() }
        assertTimeout(try await run(watched + ["--first-match"], in: world), "the condition holds in b only")
        XCTAssertGreaterThanOrEqual(world.conditionsRunIn.count, 3)
        XCTAssertEqual(Set(world.conditionsRunIn), [a])
        XCTAssertEqual(world.enumerations, 1, "one listing for the whole wait, also after the tab moved")

        let ready = World([(101, "P", [z, a, b])])
        ready.after[2] = { $0[0].urls.removeFirst() }; ready.after[4] = { $0[0].urls[0] = "https://plaud.example/a?ready" }; ready.holdsIn = "a?ready"
        let error = try await run(watched + ["--first-match"], in: ready)
        XCTAssertNil(error, "the condition held in the tab that moved")
    }

    // spectra-scenario: wait / the wait stays with the tab that was resolved / a change between the two reads
    func testAnAnswerOfAnotherTabDoesNotCount() async throws {
        let moved = World([(101, "P", [z, a, b])])
        moved.after[1] = { $0[0].urls.removeFirst() }
        assertTimeout(try await run(watched + ["--first-match"], in: moved), "b answered once, in the place of a")
        XCTAssertEqual(moved.conditionsRunIn.filter { $0 == b }.count, 1)
        XCTAssertGreaterThanOrEqual(moved.conditionsRunIn.filter { $0 == a }.count, 2)

        let left = World([(101, "P", [a, b])])
        left.after[1] = { $0[0].urls[0] = "https://login.example/" }
        let gone = try await run(watched + ["--first-match"], in: left)
        assertChanged(gone, "left")
        XCTAssertTrue(gone?.localizedDescription.contains("went to a URL outside the pattern") ?? false, gone?.localizedDescription ?? "")
        XCTAssertEqual(left.conditionsRunIn, [])

        let last = World([(101, "P", [z, a])])
        last.after[1] = { $0[0].urls.removeFirst() }; last.holdsIn = "/a"
        let error = try await run(watched, in: last)
        XCTAssertNil(error, "its old place is gone, and it is found in the new one")
    }

    // spectra-scenario: wait / the wait stays with the tab that was resolved / an address that keeps changing
    func testAnAddressThatKeepsChangingWithinThePatternDoesNotEndTheWait() async throws {
        let world = World([(101, "P", [a, y])]); world.holdsIn = "#9"
        for n in 1...30 { world.after[n] = { $0[0].urls[0] = "https://plaud.example/a#\(min(n, 9))" } }
        let error = try await run(watched, in: world)
        XCTAssertNil(error, "each poll found another address, until it stood still")
    }

    // spectra-scenario: wait / the wait stays with the tab that was resolved / the address is not sent along
    func testTheAddressOfThePageIsNotInTheErrorOfATimeout() async throws {
        let world = World([(101, "P", ["https://plaud.example/cb?code=SECRET"])]); world.hangs = true
        let error = try await run(watched, in: world)
        guard case .processTimedOut = error else { return XCTFail(String(describing: error)) }
        XCTAssertFalse(error?.localizedDescription.contains("SECRET") ?? true)
        XCTAssertEqual(world.diagnosed, 1, "the question about the background tab went to the stand-in")
    }

    /// AppleScript has no regular expressions: the pattern is checked just before the script, and the answer of another
    /// page still does not count.
    // spectra-scenario: wait / the wait stays with the tab that was resolved / a regular expression
    func testWithARegularExpressionAnAnswerOfAnotherPageDoesNotCountEither() async throws {
        let world = World([(101, "P", [z, a, b])])
        world.after[1] = { $0[0].urls.removeFirst() }
        assertTimeout(try await run(["--js", "window.ready", "--url-regex", "plaud.example/[ab]", "--first-match", "--timeout", "2000"], in: world), "b answered once")
        XCTAssertEqual(world.conditionsRunIn.filter { $0 == b }.count, 1)

        let left = World([(101, "P", [z, a, b])])
        left.after[1] = { $0[0].urls[1] = "https://login.example/" }
        assertChanged(try await run(["--js", "window.ready", "--url-regex", "plaud.example/[ab]", "--first-match", "--timeout", "2000"], in: left), "left")
        XCTAssertEqual(left.conditionsRunIn, [])
    }

    func testABlockingDialogOnTheWindowEndsTheWait() async throws {
        let world = World([(101, "P", [a, b])])
        let error = try await run(watched + ["--first-match"], in: world, probe: { _ in .present(.init(message: "Leave?", buttons: ["OK"])) })
        guard case .javaScriptDialogBlocking = error else { return XCTFail(String(describing: error)) }
        XCTAssertEqual(world.conditionsRunIn, [])
    }

    func testANavigationWithinThePatternIsFollowed() async throws {
        let world = World([(101, "P", [a, y])])
        world.after[2] = { $0[0].urls[0] = "https://plaud.example/b" }
        let error = try await run(watched, in: world)
        XCTAssertNil(error, "the condition holds in the page that the tab went to")
        XCTAssertEqual(world.conditionsRunIn, [a, b])
    }

    // spectra-scenario: wait / the wait stays with the tab that was resolved / the tab closes
    func testATabThatClosesNamesNoOtherTab() async throws {
        for closes in [{ $0[0].urls.removeFirst() }, { $0.removeFirst() }] as [@Sendable (inout [Window]) -> Void] {
            let world = World([(101, "P", [a, y]), (102, "工作", [z, z])])
            world.after[2] = {
                $0[1].urls = ["https://plaud.example/w1", "https://plaud.example/w2"]
                closes(&$0)
            }
            let error = try await run(watched, in: world)
            assertChanged(error, "two tabs of another profile match by then")
            XCTAssertFalse(error?.localizedDescription.contains("plaud.example") ?? true, error?.localizedDescription ?? "")
            XCTAssertEqual(world.conditionsRunIn, [a])
        }
    }

    // MARK: - #480: Safari gives no id for the windows

    private func assertRefused(_ error: SafariBrowserError?, _ world: World, naming name: String, _ why: String, line: UInt = #line) {
        guard case .windowCannotBeFollowed(let target) = error else { return XCTFail("\(why): \(String(describing: error))", line: line) }
        XCTAssertTrue(target.contains(name), target, line: line)
        XCTAssertTrue(error?.localizedDescription.contains("--window N alone") ?? false, line: line)
        XCTAssertEqual(world.pages, [], why, line: line)
    }

    // spectra-scenario: wait / a window without an id / a window of a profile
    func testAWindowOfAProfileIsRefusedWithoutAnID() async throws {
        for (target, name) in [(["--window", "1"], "window 1"), ([], "the front window"), (["--document", "1"], "document 1"), (["--window", "1", "--tab-in-window", "1"], "window 1 tab 1")] {
            for condition in [["--js", "window.ready"], ["--for-url", "w3.example"]] {
                let world = World([(nil, "工作", ["https://w1.example/"]), (nil, "P", ["https://w2.example/"]), (nil, "P", ["https://w3.example/"])])
                let error = try await run(condition + target + ["--profile", "P", "--timeout", "1000"], in: world)
                assertRefused(error, world, naming: name + " in the profile \"P\"", "\(condition) \(target)")
            }
        }
    }

    /// The window has an id, so it stays the same one; which of its tabs is the current one is seen afresh at each poll.
    func testAWindowOfAProfileIsWatchedByItsIDWhenItsCurrentTabCannotBeRead() async throws {
        for target in [["--window", "1"], []] {
            for condition in [["--js", "window.ready"], ["--for-url", "w2.example/done"]] {
                let world = World([(101, "工作", ["https://w1.example/"]), (102, "P", ["https://w2.example/"])])
                world.currentTabIsUnreadable = true; world.holdsIn = "w2.example/done"
                // The page moves on, and the windows change places: neither loses the window.
                world.after[1] = { $0[1].urls = ["https://w2.example/done"]; $0.swapAt(0, 1) }
                let error = try await run(condition + target + ["--profile", "P", "--timeout", "2000"], in: world)
                XCTAssertNil(error, "\(condition) \(target)")
                XCTAssertEqual(world.pages, ["https://w2.example/", "https://w2.example/done"], "\(condition) \(target)")
            }
        }
    }

    /// The question for the visibility at the end goes to the same place as the polls: to look the window
    /// up first has a limit of its own, which would come on top of the 2 s of the question.
    func testTheQuestionAtTheEndLooksNothingUp() async throws {
        for (target, page) in [([], "https://w1.example/"), (["--window", "2"], "https://w2.example/")] {
            let world = World([(nil, "工作", ["https://w1.example/"]), (nil, "P", ["https://w2.example/"])])
            let error = try await run(["--for-url", "/never", "--timeout", "1000"] + target, in: world)
            assertTimeout(error, "\(target)")
            XCTAssertEqual(world.askedForVisibility, [page], "\(target)")
            XCTAssertEqual(world.enumerations, 0, "\(target)")
            XCTAssertEqual(world.lookupsBeforeTheQuestion, [0], "\(target)")
        }
    }

    // spectra-scenario: wait / a window without an id / the other window has one
    func testATabOfAProfileIsLookedUpOnce() async throws {
        // The first window of P is window 2 of Safari, and the second window of P is window 3, which has an id.
        for tab in ["1", "2"] {
            for target in [["--window", "1", "--tab-in-window", tab], ["--document", tab]] {
                for condition in [["--js", "window.ready"], ["--for-url", "w3.example"]] {
                    let world = World([(nil, "工作", ["https://w1.example/", y]), (nil, "P", ["https://w2.example/", y]), (303, "P", ["https://w3.example/", "https://w3.example/"])])
                    world.holdsIn = "w3.example/"
                    let error = try await run(condition + target + ["--profile", "P", "--timeout", "1000"], in: world)
                    assertRefused(error, world, naming: "\"P\"", "\(condition) \(target)")
                    XCTAssertEqual(world.enumerations, 1, "\(condition) \(target)")
                }
            }
        }
        let known = World([(101, "工作", ["https://w1.example/"]), (102, "P", [y, "https://w2.example/"])]); known.holdsIn = "w2.example/"
        let error = try await run(["--js", "window.ready", "--window", "1", "--tab-in-window", "2", "--profile", "P", "--timeout", "1000"], in: known)
        XCTAssertNil(error, "with an id the tab is read")
    }

    // spectra-scenario: wait / a window without an id / a tab named by its URL
    func testATabNamedByItsURLIsRefusedWithoutAWindowID() async throws {
        for profile in [[], ["--profile", "P"]] {
            for condition in [["--js", "window.ready"], ["--for-url", "/b"]] {
                let world = World([(nil, "P", [a, b])])
                let error = try await run(condition + ["--url", "plaud.example/a", "--timeout", "1000"] + profile, in: world)
                assertRefused(error, world, naming: "plaud.example/a", "\(condition) \(profile)")
            }
        }
    }

    // spectra-scenario: wait / a window without an id / a tab named by its place
    func testATabNamedByItsPlaceIsRefusedWithoutAWindowID() async throws {
        for (target, name) in [(["--window", "1", "--tab-in-window", "1"], "window 1 tab 1"), (["--window", "1", "--tab-in-window", "2"], "window 1 tab 2"),
                               (["--document", "1"], "document 1"), (["--document", "2"], "document 2")] {
            for condition in [["--js", "window.ready"], ["--for-url", "plaud"]] {
                let world = World([(nil, "P", [a, b])])
                let error = try await run(condition + target + ["--timeout", "1000"], in: world)
                assertRefused(error, world, naming: name, "\(condition) \(target)")
            }
        }
    }

    // spectra-scenario: wait / a window without an id / a document while the order of the windows changes
    func testADocumentIsLookedUpOnce() async throws {
        for condition in [["--js", "window.ready"], ["--for-url", "/b"]] {
            let world = World([(nil, "P", [a, z]), (102, "P", [y, b])])
            world.afterList[1] = { $0.swapAt(0, 1) }
            let error = try await run(condition + ["--document", "2", "--timeout", "1000"], in: world)
            assertRefused(error, world, naming: "document 2", "\(condition)")
            XCTAssertEqual(world.enumerations, 1, "\(condition)")
        }
    }

    // spectra-scenario: wait / a window without an id / the current tab
    func testTheCurrentTabOfAWindowIsReadWithoutAnID() async throws {
        for (target, page) in [([], "w1.example"), (["--window", "2"], "w2.example")] {
            for condition in [["--js", "window.ready"], ["--for-url", page]] {
                let world = World([(nil, "工作", ["https://w1.example/"]), (nil, "P", ["https://w2.example/"])]); world.holdsIn = page + "/"
                let error = try await run(condition + target + ["--timeout", "1000"], in: world)
                XCTAssertNil(error, "\(condition) \(target)")
            }
        }
    }

    // spectra-scenario: wait / a window without an id / the order of the windows changes
    func testAWindowNumberIsCountedAfreshWithoutAnID() async throws {
        for condition in [["--js", "window.ready"], ["--for-url", "w1.example"]] {
            let world = World([(nil, "工作", ["https://w1.example/"]), (nil, "P", ["https://w2.example/"])]); world.holdsIn = "w1.example/"
            world.after[1] = { $0.swapAt(0, 1) }
            let error = try await run(condition + ["--window", "2", "--timeout", "2000"], in: world)
            XCTAssertNil(error, "\(condition)")
            XCTAssertEqual(world.pages, ["https://w2.example/", "https://w1.example/"], "\(condition): the change came after the first poll")
            if condition[0] == "--js" { XCTAssertEqual(world.conditionsRunIn, world.pages, "the condition ran in both") }
        }
    }

    // spectra-scenario: wait / a window without an id / the window closes
    func testAWindowNumberThatIsGoneListsNoTabs() async throws {
        for condition in [["--js", "window.ready"], ["--for-url", "never"]] {
            let world = World([(nil, "工作", ["https://w1.example/secret"]), (nil, "P", ["https://w2.example/"])]); world.holdsIn = "never"
            world.after[1] = { $0.removeLast() }
            let error = try await run(condition + ["--window", "2", "--timeout", "2000"], in: world)
            guard case .anchoredTargetChanged(let target) = error else { XCTFail("\(condition): \(String(describing: error))"); continue }
            XCTAssertEqual(target, "the current tab of window 2")
            XCTAssertFalse(error?.localizedDescription.contains("w1.example") ?? true)
        }
        // Nothing was read yet: the number is wrong, and the list helps to correct it.
        let never = try await run(["--js", "window.ready", "--window", "5", "--timeout", "1000"], in: World([(nil, "P", [a])]))
        guard case .documentNotFound = never else { return XCTFail(String(describing: never)) }
    }

    // MARK: - #481: a condition that cannot run

    /// The page that is asked whether it is hidden is the one the wait watched last, not the one in its first place.
    func testTheVisibilityIsAskedOfTheTabThatWasFollowed() async throws {
        let world = World([(101, "P", [z, a, y])]); world.parses = false
        world.after[1] = { $0[0].urls.removeFirst() }
        assertTimeout(try await run(watched, in: world), "never answered")
        XCTAssertEqual(world.askedForVisibility, [a])
    }

    /// An answer that does not count says nothing about whether the watched page is hidden either.
    func testAnAnswerThatDoesNotCountDoesNotSayThatThePageIsHidden() async throws {
        let world = World([(101, "P", [a, y])]); world.state = "hidden"
        for n in 1...9 { world.after[n] = { $0[0].urls[0] = "https://plaud.example/a#\(n)" } }
        guard case .timeout(_, let hidden, _) = try await run(["--js", "window.ready", "--url", "plaud", "--timeout", "500"], in: world) else { return XCTFail() }
        XCTAssertFalse(hidden)
        XCTAssertEqual(world.askedForVisibility.count, 1, "the page is asked once more, since no answer counted")
    }

    /// The note about a condition that was never answered: one answer that did not count does not take it away, and a
    /// page that answers from ever new addresses does not get it.
    func testOnlyAConditionThatNeverRanIsCalledUnanswered() async throws {
        for (parses, unanswered) in [(false, true), (true, false)] {
            let world = World([(101, "P", [a, y])]); world.parses = parses
            for n in 1...40 { world.after[n] = { $0[0].urls[0] = "https://plaud.example/a#\(n)" } }
            guard case .timeout(_, _, let noted) = try await run(watched, in: world) else { return XCTFail("\(parses)") }
            XCTAssertEqual(noted, unanswered)
        }
    }

    // spectra-scenario: wait / a condition that cannot run / a comment at the end
    func testACommentAtTheEndOfTheConditionDoesNotBreakIt() throws {
        for (condition, answer) in [("window.ready", "true|visible"), ("window.ready // done", "true|visible"), ("!window.ready // done", "|visible")] {
            let page = try XCTUnwrap(JSContext())
            page.evaluateScript("var window = { ready: 1 }, document = { visibilityState: 'visible' }")
            XCTAssertEqual(page.evaluateScript(WaitCommand.pollScript(condition))?.toString(), answer, condition)
        }
    }

    // spectra-scenario: wait / a condition that cannot run / the condition is empty
    func testAnEmptyConditionIsRefusedAtOnce() {
        for flag in ["--js", "--for-url"] {
            for value in ["", " \n"] {
                XCTAssertThrowsError(try WaitCommand.parse([flag, value])) {
                    XCTAssertTrue(WaitCommand.fullMessage(for: $0).contains("\(flag) is empty"), WaitCommand.fullMessage(for: $0))
                }
            }
        }
    }
}
