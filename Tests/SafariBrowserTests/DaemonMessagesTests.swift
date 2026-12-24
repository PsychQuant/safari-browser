import Foundation
import XCTest
@testable import SafariBrowser

/// Items left by the reviews of #354 and #355 (#377, #379): what a step of a script and a daemon say, and whom a CLI talks to.
final class DaemonMessagesTests: XCTestCase {
    private func failure(_ stderr: String) async -> (message: String, written: String) {
        final class Seen: @unchecked Sendable { let lock = NSLock(); var text = "" }
        let seen = Seen()
        do {
            _ = try await CommandDispatch.runSubprocess(executable: "/bin/sh", arguments: ["-c", "printf '%s' \"$0\" >&2; exit 1", stderr],
                                                        stderrWriter: { text in seen.lock.withLock { seen.text += text } })
            return ("no error", seen.text)
        } catch SafariBrowserError.appleScriptFailed(let message) { return (message, seen.text) }
        catch { return ("\(error)", seen.text) }
    }

    // spectra-scenario: script-exec / The message of a failed step / what the message starts with
    func testTheMessageOfAFailedStepStartsWithItsError() async {
        let pin = TargetOptions.pinFallbackNote(window: 2), fallback = "[daemon fallback: the running daemon predates sourceForm]\n"
        for (stderr, message) in [
            (pin + "Error: no window\n", "Error: no window"),
            (fallback + pin + fallback + "Error: no window\nnote: of the page\n", "Error: no window\nnote: of the page"),
            ("Error: no window\n" + pin, "Error: no window\n" + pin.trimmingCharacters(in: .newlines)),
            (pin, pin.trimmingCharacters(in: .newlines)),
        ] {
            let result = await failure(stderr)
            XCTAssertEqual(result.message, message)
            XCTAssertEqual(result.written, stderr, "all of it still goes to stderr")
        }
    }

    // spectra-scenario: persistent-daemon / An error of a handler / what the client reads
    func testAnErrorOfAHandlerReadsAsItDoesWithoutTheDaemon() async throws {
        let folder = "/tmp/sb-\(UUID().uuidString.prefix(8))"
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(atPath: folder) }
        let server = DaemonServer.Instance()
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
        // spectra-scenario: persistent-daemon / A socket of another user / what the CLI does
        guard case .connectFailed(let reason)? = foreign else { return XCTFail("\(String(describing: foreign))") }
        XCTAssertTrue(reason.contains("another user"), reason)
        XCTAssertNotNil(foreign?.fallbackReason, "the command runs without the daemon")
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
        let reason = try XCTUnwrap(DaemonClient.Error.missingCapability("sourceForm").fallbackReason)
        XCTAssertTrue(reason.contains("`\(ProgramName.running) daemon stop`") && reason.contains("`\(ProgramName.running) daemon start`"), reason)
    }
}
