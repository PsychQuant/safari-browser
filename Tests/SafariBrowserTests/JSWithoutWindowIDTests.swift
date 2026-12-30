import ArgumentParser
import XCTest
@testable import SafariBrowser

/// #482: Safari gives no id for the windows. A target within a profile is then a number of Safari's own, and counting
/// it within the profile once more names another window.
final class JSWithoutWindowIDTests: XCTestCase, @unchecked Sendable {
    /// Windows of 工作, P and P, each with two tabs that show one page. A page runs the code it is sent.
    private final class World: @unchecked Sendable {
        let pages = (1...3).map { n in
            let page = FakePage(); page.url = "https://w\(n).example/"; return page
        }
        private let lock = NSLock()
        private var _named: [Int] = []
        /// The number of the window that each script named, the lists of all windows left out.
        var named: [Int] { lock.withLock { _named } }

        func respond(_ script: String) throws -> String {
            if script == SafariBridge.listAllWindowsScript {
                return FakeEnumeration.sourceForm(zip(["工作", "P", "P"], pages).map { .titledTabs(id: nil, profile: $0, urls: [$1.url, $1.url]) })
            }
            guard let found = script.range(of: "window [0-9]+", options: .regularExpression),
                  let n = Int(script[found].dropFirst("window ".count)) else {
                throw SafariBrowserError.appleScriptFailed("execution error: no window in the script (-2753)")
            }
            lock.withLock { _named.append(n) }
            // Safari has no id to give for any window.
            guard !script.contains("id of window") else { throw SafariBrowserError.appleScriptFailed("execution error: (-1728)") }
            return script.contains("do JavaScript") ? try pages[n - 1].respond(script) : pages[n - 1].url
        }
    }

    private func run(_ command: some AsyncParsableCommand, in world: World) async throws {
        var command = command
        try await DaemonRequestContext.$current.withValue(DaemonRequestContext(probe: { _ in .clear }, environment: [:])) {
            try await DaemonRequestContext.$appleScriptRunner.withValue({ try world.respond($0) }) { try await command.run() }
        }
    }

    // spectra-scenario: js-execution / Safari gives no id for the windows of a profile / the window the code runs in
    func testTheCodeRunsInTheWindowThatWasResolvedWithinTheProfile() async throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("js-482-\(UUID().uuidString)").path
        defer { try? FileManager.default.removeItem(atPath: file) }
        let targets: [(flags: [String], window: Int)] = [
            (["--window", "1"], 2), (["--window", "2"], 3), ([], 2), (["--window", "1", "--tab-in-window", "2"], 2), (["--window", "2", "--tab-in-window", "1"], 3),
            (["--document", "2"], 2), (["--url", "w2.example", "--first-match"], 2),
        ]
        for (flags, window) in targets {
            for form in [[], ["--large"], ["--output", file]] {
                let world = World(), what = "\(flags) \(form)"
                try await run(try JSCommand.parse(["(__count(), 'x')"] + form + flags + ["--profile", "P"]), in: world)
                XCTAssertEqual(world.pages.map(\.executions), (1...3).map { $0 == window ? 1 : 0 }, what)
                XCTAssertEqual(Set(world.named), [window], "\(what): every read of the address and of the result as well")
            }
        }
        XCTAssertEqual(try String(contentsOfFile: file, encoding: .utf8), "x")
    }

    /// #510: the other commands, which resolve the target and may look a tab up again, and the steps of a script in the
    /// daemon. The window that was found within the profile is not counted within it once more.
    // spectra-scenario: document-targeting / A window without an id is not counted within the profile twice / every command and step
    func testNoOtherCommandCountsTheWindowWithinTheProfileTwice() async throws {
        let commands: [[String]] = [["click", "a"], ["fill", "a", "x"], ["type", "a", "x"], ["press", "Enter"], ["reload"], ["back"],
                                    ["storage", "local", "get", "k"], ["get", "text"], ["get", "url"], ["get", "title"], ["snapshot"], ["scroll", "down"]]
        let targets: [(flags: [String], window: Int)] = [(["--document", "2"], 2), (["--window", "1"], 2), (["--window", "2"], 3), (["--url", "w2.example", "--first-match"], 2)]
        for args in commands {
            for (flags, window) in targets {
                let world = World(), what = (args + flags).joined(separator: " ")
                let command = try SafariBrowser.parseAsRoot(args + flags + ["--profile", "P"])
                // Only where the scripts go matters: the page of this fake has no element and no storage.
                if let command = command as? any AsyncParsableCommand { try? await run(command, in: world) }
                XCTAssertEqual(Set(world.named.suffix(1)), [window], what)
                XCTAssertFalse(world.named.contains { $0 != window && $0 != 1 }, "\(what): \(world.named)")
            }
        }
        for (cmd, args) in [("click", ["a"]), ("fill", ["a", "x"]), ("type", ["a", "x"]), ("press", ["Enter"]), ("storage local get", ["k"]), ("get url", []), ("get text", []), ("js", ["1"])] {
            for (flags, window) in targets {
                let world = World()
                try await DaemonRequestContext.$current.withValue(DaemonRequestContext(probe: { _ in .clear }, environment: [:])) {
                    try await DaemonRequestContext.$appleScriptRunner.withValue({ try world.respond($0) }) {
                        _ = try? await InProcessStepDispatcher().dispatch(cmd: cmd, args: args, sharedTargetArgs: flags + ["--profile", "P"])
                    }
                }
                XCTAssertEqual(Set(world.named), [window], "\(cmd) \(flags)")
            }
        }
    }
}
