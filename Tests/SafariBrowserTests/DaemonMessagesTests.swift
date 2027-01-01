import Foundation
import XCTest
@testable import SafariBrowser

/// Items left by the reviews of #354 and #355 (#377, #379): what a step of a script and a daemon say, and whom a CLI talks to.
final class DaemonMessagesTests: XCTestCase {
    private final class Lines: @unchecked Sendable {
        private let lock = NSLock(); private var items: [String] = []
        func add(_ line: String) { lock.withLock { items.append(line) } }
        var all: [String] { lock.withLock { items } }
    }

    private func failure(_ stderr: String, printing stdout: String = "") async -> (message: String, written: String) {
        final class Seen: @unchecked Sendable { let lock = NSLock(); var text = "" }
        let seen = Seen()
        do {
            _ = try await CommandDispatch.runSubprocess(executable: "/bin/sh", arguments: ["-c", "printf '%s' \"$1\"; printf '%s' \"$0\" >&2; exit 1", stderr, stdout],
                                                        stderrWriter: { text in seen.lock.withLock { seen.text += text } })
            return ("no error", seen.text)
        } catch let error as SafariBrowserError { return (error.errorDescription ?? "", seen.text) }
        catch { return ("\(error)", seen.text) }
    }

    /// Runs a step as `exec` does, with a command that writes `stderr` and fails.
    private struct Failing: StepDispatcher {
        let stderr: String
        func dispatch(cmd: String, args: [String], sharedTargetArgs: [String]) async throws -> String {
            try await CommandDispatch.runSubprocess(executable: "/bin/sh", arguments: ["-c", "printf '%s' \"$0\" >&2; exit 1", stderr], stderrWriter: { _ in })
        }
    }

    // spectra-scenario: script-exec / The message of a failed step / what the message is
    func testTheMessageOfAFailedStepLeavesOutWhatWasSaidBeforeTheError() async throws {
        let pin = TargetOptions.pinFallbackNote(window: 2), fallback = "[daemon fallback: the running daemon predates sourceForm]\n"
        for (stderr, message) in [
            (pin + "Error: no window\n", "no window"),
            // What the command says of its own error is what the daemon says of it: one `AppleScript error: `, or none (#244).
            ("Error: " + (SafariBrowserError.appleScriptFailed("JavaScript error: boom").errorDescription ?? "") + "\n", "AppleScript error: JavaScript error: boom"),
            ("Error: " + (SafariBrowserError.elementNotFound("#a").errorDescription ?? "") + "\n", SafariBrowserError.elementNotFound("#a").errorDescription ?? ""),
            (fallback + pin + fallback + "Error: no window\nnote: of the page\n", "no window\nnote: of the page"),
            ("Error: no window\n" + pin, "no window\n" + pin.trimmingCharacters(in: .newlines)),
            (pin, "AppleScript error: " + pin.trimmingCharacters(in: .newlines)),
            ("warning: --first-match resolved\n" + pin + "Error: no window\n", "AppleScript error: warning: --first-match resolved\n" + pin + "Error: no window"),
            ("Error: \n", "AppleScript error: Error:"),
        ] {
            let result = await failure(stderr)
            XCTAssertEqual(result.message, message)
            let steps = try await ScriptInterpreter(dispatcher: Failing(stderr: stderr)).run(source: #"[{"cmd":"get url"}]"#, target: TargetOptions.parse([]))
            XCTAssertEqual(steps.map(\.errorMessage), [message]); XCTAssertEqual(steps.map(\.errorCode), ["appleScriptFailed"])
            XCTAssertEqual(result.written, stderr, "all of it still goes to stderr")
        }
        // A command that wrote nothing there says what it printed, and one that wrote something does not.
        let printed = await failure("", printing: "not marked\n"), both = await failure("Error: no window\n", printing: "not marked\n")
        XCTAssertEqual([printed.message, both.message], ["AppleScript error: not marked", "no window"])
        // What it printed can be text of a page, which does not say how an error of this program is shown.
        let page = await failure("", printing: "Error: of the page\n")
        XCTAssertEqual(page.message, "AppleScript error: Error: of the page")
    }

    // spectra-scenario: persistent-daemon / An error of a handler / what the client reads
    func testAnErrorOfAHandlerReadsAsItDoesWithoutTheDaemon() async throws {
        let folder = "/tmp/sb-\(UUID().uuidString.prefix(8))"
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(atPath: folder) }
        let server = DaemonServer.Instance(), log = Lines()
        await server.setLogWriter { line in log.add(line) }
        await server.register("gone") { _ in throw SafariBrowserError.documentNotFound(pattern: "plaud", availableDocuments: []) }
        await server.register("own") { _ in throw DaemonDispatch.ExecRunScriptError.malformedEnvelope("no steps") }
        try await server.start(socketPath: folder + "/safari-browser-m.sock")
        func message(_ method: String, user: uid_t = geteuid()) async -> DaemonClient.Error? {
            do { _ = try await DaemonClient.sendRequest(name: "m", method: method, params: Data("{}".utf8), requestId: 1, socketDir: folder, expectedUser: user); return nil }
            catch { return error as? DaemonClient.Error }
        }
        let gone = await message("gone"), own = await message("own"), foreign = await message("gone", user: geteuid() + 1)
        await server.stop()
        guard case .remoteError(_, let text)? = gone, case .remoteError(_, let ownText)? = own else { return XCTFail("\(String(describing: gone))") }
        XCTAssertEqual(text, SafariBrowserError.documentNotFound(pattern: "plaud", availableDocuments: []).errorDescription)
        XCTAssertEqual(ownText, "exec.runScript envelope: no steps")
        // The log is for whoever looks for the cause: it keeps the error as the program describes it, not the text for people.
        let logged = try log.all.compactMap { try JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any] }.compactMap { $0["error"] as? String }
        XCTAssertTrue(logged.contains { $0.hasPrefix("documentNotFound(") }, "\(logged)")
        // What the user reads, not only what is sent.
        for (error, same) in [(gone, SafariBrowserError.documentNotFound(pattern: "plaud", availableDocuments: []) as Error), (own, DaemonDispatch.ExecRunScriptError.malformedEnvelope("no steps"))] {
            XCTAssertEqual(SafariBrowser.fullMessage(for: try XCTUnwrap(error)), SafariBrowser.fullMessage(for: same))
        }
        // spectra-scenario: persistent-daemon / A socket of another user / what the CLI does
        guard case .connectFailed(let reason)? = foreign else { return XCTFail("\(String(describing: foreign))") }
        XCTAssertTrue(reason.contains("another user"), reason)
        XCTAssertNotNil(foreign?.fallbackReason, "the command runs without the daemon")
    }

    /// A socket that greets as a daemon and counts what it gets. The same rule for the user this process is, and for another.
    // spectra-scenario: persistent-daemon / A socket of another user / nothing is sent
    func testNothingIsSentToASocketOfAnotherUser() async throws {
        for (user, silent) in [(geteuid() + 1, true), (geteuid(), false)] {
            let folder = "/tmp/sb-\(UUID().uuidString.prefix(8))", path = folder + "/safari-browser-m.sock"
            try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            defer { try? FileManager.default.removeItem(atPath: folder) }
            let listener = socket(AF_UNIX, SOCK_STREAM, 0)
            defer { close(listener) }
            var address = sockaddr_un()
            address.sun_family = sa_family_t(AF_UNIX)
            withUnsafeMutableBytes(of: &address.sun_path) { buffer in for (i, byte) in path.utf8.enumerated() { buffer[i] = byte } }
            let bound = withUnsafePointer(to: &address) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.bind(listener, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) } }
            // Set before anyone connects: the client can be gone when it is greeted, and an accepted socket takes this over.
            var on: Int32 = 1
            XCTAssertEqual(setsockopt(listener, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size)), 0)
            XCTAssertEqual(bound, 0); XCTAssertEqual(listen(listener, 1), 0)
            let peer = Task.detached { () -> Int in
                let fd = accept(listener, nil, nil)
                guard fd >= 0 else { return -1 }
                defer { close(fd) }
                let greeting = Array(DaemonProtocol.encodeHandshake()) + [10]
                _ = greeting.withUnsafeBytes { write(fd, $0.baseAddress, $0.count) }
                var bytes = [UInt8](repeating: 0, count: 4096), got = 0
                while true {
                    let n = read(fd, &bytes, bytes.count)
                    if n <= 0 { return got }
                    got += n
                    if bytes[..<n].contains(10) { return got }   // a whole request: the client waits for an answer
                }
            }
            do {
                _ = try await DaemonClient.sendRequest(name: "m", method: "daemon.status", params: Data("{}".utf8), requestId: 1, timeout: 5, socketDir: folder, expectedUser: user)
                XCTFail("nobody answers")
            } catch {}
            let received = await peer.value
            XCTAssertEqual(received == 0, silent, "\(received) bytes")
        }
    }

    /// `js` and `wait` read the window themselves. When that gives no id they say that the number stays a position.
    // spectra-scenario: document-targeting / The id cannot be read at command start / the note of js and wait
    func testJSAndWaitSayThatTheWindowNumberStaysAPosition() async throws {
        let run: [(String, @Sendable () async throws -> Void)] = [
            ("js", { try await JSCommand.parse(["--window", "2", "1"]).run() }),
            // The tab that the window shows, and one behind it: without an id the first is the window alone, the second a tab of it.
            ("js of the shown tab", { try await JSCommand.parse(["--window", "2", "--tab-in-window", "1", "1"]).run() }),
            ("js of another tab", { try await JSCommand.parse(["--window", "2", "--tab-in-window", "2", "1"]).run() }),
            ("wait", { try await WaitCommand.parse(["--window", "2", "--js", "1", "--timeout", "1"]).run() }),
        ]
        for (name, command) in run {
            for fails in [true, false] {
                let fake = PinFakeSafari()
                fake.withoutIDs = fails   // the list of windows, which a tab is looked up in, gives no id either
                if fails { fake.anchorError = SafariBrowserError.appleScriptFailed("execution error: Safari got an error: AppleEvent timed out. (-1712)") }
                let out = JSCommandRoundTripTests.FDCapture(STDOUT_FILENO); out.start()
                _ = try? await fake.drive { try await command() }
                _ = out.stop()
                XCTAssertEqual(fake.diagnostics.filter { $0.hasPrefix("note: the id of window") }, fails ? [TargetOptions.pinFallbackNote(window: 2)] : [], "\(name): \(fake.diagnostics)")
            }
        }
    }

    // spectra-scenario: persistent-daemon / A daemon from before this change is not asked / the program that the line names
    func testTheAdviceNamesTheProgramThatIsRunning() throws {
        let home = NSHomeDirectory()
        for (path, shown) in [
            (home + "/bin/safari-browser", "~/bin/safari-browser"),
            ("/opt/tools/safari-browser", "/opt/tools/safari-browser"),
            (home + "/my tools/safari-browser", "'\(home)/my tools/safari-browser'"),
            ("/a'b/safari-browser", #"'/a'\''b/safari-browser'"#),
        ] { XCTAssertEqual(ProgramName.inShell(path: path), shown) }
        XCTAssertEqual(ProgramName.running, ProgramName.inShell(path: try MCPWorkerContext.executableURL().path), "the file that runs, not a fixed name")
        let reason = try XCTUnwrap(DaemonClient.Error.missingCapability("sourceForm").fallbackReason)
        XCTAssertTrue(reason.contains("`\(ProgramName.running) daemon stop`") && reason.contains("`\(ProgramName.running) daemon start`"), reason)
    }
}
