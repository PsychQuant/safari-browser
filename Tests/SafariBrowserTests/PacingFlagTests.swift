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
    func testTheFlagIsForOneRunAndWinsOverTheVariable() async throws {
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
        // The time has no upper limit here, so that a busy machine does not fail it; that the flags count shows below.
        let numbers = try CommandPacing.takeFlags(["--pacing-min-ms", "150", "--pacing-median-ms", "160", "--pacing-max-ms", "170", "history"], environment: ["SAFARI_BROWSER_PACING": "cauchy"])
        XCTAssertEqual(numbers.variables, ["SAFARI_BROWSER_PACING_MIN_MS": "150", "SAFARI_BROWSER_PACING_MEDIAN_MS": "160", "SAFARI_BROWSER_PACING_MAX_MS": "170"])
    }

    // spectra-scenario: command-pacing / A flag for one run / the variable of each flag
    func testEachFlagStandsForItsVariable() throws {
        let numbers = ["min": "150", "max": "170", "median": "160", "scale": "3"]
        var expected = ["SAFARI_BROWSER_PACING": "cauchy"]
        for (name, value) in numbers { expected["SAFARI_BROWSER_PACING_\(name.uppercased())_MS"] = value }
        for glued in [false, true] {
            func flag(_ name: String, _ value: String) -> [String] { glued ? ["\(name)=\(value)"] : [name, value] }
            let flags = flag("--pacing", "cauchy") + numbers.flatMap { flag("--pacing-\($0.key)-ms", $0.value) }
            let given = try CommandPacing.takeFlags(flags + ["click", "--pacing", "off"], environment: [:])
            XCTAssertEqual(given.variables, expected)
            XCTAssertEqual(given.rest, ["click", "--pacing", "off"], "what is behind the command stays with it")
            let policy = try CommandPacing(environment: given.variables)
            for _ in 0..<200 {
                let wait = try XCTUnwrap(policy.prepare()).nanoseconds
                XCTAssertTrue((150_000_000...170_000_000).contains(wait), "\(wait)")
            }
        }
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
            (["--pacing", "cauchy"], ["mcp"], "SAFARI_BROWSER_PACING=cauchy safari-browser mcp"),
            (["--pacing", "off"], ["mcp"], "SAFARI_BROWSER_PACING=off safari-browser mcp"),
            (["--pacing", "cauchy"], ["mcp", "--timeout=600"], "SAFARI_BROWSER_PACING=cauchy safari-browser mcp '--timeout=600'"),
            (["--pacing", "cauchy", "--pacing-min-ms", "500", "--pacing-median-ms=800", "--pacing-max-ms", "1000"], ["mcp"],
             "variables: SAFARI_BROWSER_PACING=cauchy SAFARI_BROWSER_PACING_MAX_MS=1000 SAFARI_BROWSER_PACING_MEDIAN_MS=800 SAFARI_BROWSER_PACING_MIN_MS=500 safari-browser mcp"),
            (["--pacing", "fast"], ["--help"], "--pacing must be cauchy or off"),
            (["--pacing", "cauchy", "--pacing-max-ms", "3600001"], ["history", "--limit", "0"], "SAFARI_BROWSER_PACING_MAX_MS must not exceed 3600000 milliseconds. With --pacing cauchy, --pacing-max-ms sets it for one run."),
            (["--pacing", "cauchy", "--pacing-max-ms", "2500"], ["history", "--limit", "0"], "< SAFARI_BROWSER_PACING_MAX_MS, got 2000.0 < 3000.0 < 2500.0. The numbers are in SAFARI_BROWSER_PACING_MIN_MS, _MAX_MS, _MEDIAN_MS and _SCALE_MS; with --pacing cauchy, --pacing-min-ms, --pacing-max-ms"),
            // This error of the sampler names none of the numbers itself.
            (["--pacing", "cauchy", "--pacing-min-ms", "1", "--pacing-median-ms", "1.0000001", "--pacing-max-ms", "1.0000002"], ["history", "--limit", "0"], "The numbers are in SAFARI_BROWSER_PACING_MIN_MS"),
            (["--pacing-mn-ms", "5"], ["history", "--limit", "0"], "'--pacing-mn-ms' is not a pacing flag. They are --pacing cauchy|off, --pacing-min-ms, --pacing-max-ms, --pacing-median-ms and --pacing-scale-ms"),
            (["--pacing cauchy"], ["history", "--limit", "0"], "'--pacing cauchy' is not a pacing flag"),
            ([], ["history", "--limit", "0", "--pacing", "cauchy"], "--pacing goes before the command"),
        ] {
            let result = await run(flags, command)
            XCTAssertEqual(result.code, 64, "\(flags) \(command)")
            XCTAssertTrue(result.text.contains(expected), "\(flags) \(command): \(result.text)")
            XCTAssertEqual(result.text.contains("goes before the command"), flags.isEmpty, "\(flags) \(command): \(result.text)")
        }
        let place = await run([], ["history", "--limit", "0", "--pacing", "cauchy"])
        XCTAssertTrue(place.text.contains(#"a step of a script has "pacing": "cauchy""#), place.text)
        let mcp = await run(["--pacing", "cauchy"], ["mcp", "--help"])
        XCTAssertEqual(mcp.code, 0, "help starts no server")
        XCTAssertTrue(mcp.text.contains("USAGE: safari-browser mcp"), mcp.text)
        let help = await run(["--pacing", "cauchy"], ["--help"])
        XCTAssertEqual(help.code, 0)
        let words = help.text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        XCTAssertTrue(words.contains("With --pacing-min-ms, --pacing-max-ms, --pacing-median-ms and --pacing-scale-ms the wait is another one."), help.text)
        XCTAssertTrue(words.contains("--pacing cauchy before the command waits a random while after it, and --pacing off does not wait. exec waits after each step; wait, mcp and the daemon commands get no wait."), help.text)
    }

    private struct Recorder: StepDispatcher {
        final class Seen: @unchecked Sendable { let lock = NSLock(); var modes: [String] = [], numbers: [[String: String]] = [] }
        let seen = Seen()
        func dispatch(cmd: String, args: [String], sharedTargetArgs: [String]) async throws -> String {
            seen.lock.withLock {
                seen.modes.append(CommandPacing.variables["SAFARI_BROWSER_PACING"] ?? "-")
                seen.numbers.append(CommandPacing.variables.filter { $0.key != "SAFARI_BROWSER_PACING" })
            }
            return ""
        }
    }

    /// Runs, for each step, a command that fails before it opens a file of the user, with what the step was given.
    private struct Timed: StepDispatcher {
        final class Seen: @unchecked Sendable { let lock = NSLock(); var waited: [Bool] = [] }
        let seen = Seen()
        func dispatch(cmd: String, args: [String], sharedTargetArgs: [String]) async throws -> String {
            let numbers = ["SAFARI_BROWSER_PACING_MIN_MS": "600", "SAFARI_BROWSER_PACING_MEDIAN_MS": "610", "SAFARI_BROWSER_PACING_MAX_MS": "620"]
            var waits: [UInt64] = []   // what it was to wait: the time is not measured, so a busy machine changes nothing
            _ = await CLIExecution.execute(arguments: ["history", "--limit", "0"], environment: numbers.merging(CommandPacing.variables, uniquingKeysWith: { $1 }),
                                           sleep: { waits.append($0) }, diagnosticSink: { _, _ in })
            XCTAssertTrue(waits.allSatisfy { (600_000_000...620_000_000).contains($0) } && waits.count < 2, "\(waits)")
            seen.lock.withLock { seen.waited.append(!waits.isEmpty) }
            return ""
        }
    }

    // spectra-scenario: command-pacing / A flag for one run / a step with its own pacing
    func testTheStepsOfAScriptWaitAsTheRunOrTheStepSays() async throws {
        let script = FileManager.default.temporaryDirectory.appendingPathComponent("steps-\(UUID().uuidString).json")
        try Data(#"[{"cmd":"get url"},{"cmd":"get url","pacing":"cauchy"},{"cmd":"get url","pacing":"off"}]"#.utf8).write(to: script)
        defer { try? FileManager.default.removeItem(at: script) }
        for (flags, expected) in [([], [false, true, false]), (["--pacing", "cauchy"], [true, true, false])] {
            let steps = Timed(), output = JSCommandRoundTripTests.FDCapture(STDOUT_FILENO)
            output.start()
            let result = await ExecCommand.$stepDispatcher.withValue(steps) { await run(flags, ["exec", "--script", script.path]) }
            let printed = output.stop()
            XCTAssertEqual(result.code, 0, result.text)
            XCTAssertEqual(steps.seen.waited, expected, "\(flags): \(printed)")
        }
    }

    // spectra-scenario: command-pacing / A flag for one run / a number that a paced step cannot use
    func testANumberThatAPacedStepCannotUseStopsBeforeTheFirstStep() async throws {
        let good = ["MIN": "150", "MEDIAN": "160", "MAX": "170"].reduce(into: [:]) { $0["SAFARI_BROWSER_PACING_\($1.key)_MS"] = $1.value }
        // The `"cauchy"` of a step wins over an `off` of the run, in the check as in the step.
        for (pacing, flags, variable, reached) in [("cauchy", [:], nil, false), ("off", [:], nil, true), ("cauchy", good, nil, true),
                                                   ("cauchy", ["SAFARI_BROWSER_PACING": "off"], nil, false), ("cauchy", [:], "off", false)] {
            let recorder = Recorder()
            let source = #"[{"cmd":"get url"},{"cmd":"get url","pacing":"\#(pacing)"}]"#
            let output = JSCommandRoundTripTests.FDCapture(STDOUT_FILENO)
            output.start()
            var failure: Error?
            do {
                try await CommandPacing.$variables.withValue(flags) {
                    try await ExecCommand.parse([]).execute(source: source, pacingEnabled: false, daemonOptedIn: false, viaDaemon: { _, _ in nil },
                                                            environment: ["SAFARI_BROWSER_PACING_MIN_MS": "x"].merging(variable.map { ["SAFARI_BROWSER_PACING": $0] } ?? [:], uniquingKeysWith: { $1 }),
                                                            stepDispatcher: recorder)
                }
            } catch { failure = error }
            _ = output.stop()
            XCTAssertEqual(recorder.seen.modes.count, reached ? 2 : 0, pacing)
            XCTAssertEqual(failure.map { "\($0)".contains("SAFARI_BROWSER_PACING_MIN_MS must be a finite number") } ?? true, true, "\(String(describing: failure))")
            XCTAssertEqual(failure == nil, reached)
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
        XCTAssertEqual(recorder.seen.numbers.suffix(3), Array(repeating: ["SAFARI_BROWSER_PACING_MIN_MS": "7"], count: 3), "a step with its own pacing keeps the numbers of the run")
        // The process of a step gets the variables.
        // The rest of what `env` prints stays out of the message of a failure: it can hold a credential.
        let shown = try await CommandPacing.$variables.withValue(["SAFARI_BROWSER_PACING": "cauchy", "SAFARI_BROWSER_PACING_MIN_MS": "7"]) {
            try await CommandDispatch.runSubprocess(executable: "/usr/bin/env", arguments: [])
        }.split(separator: "\n")
        // The shell of the developer can have others of these variables, so only the two that were given are compared.
        XCTAssertEqual(shown.filter { $0.hasPrefix("SAFARI_BROWSER_PACING=") || $0.hasPrefix("SAFARI_BROWSER_PACING_MIN_MS=") }.sorted(), ["SAFARI_BROWSER_PACING=cauchy", "SAFARI_BROWSER_PACING_MIN_MS=7"])
        XCTAssertTrue(shown.contains { $0.hasPrefix("PATH=") }, "the process keeps the other variables")
    }

    // spectra-scenario: script-exec / a pacing that is not one / the values
    func testAnotherPacingIsAMistakeInTheScript() {
        for bad in ["\"fast\"", "true", "null"] {
            XCTAssertThrowsError(try ScriptInterpreter.parseScript(source: #"[{"cmd":"get url","pacing":\#(bad)}]"#, maxSteps: 9), bad) {
                XCTAssertEqual(($0 as? ScriptParseError)?.code, "invalidStepSchema", bad)
                XCTAssertTrue(($0 as? ScriptParseError)?.message.contains("'pacing' must be 'cauchy' or 'off'") == true, "the value is wrong, not the key: \($0)")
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
        let steps: [[String: Any]] = [["cmd": "get url"], ["cmd": "get url", "pacing": "cauchy"]]
        XCTAssertEqual(try DaemonDispatch.checkedSteps { try ScriptInterpreter.parseSteps([steps[0]], maxSteps: 9) }.map(\.cmd), ["get url"])
        XCTAssertThrowsError(try DaemonDispatch.checkedSteps { try ScriptInterpreter.parseSteps(steps, maxSteps: 9) }) {
            XCTAssertTrue("\($0)".contains("runs as its own command"), "\($0)")
        }
        // Its first step has a false condition and the second is the paced one, so nothing here can reach Safari.
        try TestUnixSocket.writeLine(fd: fd, line: #"{"method":"exec.runScript","params":{"steps":[{"cmd":"get url","if":"$no exists"},{"cmd":"get url","if":"$no exists","pacing":"cauchy"}]},"requestId":1}"#)
        let answer = try TestUnixSocket.readLine(fd: fd)
        close(fd)
        await server.stop()
        XCTAssertTrue(answer.contains("runs as its own command") && !answer.contains("results"), answer)
    }
}
