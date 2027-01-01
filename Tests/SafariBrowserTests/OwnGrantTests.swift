import XCTest
@testable import SafariBrowser

/// #400: whose permissions a run uses. None of these tests asks macOS for a permission.
final class OwnGrantTests: XCTestCase {
    // spectra-scenario: permission-attribution / Permission-free fixed delay / Permission-free fixed delay
    func testOnlyAStandaloneFixedWaitSkipsPermissionDiscovery() {
        for value in ["0", "0012", String(UInt64.max / 1_000_000)] {
            let decision = OwnGrant.decide(arguments: ["wait", value], environment: [:],
                hostIsTrusted: { XCTFail("checked a host for a timer"); return false },
                isOwn: { XCTFail("checked process attribution"); return false },
                host: { XCTFail("read host permissions"); return self.none },
                own: { XCTFail("spawned a permission probe"); return nil })
            XCTAssertEqual(decision, .keep(.notNeeded))
        }
        for args in [["wait"], ["wait", "-1"], ["wait", ""], ["wait", String(Int.max)],
                     ["wait", "0", "--profile", "Work"], ["wait", "--for-url", "x"],
                     ["wait", "--js", "true"], ["wait", "--jitter", "cauchy"], ["js", "0"]] {
            XCTAssertEqual(decide(args, own: all), .startAnew, "\(args)")
        }
    }

    private let all = PermissionState(accessibility: true, screenRecording: true, fullDiskAccess: true, safari: .granted, systemEvents: .granted)
    private let none = PermissionState(accessibility: false, screenRecording: false, fullDiskAccess: false, safari: .granted, systemEvents: .unknown)

    private func decide(_ arguments: [String] = ["js", "1"], _ environment: [String: String] = [:], trusted: Bool = false, isOwn: Bool? = false,
                        host: PermissionState? = nil, own: PermissionState?) -> OwnGrant.Decision {
        OwnGrant.decide(arguments: arguments, environment: environment, hostIsTrusted: { trusted }, isOwn: { isOwn },
                        host: { host ?? self.none }, own: { own })
    }

    // spectra-scenario: permission-attribution / The host has no Accessibility / the host has no Accessibility
    func testTheOwnGrantIsUsedWhenTheHostHasNone() {
        XCTAssertEqual(decide(own: all), .startAnew)
        XCTAssertEqual(decide(["daemon", "__serve"], own: all), .startAnew)
        XCTAssertEqual(decide(["mcp"], own: all), .startAnew)
    }

    // spectra-scenario: permission-attribution / The host has no Accessibility / what is kept
    func testWhatWorksTodayIsKept() {
        XCTAssertEqual(decide(trusted: true, own: all), .keep(.hostIsEnough))
        XCTAssertEqual(decide(isOwn: true, own: all), .keep(.alreadyOwn))
        XCTAssertEqual(decide(isOwn: nil, own: all), .keep(.unsupported))
        XCTAssertEqual(decide(own: nil), .keep(.ownUnreadable))
        for change: (inout PermissionState) -> Void in [{ $0.accessibility = false }, { $0.safari = .wouldAsk }, { $0.safari = .denied }, { $0.safari = .unknown }] {
            var own = all
            change(&own)
            XCTAssertEqual(decide(own: own), .keep(.ownNotEnough), "\(own)")
        }
        // A permission that the host has is not given up for Accessibility, and one that neither has is no reason.
        var host = none, own = all
        own.screenRecording = false
        XCTAssertEqual(decide(host: host, own: own), .startAnew)
        host.screenRecording = true
        XCTAssertEqual(decide(host: host, own: own), .keep(.ownNotEnough))
        // Documents, Downloads and the like belong to the responsible process too: without Full Disk Access macOS would ask.
        own = all
        own.fullDiskAccess = false
        XCTAssertEqual(decide(own: own), .keep(.ownNotEnough))
    }

    // spectra-scenario: permission-attribution / Switched off
    func testItCanBeSwitchedOff() {
        for value in ["off", "OFF", "0", "no", "false"] { XCTAssertEqual(decide([ "js", "1"], [OwnGrant.key: value], own: all), .keep(.switchedOff)) }
        XCTAssertEqual(decide(["js", "1"], [OwnGrant.key: "on"], own: all), .startAnew)
    }

    // spectra-scenario: permission-attribution / The run goes on in the same process
    func testARunStartsAnewOnce() {
        XCTAssertEqual(decide(["js", "1"], [OwnGrant.key: OwnGrant.active], own: all), .keep(.startedAnew))
    }

    /// The child that reads the own grant costs a process, so a run that needs none of it does not start one.
    func testTheChildIsAskedOnlyWhenItsAnswerCounts() {
        func quiet(_ arguments: [String], trusted: Bool = false) -> OwnGrant.Decision {
            OwnGrant.decide(arguments: arguments, environment: [:], hostIsTrusted: { trusted }, isOwn: { false },
                            host: { XCTFail("the host was read"); return self.none }, own: { XCTFail("a child was started"); return nil })
        }
        for arguments in [[], ["--version"], ["help"], ["js", "--help"], ["js", "-h"], ["setup"], ["setup", "--check"], ["__mcp-exec", "js"], [OwnGrant.reader]] {
            XCTAssertEqual(quiet(arguments), .keep(.notNeeded), "\(arguments)")
        }
        XCTAssertEqual(quiet(["js", "1"], trusted: true), .keep(.hostIsEnough))
    }

    // spectra-scenario: permission-attribution / A server that starts before Safari / what was written down
    func testARightThatCannotBeReadIsKnownFromBefore() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("sb-own-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("a/b")
        func after(_ right: PermissionState.Automation, _ identity: String? = "TEAM one") -> PermissionState.Automation {
            var state = all
            state.safari = right
            let result = OwnGrant.remembering(state, file: file, identity: { identity })
            XCTAssertEqual(result.isSafariRemembered, right == .unknown && result.safari == .granted)
            return result.safari
        }
        XCTAssertEqual(after(.unknown), .unknown)
        XCTAssertEqual(after(.granted), .granted)
        XCTAssertEqual(after(.unknown), .granted)
        XCTAssertEqual(after(.unknown, "another build"), .unknown)
        XCTAssertEqual(after(.unknown, nil), .unknown)
        for lost in [PermissionState.Automation.denied, .wouldAsk] {
            _ = after(.granted)
            XCTAssertEqual(after(lost), lost)
            XCTAssertEqual(after(.unknown), .unknown, "what was written down is gone")
        }
        _ = (after(.granted), after(.granted, "another copy"), after(.denied, "another copy"))
        XCTAssertEqual(after(.unknown), .granted, "another copy changes its own line only")
        XCTAssertEqual(after(.unknown, "another copy"), .unknown)
    }

    func testACopyAtAnotherPathIsAnotherProgram() {
        func id(_ path: String?, adHoc: Bool = false) -> String? {
            OwnGrant.identity(signature: .init(identifier: "one", team: "TEAM", isAdHoc: adHoc, codeHash: "abc"), path: path)
        }
        XCTAssertEqual(id("/a/safari-browser"), "TEAM one /a/safari-browser")
        XCTAssertNotEqual(id("/a/safari-browser"), id("/b/safari-browser"))
        XCTAssertEqual(id("/a/safari-browser", adHoc: true), "abc /a/safari-browser")
        XCTAssertNil(id(nil))
        XCTAssertNil(id("/a\nTEAM one /b"))
        XCTAssertNil(OwnGrant.identity(signature: nil, path: "/a"))
    }

    /// A worker of the MCP server is not responsible for itself; the server is.
    func testAWorkerOfTheProgramUsesTheOwnGrantToo() {
        let me = getpid()
        func used(_ responsible: pid_t?, _ path: String) -> Bool {
            OwnGrant.isUsed(responsible: responsible, path: { $0 == me ? "/bin/safari-browser" : path }, inATest: false)
        }
        XCTAssertTrue(used(me, ""))
        XCTAssertTrue(used(me + 1, "/bin/safari-browser"))
        XCTAssertFalse(used(me + 1, "/Applications/Terminal"))
        XCTAssertFalse(used(nil, "/bin/safari-browser"))
    }

    func testAFileThatIsNotThereSaysNothingAboutFullDiskAccess() {
        func reads(_ errors: [String: Int32]) -> Bool { PermissionState.readsProtectedFiles(["a", "b"], open: { errors[$0] ?? ENOENT }) }
        XCTAssertTrue(reads(["a": 0, "b": EPERM]))
        XCTAssertFalse(reads(["a": EPERM, "b": 0]))
        XCTAssertTrue(reads(["b": 0]))
        XCTAssertFalse(reads(["b": EPERM]))
        XCTAssertFalse(reads([:]))
        // With none of them on this Mac the answer would always be no, and the own grant would never be used.
        XCTAssertTrue(FileManager.default.fileExists(atPath: PermissionState.protectedFiles[0]), "the first file is gone from this macOS")
    }

    // MARK: - The program itself

    private func program() throws -> URL {
        let url = Bundle(for: Self.self).bundleURL.deletingLastPathComponent().appendingPathComponent("safari-browser")
        guard FileManager.default.isExecutableFile(atPath: url.path) else { throw XCTSkip("the program is not built") }
        return url
    }

    private func run(_ arguments: [String], input: String = "", environment: [String: String] = [:]) throws -> (output: String, status: Int32, id: Int32) {
        let process = Process(), output = Pipe(), inputPipe = Pipe()
        process.executableURL = try program()
        process.arguments = arguments
        process.environment = ProcessInfo.processInfo.environment.filter { $0.key != OwnGrant.key }.merging(environment) { $1 }
        process.standardOutput = output
        process.standardInput = inputPipe
        try process.run()
        inputPipe.fileHandleForWriting.write(Data(input.utf8))
        try inputPipe.fileHandleForWriting.close()
        let text = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        return (text, process.terminationStatus, process.processIdentifier)
    }

    // spectra-scenario: permission-attribution / The run goes on in the same process / the same process goes on
    func testTheRestartKeepsTheProcessAndItsInput() throws {
        try XCTSkipIf(OwnGrant.isOwnResponsibleProcess() == nil, "this macOS does not tell which process is responsible")
        let run = try run([OwnGrant.reader, "--start-anew"], input: "from the pipe\n")
        XCTAssertEqual(run.status, 0)
        XCTAssertEqual(run.output, "\(run.id)\n\(run.id) \(run.id) from the pipe\n")
    }

    func testTheReaderPrintsTheStateAndNothingElse() throws {
        let run = try run([OwnGrant.reader])
        XCTAssertEqual(run.status, 0)
        XCTAssertNoThrow(try JSONDecoder().decode(PermissionState.self, from: Data(run.output.utf8)))
    }

    // spectra-scenario: permission-attribution / setup without a terminal
    func testSetupAsksForNothingWithoutATerminal() throws {
        let run = try run(["setup"])
        XCTAssertFalse(run.output.contains("Requesting"), run.output)
        XCTAssertTrue(run.output.contains("does not look like an interactive terminal") || run.output.contains("nothing to request"), run.output)
    }

    // MARK: - What is said

    // spectra-scenario: permission-attribution / Two states
    func testTheReportSaysWhoseIsUsed() {
        func status(_ current: PermissionState, _ own: PermissionState?, isOwn: Bool? = false, isOff: Bool = false) -> String {
            SetupCommand.status(current: current, own: own, isOwn: isOwn, isOff: isOff, host: "Term\u{1B}inal")
        }
        let both = status(none, all)
        XCTAssertTrue(both.contains("What started this run (Term"), both)
        XCTAssertFalse(both.contains("\u{1B}"))
        XCTAssertTrue(both.contains("use what safari-browser itself has."), both)
        XCTAssertTrue(both.contains("? Automation of System Events: cannot be read"), both)
        XCTAssertTrue(status(all, all).hasSuffix("use what the run was started from has."))
        XCTAssertTrue(status(none, none).contains("until safari-browser itself has"))
        XCTAssertTrue(status(none, nil).contains("could not be read"))
        XCTAssertTrue(status(none, nil, isOff: true).contains("SAFARI_BROWSER_OWN_GRANT is off"))
        XCTAssertFalse(status(all, all, isOwn: true).contains("What started this run"))
    }

    func testWhatSetupAsksForAndWhenItIsReady() {
        XCTAssertEqual(SetupCommand.missing(in: all), [])
        XCTAssertTrue(SetupCommand.isReady(all, forItself: true))
        var state = all
        state.systemEvents = .wouldAsk
        XCTAssertEqual(SetupCommand.missing(in: state), ["System Events"], "a native upload sends the person here for it")
        XCTAssertTrue(SetupCommand.isReady(state, forItself: true))
        state = all
        state.fullDiskAccess = false
        XCTAssertEqual(SetupCommand.missing(in: state), [], "it cannot be asked for")
        XCTAssertFalse(SetupCommand.isReady(state, forItself: true))
        XCTAssertTrue(SetupCommand.isReady(state, forItself: false))
        for change: (inout PermissionState) -> Void in [{ $0.accessibility = false }, { $0.screenRecording = false }, { $0.safari = .wouldAsk }] {
            var state = all
            change(&state)
            XCTAssertEqual(SetupCommand.missing(in: state).count, 1)
            XCTAssertFalse(SetupCommand.isReady(state, forItself: true), "\(state)")
        }
    }

    // spectra-scenario: permission-attribution / System Events was never allowed
    func testANativeUploadStopsBeforeMacOSWouldAsk() throws {
        for state in [PermissionState.Automation.wouldAsk, .denied, .unknown] {
            var started = 0
            XCTAssertThrowsError(try OwnGrant.checkSystemEvents(isUsed: { true }, start: { started += 1 }, read: { state }, pause: {})) {
                XCTAssertTrue("\($0)".contains("safari-browser setup"), "\($0)")
            }
            XCTAssertEqual(started, 1)
        }
        XCTAssertNoThrow(try OwnGrant.checkSystemEvents(isUsed: { true }, start: {}, read: { .granted }))
        var answers: [PermissionState.Automation] = [.granted, .unknown, .unknown]
        XCTAssertNoThrow(try OwnGrant.checkSystemEvents(isUsed: { true }, start: {}, read: { answers.removeLast() }, pause: {}), "it is still starting")
        XCTAssertNoThrow(try OwnGrant.checkSystemEvents(isUsed: { false }, start: { XCTFail("started") }, read: { XCTFail("read"); return .denied }))
    }

    private struct Refused: Error {}

    // spectra-scenario: permission-attribution / System Events was never allowed / nothing was touched
    func testTheCommandsThatUseSystemEventsLookBeforeTheyTouchAnything() async throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("sb-own-\(UUID().uuidString).txt")
        try Data("x".utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        let upload = WindowLevelFakeSafari()
        let name = await MainActor.run { UploadTestBoards.make().name }
        let dialog = UploadCommand.FileDialog(prepare: { XCTFail("prepared") }, run: { _ in XCTFail("no worker") },
                                              pasteboard: { UploadTestBoards.make(name: name) }, allowed: { throw Refused() })
        let error = await UploadCommand.$fileDialog.withValue(dialog) { await upload.run(UploadCommand.self, ["--native", "#file", file.path]) }
        XCTAssertTrue(error is Refused, String(describing: error))
        XCTAssertEqual(upload.scripts, [])

        let window = WindowLevelFakeSafari()
        var surroundings = ProfileWindow.Surroundings()
        surroundings.session = GUISession(readDictionary: { ["CGSSessionScreenIsLocked": false] })
        surroundings.allowed = { throw Refused() }
        let second = await ProfileWindow.$surroundings.withValue(surroundings) {
            await window.run(OpenCommand.self, ["--new-window", "--allow-hid", "--profile", "Work", "https://example.org"])
        }
        XCTAssertTrue(second is Refused, String(describing: second))
        XCTAssertEqual(window.scripts, [])
    }
}
