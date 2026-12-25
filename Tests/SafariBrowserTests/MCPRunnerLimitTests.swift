import XCTest
@testable import SafariBrowser

/// #505: `mcp` hands its limits to the runner as they were given, in both worker modes. Read from the runner and not
/// from a clock, so a busy machine does not matter.
final class MCPRunnerLimitTests: XCTestCase {

    private func limit(_ name: String, of runner: Any) throws -> Double {
        let config = try XCTUnwrap(Mirror(reflecting: runner).descendant("config"), "\(type(of: runner)) keeps its limits in `config`")
        return try XCTUnwrap(Mirror(reflecting: config).descendant(name) as? Double, name)
    }

    func testTheLimitsReachTheRunnerAsGiven() throws {
        let executable = URL(fileURLWithPath: "/usr/bin/true")
        for seconds in [0.001, 0.3, 45, 86400] {
            for mode in ["persistent", "isolated"] {
                let command = try MCPCommand.parse(["--worker-mode", mode, "--timeout", "\(seconds)", "--worker-idle-timeout", "7"])
                let runner = command.makeRunner(executable: executable)
                XCTAssertEqual(runner is MCPPersistentRunner, mode == "persistent")
                XCTAssertEqual(try limit("timeout", of: runner), seconds, mode)
                guard mode == "persistent" else { continue }
                XCTAssertEqual(try limit("idleTimeout", of: runner), 7)
                let oneShot = try XCTUnwrap(Mirror(reflecting: runner).descendant("isolatedRunner"))
                XCTAssertEqual(try limit("timeout", of: oneShot), seconds, "the runner that takes a call too large for a worker")
            }
        }
    }
}
