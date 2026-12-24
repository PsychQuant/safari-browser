import Foundation
import XCTest
@testable import SafariBrowser

/// #289: `--pacing` in front of a command is for that one run, and a step of a script can have its own.
final class PacingFlagTests: XCTestCase, @unchecked Sendable {
    private let short = ["--pacing", "cauchy", "--pacing-min-ms", "150", "--pacing-median-ms=160", "--pacing-max-ms", "170"]

    /// `history --limit 0` fails before it opens a file of the user, so it stands for an operation.
    private func run(_ flags: [String], _ command: [String] = ["history", "--limit", "0"], _ environment: [String: String] = [:]) async -> (code: Int32, text: String, seconds: Double) {
        var text = Data()
        let start = ContinuousClock.now
        let code = await CLIExecution.execute(arguments: flags + command, environment: environment, diagnosticSink: { _, bytes in text.append(bytes) })
        let spent = start.duration(to: .now).components
        return (code, String(decoding: text, as: UTF8.self), Double(spent.seconds) + Double(spent.attoseconds) / 1e18)
    }

    // spectra-scenario: command-pacing / A flag for one run / the flag before the variable
    func testTheFlagIsForOneRunAndWinsOverTheVariable() async {
        let paced = await run(short)
        XCTAssertTrue(paced.text.contains("--limit"), "the command ran: \(paced.text)")
        XCTAssertGreaterThanOrEqual(paced.seconds, 0.15)
        XCTAssertNil(CommandPacing.currentEnabled)
        XCTAssertEqual(CommandPacing.variables, [:], "nothing is left for the next run")
        let bad = ["SAFARI_BROWSER_PACING": "cauchy", "SAFARI_BROWSER_PACING_MIN_MS": "x"]
        let off = await run(["--pacing", "off"], ["history", "--limit", "0"], bad)
        XCTAssertTrue(off.text.contains("--limit") && !off.text.contains("PACING"), off.text)
        let mixed = await run(["--pacing", "cauchy"], ["history", "--limit", "0"], ["SAFARI_BROWSER_PACING": "off", "SAFARI_BROWSER_PACING_MIN_MS": "x"])
        XCTAssertTrue(mixed.text.contains("SAFARI_BROWSER_PACING_MIN_MS"), "a number that no flag gives comes from the variable: \(mixed.text)")
        let both = await run(short, ["history", "--limit", "0"], ["SAFARI_BROWSER_PACING": "off"])
        XCTAssertGreaterThanOrEqual(both.seconds, 0.15, both.text)
        let useless = await run(["--pacing", "off", "--pacing-min-ms", "5"], ["history", "--limit", "0"], ["SAFARI_BROWSER_PACING": "cauchy"])
        XCTAssertTrue(useless.text.contains("--pacing-min-ms needs --pacing cauchy"), useless.text)
        let number = await run(["--pacing-min-ms", "150", "--pacing-median-ms", "160", "--pacing-max-ms", "170"], ["history", "--limit", "0"], ["SAFARI_BROWSER_PACING": "cauchy"])
        XCTAssertGreaterThanOrEqual(number.seconds, 0.15, number.text)
    }

    // spectra-scenario: command-pacing / A flag for one run / flags that cannot be used
    func testAFlagThatCannotBeUsedStopsBeforeTheCommand() async {
        for (flags, command, expected) in [
            (["--pacing", "fast"], ["history", "--limit", "0"], "--pacing must be cauchy or off"),
            (["--pacing="], ["history", "--limit", "0"], "--pacing must be cauchy or off"),
            (["--pacing"], [], "--pacing needs a value"),
            (["--pacing", "cauchy", "--pacing-min-ms", "soon"], ["history", "--limit", "0"], "--pacing-min-ms must be a finite number of milliseconds"),
            (["--pacing-min-ms", "5"], ["history", "--limit", "0"], "--pacing-min-ms needs --pacing cauchy"),
            (["--pacing", "off", "--pacing-min-ms", "5"], ["history", "--limit", "0"], "--pacing-min-ms needs --pacing cauchy"),
            (["--pacing", "cauchy"], ["mcp"], "SAFARI_BROWSER_PACING"),
            ([], ["history", "--limit", "0", "--pacing", "cauchy"], "--pacing goes before the command"),
        ] {
            let result = await run(flags, command)
            XCTAssertEqual(result.code, 64, "\(flags) \(command)")
            XCTAssertTrue(result.text.contains(expected), "\(flags) \(command): \(result.text)")
        }
        let help = await run(["--pacing", "cauchy"], ["--help"])
        XCTAssertEqual(help.code, 0)
        XCTAssertTrue(help.text.contains("--pacing cauchy|off"), help.text)
    }

    private struct Recorder: StepDispatcher {
        final class Seen: @unchecked Sendable { let lock = NSLock(); var modes: [String] = [] }
        let seen = Seen()
        func dispatch(cmd: String, args: [String], sharedTargetArgs: [String]) async throws -> String {
            seen.lock.withLock { seen.modes.append(CommandPacing.variables["SAFARI_BROWSER_PACING"] ?? "-") }
            return ""
        }
    }

    // spectra-scenario: command-pacing / A flag for one run / a step with its own pacing
    func testAStepCanHaveItsOwnPacing() async throws {
        let source = #"[{"cmd":"get url"},{"cmd":"get url","pacing":"cauchy"},{"cmd":"get url","pacing":"off"}]"#
        let recorder = Recorder()
        _ = try await ScriptInterpreter(dispatcher: recorder).run(source: source, target: TargetOptions.parse([]))
        XCTAssertEqual(recorder.seen.modes, ["-", "cauchy", "off"])
        recorder.seen.modes = []
        _ = try await CommandPacing.$variables.withValue(["SAFARI_BROWSER_PACING": "cauchy", "SAFARI_BROWSER_PACING_MIN_MS": "7"]) {
            try await ScriptInterpreter(dispatcher: recorder).run(source: source, target: TargetOptions.parse([]))
        }
        XCTAssertEqual(recorder.seen.modes, ["cauchy", "cauchy", "off"])
        // The process of a step gets the variables.
        // The rest of what `env` prints stays out of the message of a failure: it can hold a credential.
        let shown = try await CommandPacing.$variables.withValue(["SAFARI_BROWSER_PACING": "cauchy", "SAFARI_BROWSER_PACING_MIN_MS": "7"]) {
            try await CommandDispatch.runSubprocess(executable: "/usr/bin/env", arguments: [])
        }.split(separator: "\n")
        XCTAssertEqual(shown.filter { $0.hasPrefix("SAFARI_BROWSER_PACING") }.sorted(), ["SAFARI_BROWSER_PACING=cauchy", "SAFARI_BROWSER_PACING_MIN_MS=7"])
        XCTAssertTrue(shown.contains { $0.hasPrefix("PATH=") }, "the process keeps the other variables")
        // Any other value is a mistake in the script.
        for bad in ["\"fast\"", "true", "null"] {
            XCTAssertThrowsError(try ScriptInterpreter.parseScript(source: #"[{"cmd":"get url","pacing":\#(bad)}]"#, maxSteps: 9), bad) {
                XCTAssertEqual(($0 as? ScriptParseError)?.code, "invalidStepSchema", bad)
            }
        }
    }

    // spectra-scenario: command-pacing / A flag for one run / where a script with a paced step runs
    func testAScriptWithAPacedStepDoesNotRunInTheDaemon() async throws {
        func route(_ pacing: String) -> ExecCommand.Route {
            ExecCommand.route(source: #"[{"cmd":"get url"},{"cmd":"get url"\#(pacing)}]"#, maxSteps: 9, pacingEnabled: false, daemonOptedIn: true)
        }
        XCTAssertNotEqual(route(""), .subprocess)
        XCTAssertNotEqual(route(#","pacing":"off""#), .subprocess)
        XCTAssertEqual(route(#","pacing":"cauchy""#), .subprocess)
        // A daemon does not pace, so it is not told about "off" (an older one refuses the key) and refuses "cauchy".
        let off = try ScriptInterpreter.parseScript(source: #"[{"cmd":"get url","pacing":"off"}]"#, maxSteps: 9)
        XCTAssertNil(off[0].toDictionary()["pacing"])
        let paced = try ScriptInterpreter.parseScript(source: #"[{"cmd":"get url","pacing":"cauchy"}]"#, maxSteps: 9)
        XCTAssertEqual(paced[0].toDictionary()["pacing"] as? String, "cauchy")
        let folder = "/tmp/sb-\(UUID().uuidString.prefix(8))"
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(atPath: folder) }
        let server = DaemonServer.Instance()
        await DaemonDispatch.registerPhase1Handlers(on: server, cache: PreCompiledScripts.CompileCache())
        try await server.start(socketPath: folder + "/s")
        let fd = try TestUnixSocket.connect(path: folder + "/s")
        // Its first step has a false condition and the second is the paced one, so nothing here can reach Safari.
        try TestUnixSocket.writeLine(fd: fd, line: #"{"method":"exec.runScript","params":{"steps":[{"cmd":"get url","if":"$no exists"},{"cmd":"get url","if":"$no exists","pacing":"cauchy"}]},"requestId":1}"#)
        let answer = try TestUnixSocket.readLine(fd: fd)
        close(fd)
        await server.stop()
        XCTAssertTrue(answer.contains("runs as its own command") && !answer.contains("results"), answer)
    }
}
