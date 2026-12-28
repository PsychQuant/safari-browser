import Foundation
import XCTest
@testable import SafariBrowser

/// A script from the library whose steps have a pacing (#289): the run, the step and its checks (#493).
final class PacedScriptTests: XCTestCase {
    private let bad = ["SAFARI_BROWSER_PACING_MIN_MS": "x", BlockingDialogGate.optOutVariable: "1"]

    /// The pacing that each process of a step is started with, and whether it keeps away from the daemon.
    private final class Started: @unchecked Sendable {
        private let lock = NSLock()
        private var all: [(what: String, pacing: String, avoids: Bool)] = []
        func add(_ arguments: [String]) { lock.withLock { all.append((arguments.first ?? "", CommandPacing.variables[CommandPacing.key] ?? "-", CommandDispatch.avoidsDaemon)) } }
        var seen: [(what: String, pacing: String, avoids: Bool)] { lock.withLock { all } }
    }

    private func run(_ steps: String, params: String = "", _ options: [String] = [], environment: [String: String]) async throws -> Started {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("paced-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try Data(#"{"description": "d", \#(params)"steps": \#(steps)}"#.utf8).write(to: folder.appendingPathComponent("s.json"))
        let started = Started(), library = ScriptLibrary(workingDirectory: folder, home: folder, directory: folder.path)
        let command = try XCTUnwrap(try SafariBrowser.parseAsRoot(["script", "run", "s", "--window-id", "101"] + options) as? ScriptCommand.Run)
        let processes = ScriptProcesses(step: { _, arguments, _ in started.add(arguments); return "true" }, osascript: { _, _ in started.add(["osascript"]); return "" })
        do { _ = try await command.execute(library: library, environment: environment, processes: processes, note: { _ in }) } catch {
            XCTAssertTrue(started.seen.isEmpty, "\(started.seen)")
            throw error
        }
        return started
    }

    /// The pacing of a run does not take the place of what keeps a secret out of the daemon's log, nor the other way round.
    // spectra-scenario: command-pacing / A flag for one run / a step of a run with a secret
    func testAPacedStepWithASecretKeepsAwayFromTheDaemonAsWell() async throws {
        let shown = try await CommandPacing.$variables.withValue([CommandPacing.key: "cauchy"]) {
            try await CommandDispatch.$avoidsDaemon.withValue(true) { try await CommandDispatch.runSubprocess(executable: "/usr/bin/env", arguments: []) }
        }.split(separator: "\n")
        for line in ["\(CommandPacing.key)=cauchy", "\(MCPWorkerContext.directKey)=1"] { XCTAssertEqual(shown.filter { $0 == line }.count, 1, line) }
    }

    // spectra-scenario: command-pacing / A flag for one run / a check of a step
    func testTheChecksOfAStepHaveItsPacing() async throws {
        let steps = #"[{"cmd": "get url"}, {"cmd": "get url", "pacing": "cauchy", "after": {"js": "f()", "equals": "true"}}, {"cmd": "get url", "pacing": "off"}]"#
        let started = try await run(steps, environment: [BlockingDialogGate.optOutVariable: "1"])
        XCTAssertEqual(started.seen.map(\.pacing), ["-", "cauchy", "cauchy", "off"], "\(started.seen)")
    }

    // spectra-scenario: command-pacing / A flag for one run / a number that a paced step of a script cannot use
    func testANumberThatCannotBeUsedStopsAScriptBeforeItsFirstStep() async throws {
        for (pacing, stops) in [("cauchy", true), ("off", false)] {
            let steps = #"[{"cmd": "get url"}, {"cmd": "get url", "pacing": "\#(pacing)"}]"#
            do {
                let started = try await run(steps, environment: bad)
                XCTAssertFalse(stops); XCTAssertEqual(started.seen.count, 2)
            } catch { XCTAssertTrue(stops && "\(error)".contains("SAFARI_BROWSER_PACING_MIN_MS must be a finite number"), "\(error)") }
        }
    }
}
