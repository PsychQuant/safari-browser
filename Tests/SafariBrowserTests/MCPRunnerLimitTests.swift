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

    /// #535: the same through the command itself. A `wait` of 3 seconds cannot end within the half second that it gets,
    /// however busy the machine is; with a longer limit it would. The text of the error depends on how far the call came.
    func testTheLimitOfTheCommandEndsACall() throws {
        for mode in ["persistent", "isolated"] {
            let (result, reply) = try Self.waitThroughTheCommand(milliseconds: 3000, ["--worker-mode", mode, "--timeout", "0.5"])
            XCTAssertEqual(result?["isError"], .bool(true), "\(mode): \(reply)")
            XCTAssertNotEqual(result?["structuredContent"]?["exit_code"], .int(0), mode)
        }
    }

    /// The result of one call of `safari.wait` through the real `safari-browser mcp`, and the reply as it came.
    static func waitThroughTheCommand(milliseconds: Int, _ options: [String], environment: [String: String]? = nil) throws -> (JSONValue?, String) {
        let child = Process(), input = Pipe(), output = Pipe()
        child.executableURL = Bundle(for: Self.self).bundleURL.deletingLastPathComponent().appendingPathComponent("safari-browser")
        child.arguments = ["mcp"] + options
        if let environment { child.environment = environment }
        (child.standardInput, child.standardOutput, child.standardError) = (input, output, FileHandle.nullDevice)
        try child.run()
        let request: JSONValue = .object([
            "jsonrpc": .string("2.0"), "id": .int(1), "method": .string("tools/call"),
            "params": .object(["name": .string("safari.wait"), "arguments": .object(["positionals": .object(["milliseconds": .string("\(milliseconds)")])]),
                "_meta": .object([MCPSession.versionKey: .string(MCPSession.modernVersion), MCPSession.capabilitiesKey: .object([:])])])
        ])
        try input.fileHandleForWriting.write(contentsOf: request.encoded() + Data("\n".utf8))
        var reply = Data()
        while !reply.contains(0x0A) {   // the call has an answer, or the program has ended
            let more = output.fileHandleForReading.availableData
            if more.isEmpty { break }
            reply += more
        }
        try input.fileHandleForWriting.close()
        child.waitUntilExit()
        return (try? JSONDecoder().decode(JSONValue.self, from: reply)["result"], String(decoding: reply, as: UTF8.self))
    }
}
