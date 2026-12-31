import Darwin
import XCTest
@testable import SafariBrowser

/// #242: a request whose client is gone starts nothing more. The caller sees an unknown outcome and may run the script
/// again; a daemon that went on with the first one would do its side effects twice.
final class DaemonGoneClientTests: XCTestCase {
    /// Opened once; every wait after that returns at once. It does not notice a cancellation, as a script in Safari.
    private actor Gate {
        private var isOpen = false
        private var waiting: [CheckedContinuation<Void, Never>] = []
        func wait() async { if !isOpen { await withCheckedContinuation { waiting.append($0) } } }
        func open() { isOpen = true; waiting.forEach { $0.resume() }; waiting = [] }
    }

    /// Records the steps; the first one waits for the gate and then fails, which `onError: continue` allows.
    private final class Steps: StepDispatcher, @unchecked Sendable {
        private let lock = NSLock()
        private var _started: [String] = []
        private let gate: Gate, entered: XCTestExpectation
        init(gate: Gate, entered: XCTestExpectation) { self.gate = gate; self.entered = entered }
        var started: [String] { lock.withLock { _started } }
        func dispatch(cmd: String, args: [String], sharedTargetArgs: [String]) async throws -> String {
            let first = lock.withLock { _started.append(args.first ?? cmd); return _started.count == 1 }
            if first {
                entered.fulfill()
                await gate.wait()
                // The script goes on after a failed step here; only the cancellation can stop it.
                throw ScriptDispatchError.invalidCondition("the first step fails")
            }
            return ""
        }
    }

    private func withServer(_ body: (DaemonServer.Instance, String) async throws -> Void) async throws {
        let path = "/tmp/gone-\(UUID().uuidString.prefix(8)).sock"
        defer { unlink(path) }
        let server = DaemonServer.Instance()
        try await server.start(socketPath: path)
        do { try await body(server, path) } catch { await server.stop(); throw error }
        await server.stop()
    }

    /// True when it became so within 30 seconds; the limit is for a machine that is busy.
    private func eventually(_ condition: () async -> Bool) async -> Bool {
        for _ in 0..<3000 {
            if await condition() { return true }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return false
    }

    /// Runs three steps, of which the first is still running when `leave` is called with the client's socket.
    private func run(_ leave: (Int32, Gate) async -> Void, then check: (DaemonServer.Instance, String, Gate, Steps, Finished) async throws -> Void) async throws {
        try await withServer { server, path in
            let gate = Gate(), entered = expectation(description: "the first step runs"), finished = Finished()
            let steps = Steps(gate: gate, entered: entered)
            await server.register("fixture.script") { _ in
                do {
                    let results = try await ScriptInterpreter(dispatcher: steps).run(
                        source: #"[{"cmd":"js","args":["1"],"onError":"continue"},{"cmd":"js","args":["2"]},{"cmd":"js","args":["3"]}]"#,
                        target: try TargetOptions.parse([]))
                    finished.set("\(results.count) results")
                } catch is CancellationError { finished.set("cancelled"); throw CancellationError() }
                return Data("{}".utf8)
            }
            let client = try TestUnixSocket.connect(path: path)
            try TestUnixSocket.writeLine(fd: client, line: #"{"method":"fixture.script","params":{},"requestId":1}"#)
            await fulfillment(of: [entered], timeout: 30)
            await leave(client, gate)
            try await check(server, path, gate, steps, finished)
        }
    }

    private final class Finished: @unchecked Sendable {
        private let lock = NSLock(); private var _how: String?
        func set(_ how: String) { lock.withLock { _how = how } }
        var how: String? { lock.withLock { _how } }
    }

    // spectra-scenario: persistent-daemon / The client of a running request is gone / a script of three steps
    // spectra-scenario: script-exec / The client of the request goes away / the client closes during the first of three steps
    // spectra-scenario: script-exec / The client reaches its limit / two of three steps do not run
    func testNoFurtherStepStartsWhenTheClientClosed() async throws {
        try await run({ client, _ in close(client) }) { server, path, gate, steps, finished in
            let retired = await eventually { await server.snapshotInFlight().isEmpty }
            XCTAssertTrue(retired, "the connection is given up while the step still runs")
            XCTAssertNil(finished.how, "the running step is not interrupted")
            await gate.open()
            let ended = await eventually { finished.how != nil }
            XCTAssertTrue(ended)
            XCTAssertEqual(finished.how, "cancelled")
            XCTAssertEqual(steps.started, ["1"])
            // The daemon goes on with the next client.
            let next = try TestUnixSocket.connect(path: path)
            defer { close(next) }
            try TestUnixSocket.writeLine(fd: next, line: #"{"method":"daemon.status","params":{},"requestId":2}"#)
            XCTAssertTrue(try TestUnixSocket.readLine(fd: next).contains("\"requestId\":2"))
        }
    }

    // spectra-scenario: persistent-daemon / The client of a running request is gone / a step that ends at once
    func testNoFurtherStepStartsWhenTheStepEndsBeforeTheNextLook() async throws {
        // The client closes and the step ends in the same moment: the next step asks for itself.
        try await run({ client, gate in close(client); await gate.open() }) { _, _, _, steps, finished in
            let ended = await eventually { finished.how != nil }
            XCTAssertTrue(ended)
            XCTAssertEqual(finished.how, "cancelled")
            XCTAssertEqual(steps.started, ["1"])
        }
    }

    // spectra-scenario: persistent-daemon / The client of a request that waits its turn is gone / a script behind another
    func testAScriptThatWaitsBehindAnotherDoesNotRunForAClientThatIsGone() async throws {
        let mark = FileManager.default.temporaryDirectory.appendingPathComponent("gone-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: mark) }
        let cache = await MainActor.run { PreCompiledScripts.CompileCache() }
        try await withServer { server, path in
            await DaemonDispatch.registerPhase1Handlers(on: server, cache: cache)
            func send(_ source: String, id: Int) throws -> Int32 {
                let client = try TestUnixSocket.connect(path: path)
                let params = String(decoding: try JSONSerialization.data(withJSONObject: ["source": source]), as: UTF8.self)
                try TestUnixSocket.writeLine(fd: client, line: #"{"method":"applescript.execute","params":\#(params),"requestId":\#(id)}"#)
                return client
            }
            // None of these scripts names Safari. The first one holds the main thread.
            // AppleScript delay can fail immediately with -600 outside a GUI login.
            // Block the same script for the full interval, even on a background runner.
            let first = try send("do shell script \"/bin/sleep 1.5\"\nreturn 1", id: 1)
            defer { close(first) }
            try await Task.sleep(for: .milliseconds(300))
            let second = try send("do shell script \"touch \(mark.path)\"", id: 2)
            let third = try send("return 3", id: 3)
            defer { close(third) }
            try await Task.sleep(for: .milliseconds(100))
            close(second)
            XCTAssertTrue(try TestUnixSocket.readLine(fd: first).contains(#""requestId":1"#))
            XCTAssertTrue(try TestUnixSocket.readLine(fd: third).contains(#""requestId":3"#))
            let done = await eventually { await server.activeOperationCount == 0 }
            XCTAssertTrue(done)
            XCTAssertFalse(FileManager.default.fileExists(atPath: mark.path), "the script of the client that left ran")
        }
    }

    // spectra-scenario: persistent-daemon / What is owed to the page still runs / a marked title
    func testAMarkedTitleIsRestoredForAClientThatIsGone() async throws {
        final class Page: @unchecked Sendable {
            private let lock = NSLock(), page = FakePage(); private var _gone = false
            var title: String? { get { page.evaluate("document.title") } set { _ = page.evaluate("var document = { title: '\(newValue ?? "")' };") } }
            func respond(_ script: String) throws -> String { try script == SafariBridge.windowAnchorScript(windowID: 7) ? "7\u{1D}1" : page.respond(script) }
            var gone: Bool { get { lock.withLock { _gone } } set { lock.withLock { _gone = newValue } } }
        }
        let page = Page()
        // As the cache does: asks before each script.
        let runner: DaemonRequestContext.AppleScriptRunner = { script in
            try DaemonRequestContext.checkStillWanted()
            return try page.respond(script)
        }
        for (mode, leavesDuring) in [(TargetOptions.MarkTabMode.ephemeral, true), (.persist, false)] {
            page.title = "Title"; page.gone = !leavesDuring
            let context = DaemonRequestContext(probe: { _ in .clear }, environment: [:], clientIsGone: { page.gone })
            var marked = false
            do {
                try await DaemonRequestContext.$current.withValue(context) {
                    try await DaemonRequestContext.$appleScriptRunner.withValue(runner) {
                        try await SafariBridge.markTabIfRequested(target: .windowID(7), mode: mode) {
                            marked = page.title != "Title"
                            page.gone = true
                            try DaemonRequestContext.checkStillWanted()
                        }
                    }
                }
                XCTFail("\(mode): nobody waits for this")
            } catch is CancellationError {}
            XCTAssertEqual(marked, leavesDuring, "\(mode)")
            XCTAssertEqual(page.title, "Title", "\(mode)")
        }
    }

    // spectra-scenario: persistent-daemon / What is owed to the page still runs / a clean-up that a command sent by itself
    func testACleanUpThatWaitsRunsForAClientThatIsGone() async throws {
        let mark = FileManager.default.temporaryDirectory.appendingPathComponent("gone-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: mark) }
        let cache = await MainActor.run { PreCompiledScripts.CompileCache() }
        try await withServer { server, path in
            await DaemonDispatch.registerPhase1Handlers(on: server, cache: cache)
            func send(_ params: [String: Any], id: Int) throws -> Int32 {
                let client = try TestUnixSocket.connect(path: path)
                let text = String(decoding: try JSONSerialization.data(withJSONObject: params), as: UTF8.self)
                try TestUnixSocket.writeLine(fd: client, line: #"{"method":"applescript.execute","params":\#(text),"requestId":\#(id)}"#)
                return client
            }
            let first = try send(["source": "do shell script \"/bin/sleep 1.5\"\nreturn 1"], id: 1)
            defer { close(first) }
            try await Task.sleep(for: .milliseconds(300))
            let second = try send(["source": "do shell script \"touch \(mark.path)\"", "cleanup": true], id: 2)
            try await Task.sleep(for: .milliseconds(100))
            close(second)
            let ran = await eventually { FileManager.default.fileExists(atPath: mark.path) }
            XCTAssertTrue(ran, "what is owed to the page did not run")
        }
    }

    /// The operation is held back until the daemon has seen that the client is gone, then let go.
    // spectra-scenario: persistent-daemon / What is owed to the page still runs / a clean-up that had not begun
    func testACleanUpThatHadNotBegunRunsForAClientThatIsGone() async throws {
        for (parameters, runs) in [(["cleanup": true], true), (["cleanup": false], false), (["cleanup": 1], false), (["cleanup": "true"], false), ([:], false)] as [([String: Any], Bool)] {
            let mark = FileManager.default.temporaryDirectory.appendingPathComponent("gone-\(UUID().uuidString)")
            defer { try? FileManager.default.removeItem(at: mark) }
            let path = "/tmp/gone-\(UUID().uuidString.prefix(8)).sock"
            defer { unlink(path) }
            let gate = Gate(), entered = expectation(description: "the request is there"), cache = await MainActor.run { PreCompiledScripts.CompileCache() }
            let server = DaemonServer.Instance(connectionObservation: .init(beforeOperation: { entered.fulfill(); await gate.wait() }))
            await DaemonDispatch.registerPhase1Handlers(on: server, cache: cache)
            try await server.start(socketPath: path)
            var sent = parameters
            sent["source"] = "do shell script \"touch \(mark.path)\""
            let client = try TestUnixSocket.connect(path: path)
            let text = String(decoding: try JSONSerialization.data(withJSONObject: sent), as: UTF8.self)
            try TestUnixSocket.writeLine(fd: client, line: #"{"method":"applescript.execute","params":\#(text),"requestId":1}"#)
            await fulfillment(of: [entered], timeout: 30)
            close(client)
            let seen = await eventually { await server.snapshotInFlight().isEmpty }
            XCTAssertTrue(seen, "the daemon did not notice that the client left")
            await gate.open()
            if runs {
                let ran = await eventually { FileManager.default.fileExists(atPath: mark.path) }
                XCTAssertTrue(ran, "what is owed to the page did not run")
            } else {
                try await Task.sleep(for: .milliseconds(500))
                XCTAssertFalse(FileManager.default.fileExists(atPath: mark.path), "\(parameters): nobody waits for this")
            }
            await server.stop()
        }
    }

    /// Only a single script can say that it is owed to the page. The steps of `exec` are work for the client.
    func testStepsAreNotOwedToThePageWhateverTheRequestSays() async throws {
        let path = "/tmp/gone-\(UUID().uuidString.prefix(8)).sock"
        defer { unlink(path) }
        let gate = Gate(), entered = expectation(description: "the request is there"), ran = Finished()
        let server = DaemonServer.Instance(connectionObservation: .init(beforeOperation: { entered.fulfill(); await gate.wait() }))
        await server.register("exec.runScript") { _ in ran.set("ran"); return Data("{}".utf8) }
        try await server.start(socketPath: path)
        let client = try TestUnixSocket.connect(path: path)
        try TestUnixSocket.writeLine(fd: client, line: #"{"method":"exec.runScript","params":{"cleanup":true},"requestId":1}"#)
        await fulfillment(of: [entered], timeout: 30)
        close(client)
        let seen = await eventually { await server.snapshotInFlight().isEmpty }
        XCTAssertTrue(seen)
        await gate.open()
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertNil(ran.how)
        await server.stop()
    }

    /// A daemon that ends takes nothing new, also not what is owed to the page.
    // spectra-scenario: persistent-daemon / What is owed to the page still runs / a daemon that ends
    func testADaemonThatEndsDoesNotBeginACleanUp() async throws {
        let mark = FileManager.default.temporaryDirectory.appendingPathComponent("gone-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: mark) }
        let path = "/tmp/gone-\(UUID().uuidString.prefix(8)).sock"
        defer { unlink(path) }
        let gate = Gate(), entered = expectation(description: "the request is there"), cache = await MainActor.run { PreCompiledScripts.CompileCache() }
        let server = DaemonServer.Instance(connectionObservation: .init(beforeOperation: { entered.fulfill(); await gate.wait() }))
        await DaemonDispatch.registerPhase1Handlers(on: server, cache: cache)
        try await server.start(socketPath: path)
        let client = try TestUnixSocket.connect(path: path)
        try TestUnixSocket.writeLine(fd: client, line: #"{"method":"applescript.execute","params":{"cleanup":true,"source":"do shell script \"touch \#(mark.path)\""},"requestId":1}"#)
        await fulfillment(of: [entered], timeout: 30)
        close(client)
        _ = await eventually { await server.snapshotInFlight().isEmpty }
        await server.stop()
        await gate.open()
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertFalse(FileManager.default.fileExists(atPath: mark.path))
    }

    /// The look at a tab in the background runs a process of its own, which nobody needs any more.
    func testTheLookAtABackgroundTabIsNotMadeForAClientThatIsGone() async throws {
        final class Count: @unchecked Sendable { private let lock = NSLock(); private var n = 0
            var value: Int { lock.withLock { n } }; func add() { lock.withLock { n += 1 } } }
        for gone in [false, true] {
            let asked = Count(), context = DaemonRequestContext(probe: { _ in .clear }, environment: [:], clientIsGone: { gone })
            let seen = await DaemonRequestContext.$current.withValue(context) {
                await BackgroundTabDiagnostics.$query.withValue({ _ in asked.add(); return "1\u{1D}2\u{1D}https://example.com/" }) {
                    await BackgroundTabDiagnostics.inspect(.init(windowID: 7, tabIndex: 2, matcher: nil))
                }
            }
            XCTAssertEqual(asked.value, gone ? 0 : 1)
            XCTAssertEqual(seen, gone ? .unknown : .background)
        }
    }

    // spectra-scenario: persistent-daemon / What is owed to the page still runs / a slot with a result
    func testTheSlotOfAResultIsRemovedForAClientThatIsGone() async throws {
        final class Client: @unchecked Sendable { private let lock = NSLock(); private var _gone = false
            var gone: Bool { get { lock.withLock { _gone } } set { lock.withLock { _gone = newValue } } } }
        let page = FakePage(), client = Client()
        let context = DaemonRequestContext(probe: { _ in .clear }, environment: [:], clientIsGone: { client.gone })
        do {
            _ = try await DaemonRequestContext.$current.withValue(context) {
                try await DaemonRequestContext.$appleScriptRunner.withValue({ script in
                    try DaemonRequestContext.checkStillWanted()
                    let answer = try page.respond(script)
                    if !page.keys(withPrefix: "__sbr_").isEmpty { client.gone = true }
                    return answer
                }) { try await SafariBridge.doJavaScriptLarge("'x'.repeat(10)") }
            }
            XCTFail("nobody waits for this")
        } catch is CancellationError {}
        XCTAssertTrue(client.gone)
        XCTAssertEqual(page.keys(withPrefix: "__sbr_"), [])
    }

    // spectra-scenario: script-exec / The client of the request goes away / a step of two scripts
    func testAStepSendsNoFurtherScriptWhenTheClientClosed() async throws {
        let directory = URL(fileURLWithPath: "/tmp/gone-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: directory) }
        let mark = directory.appendingPathComponent("second")
        let cache = await MainActor.run { PreCompiledScripts.CompileCache() }, finished = Finished()
        // Outside a desktop session even a completed shell command can come
        // back as -600. Hold the first result in the step until the client closes.
        // With a GUI, close during the first AppleScript itself as well.
        let background = GUISession.live.state == .unavailable
        let entered = expectation(description: "first script")
        let gate = Gate()
        try await withServer { server, path in
            await server.register("fixture.step") { _ in
                do {
                    if !background { entered.fulfill() }
                    let first = try await cache.execute(source: background ? "return 5" : "delay 1\nreturn 5")
                    if background {
                        entered.fulfill()
                        await gate.wait()
                    }
                    finished.set("first \(first.int32Value)")
                    _ = try await cache.execute(source: "do shell script \"touch \(mark.path)\"")
                    finished.set("both")
                } catch is CancellationError { finished.set((finished.how ?? "none") + ", cancelled") }
                catch {
                    if background && finished.how == nil { entered.fulfill() }
                    finished.set("error: \(error)")
                }
                return Data("{}".utf8)
            }
            let client = try TestUnixSocket.connect(path: path)
            try TestUnixSocket.writeLine(fd: client, line: #"{"method":"fixture.step","params":{},"requestId":1}"#)
            await fulfillment(of: [entered], timeout: 30)
            if !background { try await Task.sleep(for: .milliseconds(300)) }
            close(client)
            await gate.open()
            let ended = await eventually { finished.how != nil && finished.how != "first 5" }
            XCTAssertTrue(ended)
            XCTAssertEqual(finished.how, "first 5, cancelled", "the script that runs in Safari ends; the next one is not sent")
            XCTAssertFalse(FileManager.default.fileExists(atPath: mark.path))
        }
    }

    /// The scroll position is put back as something owed to the page: also when the client is gone.
    func testTheScrollPositionOfAScreenshotIsOwedToThePage() async throws {
        let sent = ExecSubprocessOutputTests.Output(), said = ExecSubprocessOutputTests.Output()
        await DaemonRequestContext.$appleScriptRunner.withValue({ script in
            sent.append("\(DaemonRequestContext.isCleaningUp) \(script)")
            return "OK"
        }) {
            await ScreenshotCommand.restoreScroll(x: 3, y: 120, docTarget: .windowID(71, tabInWindow: nil), capture: nil, wasCaptured: true, warn: { said.append($0) })
        }
        XCTAssertTrue(sent.text.hasPrefix("true ") && sent.text.contains("window.scrollTo(3,120)"), sent.text)
        XCTAssertEqual(said.text, "")
    }

    /// The handler of `exec` asks the client of its own request, not a new one that never leaves.
    func testTheHandlerOfExecAsksForItsOwnClient() async throws {
        let context = DaemonRequestContext(probe: { _ in .clear }, environment: [:], clientIsGone: { true })
        let request = try JSONSerialization.data(withJSONObject: ["steps": [["cmd": "get url", "args": []]], "target": [], "maxSteps": 5])
        do {
            _ = try await DaemonRequestContext.$current.withValue(context) {
                try await DaemonRequestContext.$appleScriptRunner.withValue({ _ in XCTFail("a script was sent"); return "" }) {
                    try await DaemonDispatch.Handlers.execRunScript(paramsData: request)
                }
            }
            XCTFail("nobody waits for this")
        } catch is CancellationError {}
    }

    // spectra-scenario: persistent-daemon / The lifecycle methods go on without their client / a shutdown
    func testAShutdownGoesOnWhenItsClientLeaves() async throws {
        let path = "/tmp/gone-\(UUID().uuidString.prefix(8)).sock"
        defer { unlink(path) }
        let gate = Gate(), entered = expectation(description: "the shutdown is admitted")
        let server = DaemonServer.Instance(connectionObservation: .init(beforeOperation: { entered.fulfill(); await gate.wait() }))
        try await server.start(socketPath: path)
        let client = try TestUnixSocket.connect(path: path)
        try TestUnixSocket.writeLine(fd: client, line: #"{"method":"daemon.shutdown","params":{},"requestId":1}"#)
        await fulfillment(of: [entered], timeout: 30)
        close(client)
        try await Task.sleep(for: DaemonServer.Instance.clientCheckInterval * 4)
        await gate.open()
        let stopped = await eventually { access(path, F_OK) != 0 }
        XCTAssertTrue(stopped, "the socket is still there")
        await server.stop()
    }

    func testTheDaemonLooksEvery200Milliseconds() {
        XCTAssertEqual(DaemonServer.Instance.clientCheckInterval, .milliseconds(200), "the specification says so")
    }

    // spectra-scenario: persistent-daemon / The client of a running request is gone / a client that only stops writing
    func testAClientThatOnlyStopsWritingGetsItsReply() async throws {
        let kept = Finished()
        try await run({ client, _ in shutdown(client, SHUT_WR); kept.set("\(client)") }) { server, _, gate, steps, finished in
            try await Task.sleep(for: DaemonServer.Instance.clientCheckInterval * 4)
            let running = await server.snapshotInFlight().count
            XCTAssertEqual(running, 1)
            await gate.open()
            let ended = await eventually { finished.how != nil }
            XCTAssertTrue(ended)
            XCTAssertEqual(finished.how, "3 results")
            XCTAssertEqual(steps.started, ["1", "2", "3"])
            let client = try XCTUnwrap(kept.how.flatMap { Int32($0) })
            defer { close(client) }
            XCTAssertTrue(try TestUnixSocket.readLine(fd: client).contains(#""requestId":1"#))
        }
    }

    func testAConnectionKnowsWhetherItsClientIsThere() throws {
        for (leave, gone) in [({ (_: Int32) in }, false), ({ _ = Darwin.write($0, "x", 1) }, false), ({ shutdown($0, SHUT_WR) }, false),
                              ({ close($0) }, true)] as [((Int32) -> Void, Bool)] {
            var pair: [Int32] = [-1, -1]
            XCTAssertEqual(socketpair(AF_UNIX, SOCK_STREAM, 0, &pair), 0)
            let connection = try DaemonConnection(adopting: pair[0])
            leave(pair[1])
            XCTAssertEqual(connection.clientIsGone, gone)
            connection.revoke()
            XCTAssertTrue(connection.clientIsGone, "the daemon gave the connection up: nobody can get the reply")
            if !gone { close(pair[1]) }
        }
    }

    /// A tab moved while its clean-up was on the way, and nothing is at its old place any more. The error for that would
    /// list the windows, which nobody waits for now, but it is an error all the same: the tab is looked for by its address.
    // spectra-scenario: persistent-daemon / A clean-up whose tab moved / the tab is found by its address
    func testACleanUpFollowsItsTabForAClientThatIsGone() async throws {
        final class Sent: @unchecked Sendable {
            private let lock = NSLock(); private var _tabs: [String] = []
            var tabs: [String] { lock.withLock { _tabs } }
            func add(_ tab: String) { lock.withLock { _tabs.append(tab) } }
        }
        for error in ["-1719", "-1728"] {
            let sent = Sent()
            let context = DaemonRequestContext(probe: { _ in .clear }, environment: [:], clientIsGone: { true })
            try await DaemonRequestContext.$current.withValue(context) {
                try await DaemonRequestContext.$appleScriptRunner.withValue({ script in
                    try DaemonRequestContext.checkStillWanted()   // as the cache does before each script
                    if script == SafariBridge.listAllWindowsScript {
                        return FakeEnumeration.sourceForm([.titledTabs(id: 7, profile: nil, urls: ["https://named.example/"])])
                    }
                    guard script.contains("tab 1 of window id 7") else {
                        throw SafariBrowserError.appleScriptFailed("execution error: Can\u{2019}t get tab 2 of window id 7. (\(error))")
                    }
                    sent.add("tab 1"); return ""
                }) {
                    await SafariBridge.removeResultSlot(ResultSlot.make(), target: .resolvedTab(
                        windowID: 7, tabInWindow: 2, rematch: .contains("named.example"), profile: nil))
                }
            }
            XCTAssertEqual(sent.tabs, ["tab 1"], error)
        }
    }
}
