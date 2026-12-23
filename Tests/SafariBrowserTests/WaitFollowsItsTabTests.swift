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
                return FakeEnumeration.sourceForm(_windows.map { .titledTabs(id: $0.id, profile: $0.profile, urls: $0.urls) })
            }
            if let id = number("URL of every tab of window id [0-9]+", in: script) {
                guard let window = _windows.first(where: { $0.id == id }) else { throw gone }
                defer { read() }
                return "{" + window.urls.map(FakeEnumeration.quote).joined(separator: ", ") + "}"
            }
            if script.hasSuffix("return _v") { return "" }  // the question for the visibility
            let window: Window?, tab: Int?
            if let id = number("window id [0-9]+", in: script) {
                window = _windows.first { $0.id == id }; tab = number("tab [0-9]+ of", in: script)
            } else {
                let n = number("(of|document of) window [0-9]+", in: script) ?? 1
                window = n <= _windows.count ? _windows[n - 1] : nil; tab = number("tab [0-9]+ of window [0-9]+", in: script) == nil ? 1
                    : number("tab [0-9]+ of", in: script)
            }
            guard let window, let tab, tab >= 1, tab <= window.urls.count else { throw gone }
            let url = window.urls[tab - 1]
            for (check, passes) in [("does not contain", url.contains), ("is not equal to", { $0 == url })] as [(String, (String) -> Bool)] {
                guard let found = script.range(of: check + " \"[^\"]*\"", options: .regularExpression) else { continue }
                if !passes(String(script[found].split(separator: "\"")[1])) {
                    throw SafariBrowserError.appleScriptFailed("execution error: SB_TARGET_CHANGED (9001)")
                }
            }
            guard script.contains("do JavaScript") else { return url }
            defer { read() }
            _conditionsRunIn.append(url)
            return url.hasSuffix(holdsIn) ? "true|visible" : "|visible"
        }
    }

    private let z = "https://z.example/", a = "https://plaud.example/a", b = "https://plaud.example/b", y = "https://y.example/"

    /// Runs the wait on a clock that only its sleeps move. Nil when it ended well.
    /// The timeouts here are multiples of the 500 ms between polls: a rest below one nanosecond would never pass.
    private func run(_ args: [String], in world: World) async throws -> SafariBrowserError? {
        let context = DaemonRequestContext(probe: { _ in .clear }, environment: [:])
        let clock = WaitCommandRoundTripTests.VirtualClock()
        let command = try WaitCommand.parse(args)
        do {
            try await DaemonRequestContext.$current.withValue(context) {
                try await DaemonRequestContext.$appleScriptRunner.withValue({ try world.respond($0) }) {
                    try await command.run(sleep: { clock.advance(nanoseconds: $0) }, now: { clock.now })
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

    // spectra-scenario: wait / the condition runs in the tab that was resolved, or nowhere / the tab leaves the pattern
    func testATabThatLeavesThePatternFailsTheWaitAlsoWhenAnotherTabMatches() async throws {
        for urls in [[a, b], [a, y, b], [a, z]] {
            let world = World([(101, "P", urls)])
            world.after[2] = { $0[0].urls[0] = "https://login.example/" }
            assertChanged(try await run(watched + ["--first-match"], in: world), "\(urls)")
            XCTAssertEqual(world.conditionsRunIn, [a], "\(urls)")
            XCTAssertEqual(world.enumerations, 1, "\(urls)")
        }
    }

    // spectra-scenario: wait / the condition runs in the tab that was resolved, or nowhere / a tab before it closes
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

    // spectra-scenario: wait / the condition runs in the tab that was resolved, or nowhere / a change between the two reads
    func testAChangeBetweenTheListAndTheConditionRunsNothingInAnotherTab() async throws {
        let moved = World([(101, "P", [z, a, b])])
        moved.after[1] = { $0[0].urls.removeFirst() }
        assertTimeout(try await run(watched + ["--first-match"], in: moved), "moved")
        XCTAssertEqual(Set(moved.conditionsRunIn), [a])

        let left = World([(101, "P", [a, b])])
        left.after[1] = { $0[0].urls[0] = "https://login.example/" }
        assertChanged(try await run(watched + ["--first-match"], in: left), "left")
        XCTAssertEqual(left.conditionsRunIn, [])
    }

    func testANavigationWithinThePatternIsFollowed() async throws {
        let world = World([(101, "P", [a, y])])
        world.after[2] = { $0[0].urls[0] = "https://plaud.example/b" }
        let error = try await run(watched, in: world)
        XCTAssertNil(error, "the condition holds in the page that the tab went to")
        XCTAssertEqual(world.conditionsRunIn, [a, b])
    }

    // spectra-scenario: wait / the condition runs in the tab that was resolved, or nowhere / the tab closes
    func testATabThatClosesNamesNoOtherTab() async throws {
        let world = World([(101, "P", [a]), (102, "工作", [z, z])])
        world.after[2] = {
            $0[0].urls[0] = "https://login.example/"
            $0[1].urls = ["https://plaud.example/w1", "https://plaud.example/w2"]
        }
        let error = try await run(watched, in: world)
        assertChanged(error, "two tabs of another profile match by then")
        XCTAssertFalse(error?.localizedDescription.contains("plaud.example") ?? true, error?.localizedDescription ?? "")

        let closed = World([(101, "P", [a, y])])
        closed.after[2] = { $0.removeFirst() }
        assertChanged(try await run(watched, in: closed), "the window closed")
    }

    // MARK: - #480: Safari gives no id for the windows

    // spectra-scenario: wait / a window without an id / a window of a profile
    func testAWindowWithoutAnIDIsNotCountedTwice() async throws {
        let windows: [Window] = [(nil, "工作", ["https://w1.example/"]), (nil, "P", ["https://w2.example/"]), (nil, "P", ["https://w3.example/"])]
        for target in [["--window", "1"], [], ["--document", "1"], ["--window", "1", "--tab-in-window", "1"]] {
            for condition in [["--js", "window.ready"], ["--for-url", "w3.example"]] {
                let world = World(windows); world.holdsIn = "w3.example/"
                assertTimeout(try await run(condition + target + ["--profile", "P", "--timeout", "1000"], in: world), "\(condition) \(target): it holds in window 3 only")
                let first = World(windows); first.holdsIn = "w2.example/"
                let error = try await run([condition[0], condition[0] == "--js" ? "window.ready" : "w2.example"] + target + ["--profile", "P", "--timeout", "1000"], in: first)
                XCTAssertNil(error, "\(condition) \(target): it holds in the first window of P")
            }
        }
    }

    func testANumberWithinAProfileIsTurnedIntoSafarisOnce() async throws {
        let world = World([(nil, "工作", [z]), (nil, "P", [a, y]), (nil, "P", [b, y])])
        try await DaemonRequestContext.$appleScriptRunner.withValue({ try world.respond($0) }) {
            let target = try await SafariBridge.resolveToAnchoredTarget(.windowTab(window: 1, tabInWindow: 2), profile: "P")
            guard case .windowTab(let window, let tab) = target else { return XCTFail("\(target)") }
            XCTAssertEqual([window, tab], [2, 2], "the first window of P is window 2 of Safari")
        }
        XCTAssertEqual(world.enumerations, 1)
    }

    // spectra-scenario: wait / a window without an id / a tab named by its URL
    func testATabNamedByItsURLIsRefusedWithoutAWindowID() async throws {
        for profile in [[], ["--profile", "P"]] {
            for condition in [["--js", "window.ready"], ["--for-url", "/b"]] {
                let world = World([(nil, "P", [a, b])])
                let error = try await run(condition + ["--url", "plaud.example/a", "--timeout", "1000"] + profile, in: world)
                guard case .tabCannotBeFollowed(let pattern) = error else { return XCTFail("\(condition) \(profile): \(String(describing: error))") }
                XCTAssertTrue(pattern.contains("plaud.example/a"), pattern)
                XCTAssertTrue(error?.localizedDescription.contains("--window N --tab-in-window M") ?? false)
                XCTAssertEqual(world.conditionsRunIn, [])
            }
        }
    }

    // MARK: - #481: a condition that cannot run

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
