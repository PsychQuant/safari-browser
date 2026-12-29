import Foundation
import Darwin
import XCTest
@testable import SafariBrowser

/// Where the environment of this process is: `environ` cannot be set from Swift.
@_silgen_name("_NSGetEnviron") private func placeOfTheEnvironment() -> UnsafeMutablePointer<UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>>

/// What a caller sets and asks of a child, with Foundation's `Process` and with the one of this program.
private protocol StartsAProgram: AnyObject {
    var executableURL: URL? { get set }
    var arguments: [String]? { get set }
    var environment: [String: String]? { get set }
    var standardInput: Any? { get set }
    var standardOutput: Any? { get set }
    var standardError: Any? { get set }
    var terminationStatus: Int32 { get }
    func run() throws
    func waitUntilExit()
}
extension Process: StartsAProgram {}
extension MCPCommandProcess: StartsAProgram {}

final class MCPCommandProcessTests: XCTestCase {
    /// Outside of MCP only the characters of the arguments may differ from what Foundation's `Process` does (#566). Each
    /// way to start and to end a program is tried with both, and what the program sees has to be the same.
    // spectra-scenario: js-execution / A program is started as Foundation starts it / what a program sees
    func testAChildIsStartedAsFoundationStartsIt() throws {
        // The message of a failure shows what was seen: of a variable only its name, because its value can be a credential.
        let probe = """
        import fcntl, hashlib, json, os, resource, signal, stat, sys
        def kind(fd):
            try: s = os.fstat(fd)
            except OSError: return 'closed'
            if stat.S_ISFIFO(s.st_mode): return 'pipe'
            return 'null' if stat.S_ISCHR(s.st_mode) and s.st_rdev == os.stat('/dev/null').st_rdev else 'file'
        seen = {'arguments': sys.argv[2:], 'folder': os.getcwd(), 'environment': sorted((n, hashlib.sha256(os.fsencode(v)).hexdigest()[:12]) for n, v in os.environ.items()), 'own group': os.getpgrp() == os.getpid(), 'session': os.getsid(0),
                'umask': os.umask(0), 'nice': os.nice(0), 'blocked': sorted(int(s) for s in signal.pthread_sigmask(signal.SIG_BLOCK, [])),
                'ignored': sorted(int(s) for s in signal.valid_signals() if signal.getsignal(s) == signal.SIG_IGN), 'streams': [(kind(fd), fcntl.fcntl(fd, fcntl.F_GETFL) & os.O_ACCMODE) for fd in range(3)],
                'open': [fd for fd in range(3, 256) if kind(fd) != 'closed'], 'limits': [resource.getrlimit(r) for r in (resource.RLIMIT_NOFILE, resource.RLIMIT_CORE)]}
        open(sys.argv[1], 'w').write(json.dumps(seen, sort_keys=True))
        """
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString), file = folder.appendingPathComponent("seen")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let text = folder.appendingPathComponent("text"); try Data("echo x\n".utf8).write(to: text)
        let inherited = open("/etc/hosts", O_RDONLY); defer { close(inherited) }   // without close-on-exec

        /// What the child of each of the two saw, and how it ended.
        func seen(ignoring: Bool, _ set: (StartsAProgram) -> Void) -> [String] {
            [Process() as StartsAProgram, MCPCommandProcess(useMCPIsolation: false)].map { child in
                try? FileManager.default.removeItem(at: file)
                child.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
                child.arguments = ["-c", probe, file.path, "", "a b", "-x", "$(x) '\""]
                set(child)
                var blocked = sigset_t(), before = sigset_t(); sigemptyset(&blocked)
                let signals = ignoring ? [SIGTERM, SIGINT, SIGHUP, SIGPIPE, SIGUSR1] : [], handlers = signals.map { Darwin.signal($0, SIG_IGN) }
                if ignoring { sigaddset(&blocked, SIGUSR2); sigaddset(&blocked, SIGTERM) }
                pthread_sigmask(SIG_BLOCK, &blocked, &before)
                let started: Void? = try? child.run()
                pthread_sigmask(SIG_SETMASK, &before, nil)
                for (signal, handler) in zip(signals, handlers) { Darwin.signal(signal, handler) }
                guard started != nil else { return "not started" }
                child.waitUntilExit()
                return "\(child.terminationStatus) " + ((try? String(contentsOf: file, encoding: .utf8)) ?? "")
            }
        }
        func shell(_ line: String) -> (StartsAProgram) -> Void { { $0.executableURL = URL(fileURLWithPath: "/bin/sh"); $0.arguments = ["-c", line] } }
        func streams(_ stream: @escaping () -> Any?) -> (StartsAProgram) -> Void { { $0.standardInput = stream(); $0.standardOutput = stream(); $0.standardError = stream() } }
        func closed() -> FileHandle {
            let descriptor = open("/dev/zero", O_RDWR), handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: false)
            close(descriptor)
            return handle
        }
        let ways: [(String, start: Bool, ignoring: Bool, (StartsAProgram) -> Void)] = [
            ("as it is", true, false, { _ in }), ("signals that the parent ignores or blocks", true, true, { _ in }),
            ("no streams", true, false, streams { nil }), ("the null device", true, false, streams { FileHandle.nullDevice }), ("pipes", true, false, streams { Pipe() }),
            ("one pipe for both", true, false, { let pipe = Pipe(); $0.standardOutput = pipe; $0.standardError = pipe }),
            ("a file", true, false, { let handle = FileHandle(forUpdatingAtPath: text.path); $0.standardOutput = handle; $0.standardError = handle }),
            ("a stream that is closed", true, false, { $0.standardInput = closed() }), ("three of them", true, false, streams(closed)),
            ("an empty environment", true, false, { $0.environment = [:] }), ("a variable without a name", true, false, { $0.environment = ["": "x", "PATH": "/bin"] }),
            ("one with = in its name", true, false, { $0.environment = ["A=B": "c", "PATH": "/bin"] }), ("an environment", true, false, { $0.environment = ["A": "b=c", "PATH": "/bin"] }),
            ("exit 3", true, false, shell("exit 3")), ("exit 255", true, false, shell("exit 255")), ("KILL", true, false, shell("kill -KILL $$")), ("TERM", true, false, shell("kill -TERM $$")),
            ("no such program", false, false, { $0.executableURL = folder.appendingPathComponent("none") }), ("a folder", false, false, { $0.executableURL = folder }),
            ("a file that is no program", false, false, { $0.executableURL = text }),
        ]
        for (what, starts, ignoring, set) in ways {
            let both = seen(ignoring: ignoring, set)
            XCTAssertEqual(both[1], both[0], what)
            XCTAssertEqual(both[0] != "not started", starts, "\(what): \(both[0])")
        }
    }

    /// Without an environment of its own a program gets that of its parent, also what no dictionary of strings can hold.
    // spectra-scenario: js-execution / A program is started as Foundation starts it / an environment that is no text
    func testTheEnvironmentIsHandedOnByteForByte() throws {
        let entries: [[UInt8]] = [Array("=without a name".utf8), Array("NO EQUALS SIGN".utf8), Array("TWICE=1".utf8), Array("TWICE=2".utf8), Array("BYTES=a".utf8) + [0xFF, 0x62], [0xFE, 0x3D, 0x31], Array("K=\u{e9}".utf8)]
        let own = UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>.allocate(capacity: entries.count + 1)
        for (index, entry) in entries.enumerated() { own[index] = (entry + [0]).withUnsafeBufferPointer { strdup(UnsafeRawPointer($0.baseAddress!).assumingMemoryBound(to: CChar.self)) } }
        own[entries.count] = nil
        defer { for index in entries.indices { free(own[index]) }; own.deallocate() }
        let seen = try [Process() as StartsAProgram, MCPCommandProcess(useMCPIsolation: false)].map { child -> Data in
            let out = Pipe()
            child.executableURL = URL(fileURLWithPath: "/usr/bin/env"); child.arguments = []; child.standardOutput = out
            let before = placeOfTheEnvironment().pointee
            placeOfTheEnvironment().pointee = own
            defer { placeOfTheEnvironment().pointee = before }
            try child.run()
            let data = out.fileHandleForReading.readDataToEndOfFile()
            child.waitUntilExit()
            return data
        }
        XCTAssertEqual(seen[0], Data(entries.map { $0 + [0x0A] }.joined()))
        XCTAssertEqual(seen[1], seen[0])
    }

    /// `Process` ends the whole program for a NUL; here it is an error, and nothing is started.
    // spectra-scenario: js-execution / A program is started as Foundation starts it / a NUL in what it is given
    func testANULInWhatAProgramIsGivenIsAnError() {
        for isolated in [false, true] {
            let argument = fixture("pass", isolated: isolated), name = fixture("pass", isolated: isolated), value = fixture("pass", isolated: isolated)
            argument.arguments?.append("a\0b"); name.environment = ["A\0B": "1"]; value.environment = ["A": "1\02"]
            for child in [argument, name, value] {
                XCTAssertThrowsError(try child.run()) { XCTAssertEqual(($0 as NSError).code, Int(EINVAL)) }
                XCTAssertEqual(child.processIdentifier, 0)
            }
        }
    }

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

    /// `daemon start` uses it when the log cannot be opened, and a child has to start with it.
    func testTheNullDeviceIsAStreamLikeAnyOther() throws {
        for isolated in [false, true] {
            let child = fixture("import os,sys; print('x'); print('y', file=sys.stderr); sys.exit(0 if sys.stdin.read() == '' and os.fstat(1).st_rdev == os.stat('/dev/null').st_rdev else 3)", isolated: isolated)
            (child.standardInput, child.standardOutput, child.standardError) = (FileHandle.nullDevice, FileHandle.nullDevice, FileHandle.nullDevice)
            try child.run()
            child.waitUntilExit()
            XCTAssertEqual(child.terminationStatus, 0, "isolated=\(isolated)")
        }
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
