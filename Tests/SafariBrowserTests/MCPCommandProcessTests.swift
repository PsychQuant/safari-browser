import Foundation
import Darwin
import XCTest
@testable import SafariBrowser

final class MCPCommandProcessTests: XCTestCase {
    private func fixture(_ script: String, isolated: Bool = true) -> MCPCommandProcess {
        let child = MCPCommandProcess(useMCPIsolation: isolated)
        child.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
        child.arguments = ["-c", script]
        return child
    }

    func testNilEnvironmentInheritsForOrdinaryAndMCPChildren() throws {
        let expected = try XCTUnwrap(ProcessInfo.processInfo.environment["PATH"])
        for isolated in [false, true] {
            let output = Pipe()
            let child = fixture("import os,sys; print('inherited' if os.environ.get('PATH') == sys.argv[1] else 'missing')", isolated: isolated)
            child.arguments!.append(expected)
            child.standardOutput = output
            try child.run()
            let actual = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            child.waitUntilExit()
            XCTAssertEqual(actual, "inherited\n", "isolated=\(isolated)")
            XCTAssertEqual(child.terminationStatus, 0)
        }
    }

    func testExplicitEmptyEnvironmentDoesNotInheritOrdinaryChildVariables() throws {
        let output = Pipe()
        let child = fixture("import os; print('present' if 'PATH' in os.environ else 'absent')", isolated: false)
        child.environment = [:]
        child.standardOutput = output
        try child.run()
        let actual = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        child.waitUntilExit()
        XCTAssertEqual(actual, "absent\n")
        XCTAssertEqual(child.terminationStatus, 0)
    }

    /// #566: Foundation's `Process` takes these characters apart, and Swift then still calls the two texts equal.
    // spectra-scenario: js-execution / A script reaches Safari with its characters as they are / without a daemon
    func testAChildGetsTheCharactersOfAnArgumentAsTheyAre() async throws {
        let text = "Jos\u{E9} \u{304C} \u{D55C} e\u{301}"
        for isolated in [false, true] {
            let output = Pipe()
            let child = fixture("import os,sys; print(os.fsencode(sys.argv[1]).hex())", isolated: isolated)
            child.arguments!.append(text)
            child.standardOutput = output
            try child.run()
            let got = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            child.waitUntilExit()
            XCTAssertEqual(got, text.utf8.map { String(format: "%02x", $0) }.joined() + "\n", "isolated=\(isolated)")
        }
        // The two ways to Safari: the script of a command, and a step that is a command of its own.
        let script = try await SafariBridge.runShell("/usr/bin/osascript", ["-e", "return \"\(text)\""])
        XCTAssertEqual(Array(script.utf8), Array(text.utf8))
        let step = try await CommandDispatch.runSubprocess(executable: "/bin/echo", arguments: [text])
        XCTAssertEqual(Array(step.utf8), Array(text.utf8))
    }

    func testMCPInheritsGroupButOthersGetOneOfTheirOwn() throws {
        for isolated in [true, false] {
            let output = Pipe()
            let child = fixture("import os; print(os.getpgrp())", isolated: isolated)
            child.standardOutput = output
            try child.run()
            let text = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            child.waitUntilExit()
            let group = try XCTUnwrap(Int32(text.trimmingCharacters(in: .whitespacesAndNewlines)))
            if isolated { XCTAssertEqual(group, getpgrp()) }
            else { XCTAssertNotEqual(group, getpgrp()) }
            XCTAssertEqual(child.terminationStatus, 0)
        }
    }

    /// A program started from a shell with `trap '' TERM` ignores the signal, and so does every child that it does not
    /// give the usual handling. A daemon started so could not be ended with `kill`.
    func testAChildOutsideMCPDoesNotIgnoreWhatItsParentIgnores() throws {
        let signals = [SIGTERM, SIGINT, SIGHUP], before = signals.map { Darwin.signal($0, SIG_IGN) }
        defer { for (signal, handler) in zip(signals, before) { Darwin.signal(signal, handler) } }
        let output = Pipe()
        let child = fixture("import signal; print([signal.getsignal(s) == signal.SIG_IGN for s in (signal.SIGTERM, signal.SIGINT, signal.SIGHUP)])", isolated: false)
        child.standardOutput = output
        try child.run()
        let ignored = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        child.waitUntilExit()
        XCTAssertEqual(ignored, "[False, False, False]\n")
    }

    func testLiteralArgvEnvironmentAndPipes() throws {
        let input = Pipe(), output = Pipe(), errors = Pipe()
        let child = fixture("import sys,os; sys.stdout.buffer.write(sys.stdin.buffer.read()); print(sys.argv[1],file=sys.stderr); print(os.environ['MCP_FIXTURE'],file=sys.stderr); sys.exit(7)")
        child.arguments!.append("--literal $() ' a b")
        child.environment = ["MCP_FIXTURE": "injected"]
        child.standardInput = input
        child.standardOutput = output
        child.standardError = errors
        try child.run()
        input.fileHandleForWriting.write(Data([0, 10, 255]))
        try input.fileHandleForWriting.close()
        XCTAssertEqual(output.fileHandleForReading.readDataToEndOfFile(), Data([0, 10, 255]))
        XCTAssertEqual(String(decoding: errors.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self), "--literal $() ' a b\ninjected\n")
        child.waitUntilExit()
        XCTAssertEqual(child.terminationStatus, 7)
        XCTAssertFalse(child.isRunning)
        var status: Int32 = 0
        XCTAssertEqual(waitpid(child.processIdentifier, &status, WNOHANG), -1)
        XCTAssertEqual(errno, ECHILD)
    }

    /// The reaper is handed the pid `posix_spawn` filled in (#393): the pid the child has is the one reported,
    /// the one whose exit status is collected, and the one released.
    func testTheSpawnedPidIsTheOneReportedAndReaped() throws {
        let output = Pipe()
        let child = MCPCommandProcess(useMCPIsolation: true)
        child.executableURL = URL(fileURLWithPath: "/bin/sh")
        child.arguments = ["-c", "echo $$; exit 23"]
        child.standardOutput = output
        try child.run()
        let reported = child.processIdentifier
        let text = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        child.waitUntilExit()
        XCTAssertGreaterThan(reported, 0)
        XCTAssertEqual(Int32(text.trimmingCharacters(in: .whitespacesAndNewlines)), reported)
        XCTAssertEqual(child.terminationStatus, 23)
        XCTAssertFalse(child.isRunning)
        XCTAssertEqual(child.processIdentifier, reported)
        var status: Int32 = 0
        XCTAssertEqual(waitpid(reported, &status, WNOHANG), -1)
        XCTAssertEqual(errno, ECHILD)
    }

    func testForceKillOnlyOwnedChildAndRepeatedSignalsAreSafe() throws {
        let output = Pipe()
        let child = fixture("import signal,time; signal.signal(signal.SIGTERM, signal.SIG_IGN); print('ready',flush=True); time.sleep(30)")
        child.standardOutput = output
        try child.run()
        XCTAssertEqual(String(decoding: try XCTUnwrap(output.fileHandleForReading.read(upToCount: 6)), as: UTF8.self), "ready\n")
        child.terminate()
        child.forceKill()
        child.waitUntilExit()
        XCTAssertFalse(child.isRunning)
        XCTAssertNotEqual(child.terminationStatus, 0)
        for _ in 0..<10 { child.terminate(); child.forceKill(); child.waitUntilExit() }
    }

    func testNilMeansNullDeviceAndFileHandleOutputWorks() throws {
        let output = Pipe()
        let child = fixture("import sys; print(len(sys.stdin.buffer.read()))")
        child.standardInput = nil
        child.standardOutput = output.fileHandleForWriting
        try child.run()
        try output.fileHandleForWriting.close()
        XCTAssertEqual(String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self), "0\n")
        child.waitUntilExit()
        XCTAssertEqual(child.terminationStatus, 0)
    }

    func testUnrelatedDescriptorsDoNotLeakIntoChild() throws {
        let descriptor = Darwin.open("/dev/null", O_RDONLY)
        XCTAssertGreaterThanOrEqual(descriptor, 0)
        defer { Darwin.close(descriptor) }
        XCTAssertEqual(fcntl(descriptor, F_SETFD, 0), 0)
        let output = Pipe()
        let child = fixture("import os,sys;\ntry: os.fstat(int(sys.argv[1])); print('leaked')\nexcept OSError: print('closed')")
        child.arguments!.append(String(descriptor))
        child.standardOutput = output
        try child.run()
        XCTAssertEqual(String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self), "closed\n")
        child.waitUntilExit()
        XCTAssertEqual(child.terminationStatus, 0)
    }

    func testConcurrentWaitAndSignalsShareReapingOwnership() throws {
        for _ in 0..<12 {
            let child = fixture("pass")
            try child.run()
            let work = DispatchGroup()
            work.enter()
            DispatchQueue.global().async {
                child.waitUntilExit()
                work.leave()
            }
            work.enter()
            DispatchQueue.global().async {
                for _ in 0..<20 { child.terminate(); child.forceKill() }
                work.leave()
            }
            XCTAssertEqual(work.wait(timeout: .now() + 3), .success)
            XCTAssertFalse(child.isRunning)
            var status: Int32 = 0
            XCTAssertEqual(waitpid(child.processIdentifier, &status, WNOHANG), -1)
            XCTAssertEqual(errno, ECHILD)
        }
    }

    func testMissingExecutableUnsupportedStreamAndNULFailBeforeLaunch() {
        let missing = fixture("pass")
        missing.executableURL = URL(fileURLWithPath: "/no/such/mcp-program")
        XCTAssertThrowsError(try missing.run())
        let stream = fixture("pass")
        stream.standardOutput = "bad stream"
        XCTAssertThrowsError(try stream.run())
        let nul = fixture("pass\0")
        XCTAssertThrowsError(try nul.run())
    }
    func testExternalFixtureCannotWriteDelayedEffectAfterTermination() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let marker = directory.appendingPathComponent("late-effect")
        let output = Pipe()
        let child = fixture("import pathlib,sys,time; print('ready',flush=True); time.sleep(0.3); pathlib.Path(sys.argv[1]).write_text('late')")
        child.arguments!.append(marker.path)
        child.standardOutput = output
        try child.run()
        XCTAssertEqual(String(decoding: try XCTUnwrap(output.fileHandleForReading.read(upToCount: 6)), as: UTF8.self), "ready\n")
        child.terminate()
        child.waitUntilExit()
        XCTAssertNotEqual(child.terminationStatus, 0)
        XCTAssertFalse(FileManager.default.fileExists(atPath: marker.path))
    }

}
