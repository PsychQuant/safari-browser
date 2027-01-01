import AppKit
import XCTest
@testable import SafariBrowser

/// #104, #101 — a native upload uses the clipboard and brings Safari to the front. Whoever gave the flag may not be the
/// person at the Mac, so the `non-interference` spec asks for a warning on stderr *before* either happens. (Since #494
/// the dialog never opens without the flag; `ForegroundTests` checks that.)
///
/// The steps are run by `UploadCommand.runNativeUpload`, which the command itself calls, against a private pasteboard.
/// Safari is only the closure that stands for the worker: what the worker does there is not seen here.
@MainActor
final class InterferenceWarningTests: XCTestCase {
    private func fixture() throws -> (URL, any UploadTestPasteboard) {
        let file = try NativeUploadRun.file()
        let board = UploadTestBoards.make(name: .init("idd-upload-test-" + UUID().uuidString))
        board.setString("previous clipboard", forType: .string)
        return (file, board)
    }

    private func clean(_ file: URL, _ board: any UploadTestPasteboard) {
        board.releaseGlobally()
        try? FileManager.default.removeItem(at: file.deletingLastPathComponent())
    }

    // spectra-scenario: non-interference / Warning before file dialog clipboard use / the order
    func testTheWarningComesBeforeTheClipboardAndTheOneWorker() async throws {
        let (file, board) = try fixture()
        defer { clean(file, board) }
        var events: [String] = []
        let run = try await NativeUploadRun.of("input[type=file]", file: file, board: board, warned: { _ in
            events.append("warn")
            XCTAssertEqual(board.string(forType: .string), "previous clipboard", "the clipboard is as it was")
        }, worker: { request in
            events.append("worker")
            XCTAssertEqual(board.fileURLs, [URL(fileURLWithPath: request.path)])
            XCTAssertEqual(board.changeCount, request.clipboardChangeCount)
        })
        XCTAssertNil(run.error)
        XCTAssertEqual(run.warnings, [UploadCommand.nativeInterferenceWarning])
        XCTAssertEqual(events, ["warn", "worker"])
        XCTAssertEqual(board.string(forType: .string), "previous clipboard")
        let script = try XCTUnwrap(run.requests.first).makeScript()
        XCTAssertTrue(script.contains("input[type=file]"))
    }

    // spectra-scenario: file-upload / Native upload sends no keystroke / the script
    func testTheScriptOfTheWorkerPressesNoKey() async throws {
        let (file, board) = try fixture()
        defer { clean(file, board) }
        let run = try await NativeUploadRun.of(file: file, board: board)
        XCTAssertEqual(run.requests.count, 1)
        let script = try XCTUnwrap(run.requests.first).makeScript()
        for key in ["keystroke", "key code", "key down", "Go to Folder"] { XCTAssertFalse(script.contains(key), key) }
        XCTAssertTrue(script.contains("AXPress"))
    }

    func testTheWarningIsOnStderr() {
        let err = JSCommandRoundTripTests.FDCapture(STDERR_FILENO)
        err.start()
        UploadCommand.warnOnStderr(UploadCommand.nativeInterferenceWarning)
        XCTAssertEqual(err.stop(), UploadCommand.nativeInterferenceWarning)
    }

    func testTheWarningNamesTheInterference() {
        let warning = UploadCommand.nativeInterferenceWarning.lowercased()
        for word in ["file dialog", "clipboard", "front", "do not"] { XCTAssertTrue(warning.contains(word), "\(word): \(warning)") }
        XCTAssertFalse(warning.contains("controlling keyboard"))
        XCTAssertTrue(warning.hasSuffix("\n"))
    }

    // spectra-scenario: file-upload / Native upload restores clipboard / after a failure
    // spectra-scenario: file-upload / Worker completes or fails
    func testAFailurePutsTheClipboardBackAndIsNotTriedAgain() async throws {
        struct Failure: Error {}
        let (file, board) = try fixture()
        defer { clean(file, board) }
        let run = try await NativeUploadRun.of(file: file, board: board, worker: { _ in throw Failure() })
        XCTAssertTrue(run.error is Failure, String(describing: run.error))
        XCTAssertEqual(run.requests.count, 1)
        XCTAssertEqual(board.string(forType: .string), "previous clipboard")
    }

    // spectra-scenario: file-upload / Native upload restores clipboard / the person copied something meanwhile
    func testWhatWasCopiedDuringTheUploadIsLeftAlone() async throws {
        let (file, board) = try fixture()
        defer { clean(file, board) }
        let run = try await NativeUploadRun.of(file: file, board: board, worker: { _ in
            board.clearContents()
            board.setString("new copy", forType: .string)
            throw CancellationError()
        })
        XCTAssertTrue(run.error is CancellationError, String(describing: run.error))
        XCTAssertEqual(board.string(forType: .string), "new copy")
        XCTAssertEqual(run.warnings.count, 2)
        XCTAssertTrue(run.warnings.last?.contains("was left alone") == true, "\(run.warnings)")
    }

    /// The file is looked at first: nothing is said and nothing in Safari or on the clipboard is touched.
    func testAFileThatIsNotThereStopsBeforeEverything() async throws {
        let (file, board) = try fixture()
        defer { clean(file, board) }
        let command = try UploadCommand.parse(["--native", "#file", file.path])
        try FileManager.default.removeItem(at: file)
        let run = await NativeUploadRun.of(command, NativeUploadRun.plan(), file: file, board: board)
        guard case SafariBrowserError.fileNotFound(file.path)? = run.error else { return XCTFail(String(describing: run.error)) }
        XCTAssertEqual(run.requests, [])
        XCTAssertEqual(run.warnings, [])
        XCTAssertEqual(board.string(forType: .string), "previous clipboard")
    }

    /// System Events does not answer: no warning, no change of the clipboard, no worker.
    func testSystemEventsIsAskedBeforeTheWarning() async throws {
        struct Down: Error {}
        let (file, board) = try fixture()
        defer { clean(file, board) }
        let count = board.changeCount
        let run = await NativeUploadRun.of(try UploadCommand.parse(["--native", "#file", file.path]), NativeUploadRun.plan(),
                                           file: file, board: board, prepare: { throw Down() })
        XCTAssertTrue(run.error is Down)
        XCTAssertEqual(run.warnings, [])
        XCTAssertEqual(run.requests, [])
        XCTAssertEqual(board.changeCount, count)
    }

    /// The command line of the worker holds the request, and the page could have put the marker there.
    func testATimeoutWhoseCommandHoldsTheMarkerStaysATimeout() async throws {
        let (file, board) = try fixture()
        defer { clean(file, board) }
        let run = try await NativeUploadRun.of(timeout: 3, file: file, board: board, worker: { _ in
            throw SafariBrowserError.processTimedOut(command: "osascript -e error SB_UPLOAD_INPUT_NOT_FOUND", seconds: 3)
        })
        // The script ends before the watchdog, so that it can clean up.
        let left = try XCTUnwrap(run.requests.first?.deadlineUptime) - ProcessInfo.processInfo.systemUptime
        XCTAssertLessThanOrEqual(left, 3 - 1.5)
        guard case SafariBrowserError.processTimedOut("native file upload", 3)? = run.error else { return XCTFail(String(describing: run.error)) }
        XCTAssertEqual(board.string(forType: .string), "previous clipboard")
    }

    // spectra-scenario: file-upload / Native upload with an element that is not there / only the answer of the script
    func testOnlyTheScriptsOwnAnswerIsAMissingField() async throws {
        let (file, board) = try fixture()
        defer { clean(file, board) }
        for (message, missing) in [("Error: execution error: SB_UPLOAD_INPUT_NOT_FOUND (-2700)", true),
                                   ("syntax error near SB_UPLOAD_INPUT_NOT_FOUND", false),
                                   ("Error: execution error: SB_UPLOAD_INPUT_NOT_FOUND (-2700) and more", false)] {
            let run = try await NativeUploadRun.of(file: file, board: board, worker: { _ in throw SafariBrowserError.appleScriptFailed(message) })
            switch run.error {
            case SafariBrowserError.elementNotFound("#file")?: XCTAssertTrue(missing, message)
            case SafariBrowserError.appleScriptFailed(message)?: XCTAssertFalse(missing, message)
            default: XCTFail("\(message): \(String(describing: run.error))")
            }
        }
    }

    /// The clipboard cannot be written any more: that is said, and the error of the upload keeps its kind.
    // spectra-scenario: file-upload / Native upload restores clipboard / it cannot be put back
    func testTheErrorOfTheUploadStaysWhenTheClipboardCannotBePutBack() async throws {
        let (file, board) = try fixture()
        defer { clean(file, board) }
        var operations = try FileURLClipboard.Operations(pasteboard: board)
        operations.writeItems = { _ in false }
        let command = try UploadCommand.parse(["--native", "#file", file.path])
        for (failure, isKept) in [(SafariBrowserError.processTimedOut(command: "worker", seconds: 60), { (error: any Error) in if case SafariBrowserError.processTimedOut = error { true } else { false } }),
                                  (.appleScriptFailed("Error: execution error: SB_UPLOAD_INPUT_NOT_FOUND (-2700)"), { if case SafariBrowserError.elementNotFound = $0 { true } else { false } })] {
            var said: [String] = []
            // The run before this one left nothing to put back.
            board.clearContents(); board.setString("previous clipboard", forType: .string)
            do {
                try await command.runNativeUpload(NativeUploadRun.plan(), file: NativeUploadFile(path: file.path), turn: .init(operations: operations),
                                                  ensureLive: {}, runRequest: { _ in throw failure }, warn: { said.append($0) })
                XCTFail("the upload fails")
            } catch {
                XCTAssertTrue(isKept(error), "\(error)")
            }
            XCTAssertEqual(said.filter { $0.contains("The clipboard could not be put back") }.count, 1, "\(said)")
        }
        // The page has the file: that is no failure, or it would be uploaded again.
        board.clearContents(); board.setString("previous clipboard", forType: .string)
        var said: [String] = []
        try await command.runNativeUpload(NativeUploadRun.plan(), file: NativeUploadFile(path: file.path), turn: .init(operations: operations),
                                          ensureLive: {}, runRequest: { _ in }, warn: { said.append($0) })
        XCTAssertEqual(said.filter { $0.contains("The clipboard could not be put back") }.count, 1, "\(said)")
    }

    /// Nobody reads stderr any more: a line is lost, and the clipboard still goes back.
    // spectra-scenario: file-upload / Native upload restores clipboard / nobody reads stderr any more
    func testAReaderOfStderrThatIsGoneDoesNotCostTheClipboard() async throws {
        func ignored() -> Bool { var now = sigaction(); sigaction(SIGPIPE, nil, &now); return unsafeBitCast(now.__sigaction_u.__sa_handler, to: Int.self) == 1 }
        let before = signal(SIGPIPE, SIG_DFL)
        defer { signal(SIGPIPE, before) }
        let (file, board) = try fixture()
        defer { clean(file, board) }
        let held = LockedFlag(), first = LockedFlag()
        let run = try await NativeUploadRun.of(file: file, board: board, prepare: { first.set(ignored()) }, worker: { _ in held.set(ignored()) })
        XCTAssertNil(run.error)
        XCTAssertTrue(held.value, "the signal would end the command while the clipboard holds the file")
        XCTAssertTrue(first.value, "the first lines come before the clipboard is taken")
        XCTAssertFalse(ignored(), "and afterwards it is as before")
        // The write itself fails without ending the process.
        let pipe = Pipe()
        XCTAssertEqual(fcntl(pipe.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1), 0)
        try pipe.fileHandleForReading.close()
        StandardError.say("a line\n", on: pipe.fileHandleForWriting)
    }

    /// A selector that the worker would refuse is a usage error, before the clipboard is touched.
    func testASelectorThatTheWorkerRefusesIsAUsageError() {
        for selector in ["", String(repeating: "x", count: NativeUploadRequest.maximumSelectorBytes + 1)] {
            XCTAssertThrowsError(try UploadCommand.parse(["--native", selector, "/tmp/f"]))
        }
        XCTAssertNoThrow(try UploadCommand.parse(["--native", String(repeating: "x", count: NativeUploadRequest.maximumSelectorBytes), "/tmp/f"]))
    }

    /// The turn is taken before anything else: the second of two uploads leaves the clipboard of the first alone.
    // spectra-scenario: file-upload / Two native uploads at once
    func testASecondUploadStopsBeforeItTouchesAnything() async throws {
        let (file, board) = try fixture()
        defer { clean(file, board) }
        let first = try FileURLClipboard(fileURL: file, pasteboard: board)
        let run = try await NativeUploadRun.of(file: file, board: board)
        guard case FileURLClipboard.ClipboardError.overlappingLease? = run.error else { return XCTFail(String(describing: run.error)) }
        XCTAssertEqual(run.requests, [])
        XCTAssertEqual(run.warnings, [])
        XCTAssertEqual(board.changeCount, first.ownedChangeCount)
        XCTAssertEqual(try first.restore(), .restored)
        XCTAssertEqual(board.string(forType: .string), "previous clipboard")
        // The command takes the turn before it asks Safari for anything.
        let asked = WindowLevelFakeSafari()
        let held = try FileURLClipboard.reserve(board)
        defer { held.release() }
        let name = board.name
        let stopped: Bool = await UploadCommand.$fileDialog.withValue(.init(prepare: {}, run: { _ in XCTFail("no worker") }, pasteboard: { UploadTestBoards.make(name: name) })) {
            await WindowChoice.$isRequired.withValue(true) {
                await asked.run(UploadCommand.self, ["--native", "#file", file.path]) is FileURLClipboard.ClipboardError
            }
        }
        XCTAssertTrue(stopped)
        XCTAssertEqual(asked.scripts, [])
    }

    func testTheWindowAndTheTabReachTheScript() async throws {
        let (file, board) = try fixture()
        defer { clean(file, board) }
        let run = try await NativeUploadRun.of(file: file, board: board, plan: NativeUploadRun.plan(tab: 3))
        let script = try XCTUnwrap(run.requests.first).makeScript()
        XCTAssertTrue(script.contains("set uploadWindowID to 8128"))
        XCTAssertTrue(script.contains("if uploadTabIndex is not 3"))
        XCTAssertFalse(script.contains("my verifyUploadRequestedTarget()"), "a tab named by its position has no address to compare")
    }

    func testTheAddressOfATabThatWasFoundByItReachesTheWorker() async throws {
        let (file, board) = try fixture()
        defer { clean(file, board) }
        let constraint = try XCTUnwrap(NativeUploadTargetConstraint.from(
            .urlMatch(.contains("a.example")),
            resolved: .init(windowIndex: 1, tabIndexInWindow: nil, windowID: 8128, anchorTabIndex: 3, address: "https://a.example/upload#top"), firstMatch: false))
        let run = try await NativeUploadRun.of(file: file, board: board, plan: NativeUploadRun.plan(tab: 3, constraint: constraint))
        let request = try XCTUnwrap(run.requests.first)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(request)) as? [String: Any])
        let carried = try XCTUnwrap(object["targetConstraint"] as? [String: Any])
        XCTAssertEqual(carried["pattern"] as? String, "a.example")
        XCTAssertEqual(carried["address"] as? String, "https://a.example/upload")
        XCTAssertTrue(request.makeScript().contains("my verifyUploadRequestedTarget()"))
    }

    /// The path of the file is the one the file system leads to, a `..` behind a link included.
    // spectra-scenario: file-upload / Native upload resolves symbolic links
    func testThePathIsTheOneTheFileSystemLeadsTo() async throws {
        let (file, board) = try fixture()
        defer { clean(file, board) }
        let directory = file.deletingLastPathComponent(), inner = directory.appendingPathComponent("real/inner")
        try FileManager.default.createDirectory(at: inner, withIntermediateDirectories: true)
        try Data("behind the link".utf8).write(to: directory.appendingPathComponent("real/a.txt"))
        try Data("as it is written".utf8).write(to: directory.appendingPathComponent("a.txt"))
        try FileManager.default.createSymbolicLink(at: directory.appendingPathComponent("link"), withDestinationURL: inner)
        let given = try NativeUploadFile(path: directory.path + "/link/../a.txt")
        XCTAssertTrue(given.url.path.hasSuffix("/real/a.txt"), given.url.path)
        XCTAssertEqual(given.size, Int64("behind the link".utf8.count))
        XCTAssertEqual(given.url.standardizedFileURL.path, given.url.path)
        // A link to the file is the file: the page gets the name that the dialog shows.
        try FileManager.default.createSymbolicLink(at: directory.appendingPathComponent("b.txt"), withDestinationURL: directory.appendingPathComponent("real/a.txt"))
        XCTAssertEqual(try NativeUploadFile(path: directory.path + "/b.txt"), given)
        // One regular file, and nothing else.
        XCTAssertThrowsError(try NativeUploadFile(path: directory.path))
        XCTAssertThrowsError(try NativeUploadFile(path: "/dev/null"))
        XCTAssertThrowsError(try NativeUploadFile(path: directory.path + "/none")) {
            guard case SafariBrowserError.fileNotFound = $0 else { return XCTFail("\($0)") }
        }
    }
}

private final class LockedFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var flag = false
    var value: Bool { lock.withLock { flag } }
    func set(_ new: Bool) { lock.withLock { flag = new } }
}
