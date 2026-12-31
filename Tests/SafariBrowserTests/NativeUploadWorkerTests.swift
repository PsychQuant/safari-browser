import Foundation
import XCTest
@testable import SafariBrowser

final class NativeUploadWorkerTests: XCTestCase {
    private let image = String(repeating: "a", count: 32)
    private func request() -> NativeUploadRequest {
        NativeUploadRequest(selector: "input[type=file]", path: "/tmp/隱藏 ' café.txt", fileSize: 17,
            modificationTimeMilliseconds: -627, clipboardChangeCount: 42, timeout: 8,
            nonce: "148D368A-54B0-4AC6-927C-CC4FAB64B86E", windowID: 8128, tabIndex: 1, deadlineUptime: 107)
    }
    private func validate(_ value: NativeUploadRequest, parent: String? = "/private/bin/safari-browser",
                          expected: String? = nil, current: String? = nil, now: Double = 100) throws {
        try NativeUploadWorkerValidation.validate(value, expectedImage: expected ?? image, currentImage: current ?? image,
            parentExecutable: parent, executable: "/private/bin/safari-browser", now: now)
    }

    func testRejectsDifferentParentOrImageBeforeExecution() throws {
        try validate(request())
        XCTAssertThrowsError(try validate(request(), parent: "/bin/zsh"))
        XCTAssertThrowsError(try validate(request(), parent: nil))
        XCTAssertThrowsError(try validate(request(), expected: String(repeating: "b", count: 32)))
        XCTAssertThrowsError(try validate(request(), expected: "", current: ""))
    }

    // spectra-scenario: file-upload / Invalid internal request
    func testRequestBoundsRejectInvalidTransaction() throws {
        let invalid: [(inout NativeUploadRequest) -> Void] = [
            { $0.version = 2 }, { $0.selector = "" }, { $0.selector = String(repeating: "x", count: 65_537) },
            { $0.path = "relative.txt" }, { $0.path = "/tmp/../private/secret" }, { $0.path = "/tmp/a\0b" },
            { $0.path = "/" }, { $0.fileSize = -1 }, { $0.fileSize = 9_007_199_254_740_992 },
            { $0.modificationTimeMilliseconds = Int64.max }, { $0.clipboardChangeCount = -1 },
            { $0.windowID = 0 }, { $0.tabIndex = 0 },
            { $0.timeout = .nan }, { $0.timeout = 0 }, { $0.timeout = 86_401 },
            { $0.deadlineUptime = .infinity }, { $0.deadlineUptime = 100 }, { $0.deadlineUptime = 109 },
            { $0.nonce = "not a nonce" }
        ]
        for change in invalid {
            var value = request(); change(&value)
            XCTAssertThrowsError(try validate(value), "Should reject \(value)")
        }
        XCTAssertThrowsError(try validate(request(), now: .nan))
        // A start that took all of the time is the timeout, which the command knows by its number.
        XCTAssertThrowsError(try validate(request(), now: 107)) {
            XCTAssertEqual(SafariBridge.appleScriptErrorCode(in: "Error: " + $0.localizedDescription), NativeUploadScript.deadlineOver)
        }
    }

    /// Ctrl-C ends the command, and not its worker: the worker looks for that itself.
    // spectra-scenario: file-upload / The command ends before its worker
    func testTheWorkerNoticesThatItsParentEnded() throws {
        let parent = Process()
        parent.executableURL = URL(fileURLWithPath: "/bin/cat")
        parent.standardInput = Pipe(); parent.standardOutput = FileHandle.nullDevice
        try parent.run()
        let ended = expectation(description: "the parent ended")
        let watch = NativeUploadWorkerCommand.whenItEnds(parent.processIdentifier) { ended.fulfill() }
        defer { watch.cancel() }
        parent.terminate()
        wait(for: [ended], timeout: 60)
        let source = try String(contentsOfFile: "Sources/SafariBrowser/Utilities/NativeUploadWorker.swift", encoding: .utf8)
        XCTAssertTrue(source.contains("Self.whenItEnds(parentPID) { _exit(1) }"))
    }

    /// `/tmp` is a link: the path of a process has `/private` in front.
    func testThePathOfTheProgramIsTheOneOfTheKernel() throws {
        let file = try NativeUploadRun.file(named: "program")
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let link = URL(fileURLWithPath: "/tmp/safari-browser-link-\(UUID().uuidString)")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: file)
        defer { try? FileManager.default.removeItem(at: link) }
        XCTAssertEqual(NativeUploadWorkerCommand.real(link.path), NativeUploadWorkerCommand.real(file.path))
        XCTAssertTrue(NativeUploadWorkerCommand.real("/tmp").hasPrefix("/private/"))
    }

    func testBoundedFixedSchemaRoundTrip() throws {
        let value = request()
        XCTAssertEqual(try NativeUploadRequest.decode(value.encoded()), value)
        XCTAssertThrowsError(try NativeUploadRequest.decode("not base64"))
        XCTAssertThrowsError(try NativeUploadRequest.decode(String(repeating: "A", count: 200_000)))
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(value)) as? [String: Any])
        object["script"] = "arbitrary code"
        XCTAssertThrowsError(try NativeUploadRequest.decode(JSONSerialization.data(withJSONObject: object).base64EncodedString()))
        object.removeValue(forKey: "script"); object.removeValue(forKey: "version")
        XCTAssertThrowsError(try NativeUploadRequest.decode(JSONSerialization.data(withJSONObject: object).base64EncodedString()))
    }
}

extension NativeUploadWorkerTests {
    func testOptionalTabStillCapturesCurrentTabInFixedBuilder() throws {
        var value = request(); value.tabIndex = nil
        try validate(value)
        XCTAssertTrue(value.makeScript().contains("set uploadTabIndex to index of current tab of window id uploadWindowID"))
    }

    func testCallbackRejectsWithoutReadingAXOrPasteboard() {
        var probes = 0; var clipboardReads = 0
        let probe: (Int, String, Double) -> String = { _, _, _ in probes += 1; return "MATCH" }
        let clipboard = { clipboardReads += 1; return 42 }
        XCTAssertEqual(NativeUploadWorkerContext.selection(windowID: 8128, request: nil, now: {100}, clipboardCount: clipboard, probe: probe), "OWNER_CHANGED")
        XCTAssertEqual(NativeUploadWorkerContext.selection(windowID: 8129, request: request(), now: {100}, clipboardCount: clipboard, probe: probe), "OWNER_CHANGED")
        XCTAssertEqual(NativeUploadWorkerContext.selection(windowID: 8128, request: request(), now: {107}, clipboardCount: clipboard, probe: probe), "DEADLINE")
        XCTAssertEqual(probes, 0); XCTAssertEqual(clipboardReads, 0)
    }

    func testCallbackRechecksDeadlineAndClipboardAfterExactBoundProbe() {
        var now = 100.0; var count = 42; var probes = 0
        func check(_ during: () -> Void) -> String {
            NativeUploadWorkerContext.selection(windowID: 8128, request: request(), now: {now}, clipboardCount: {count}) { id, path, deadline in
                probes += 1; XCTAssertEqual(id, 8128); XCTAssertEqual(path, self.request().path); XCTAssertEqual(deadline, 107)
                during(); return "MATCH"
            }
        }
        XCTAssertEqual(check({}), "MATCH")
        XCTAssertEqual(check({ count = 43 }), "CLIPBOARD_CHANGED")
        XCTAssertEqual(check({}), "CLIPBOARD_CHANGED")
        XCTAssertEqual(probes, 2)
        count = 42
        XCTAssertEqual(check({ now = 107 }), "DEADLINE")
    }

    func testRuntimeErrorRenderingPreservesParentInputMarkerMapping() {
        let details: NSDictionary = [NSAppleScript.errorMessage: "SB_UPLOAD_INPUT_NOT_FOUND", NSAppleScript.errorNumber: -2700]
        let rendered = SafariBrowser.fullMessage(for: NativeUploadWorkerCommand.runtimeError(details))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        XCTAssertTrue(rendered.hasSuffix(": execution error: SB_UPLOAD_INPUT_NOT_FOUND (-2700)"), rendered)
        XCTAssertFalse(rendered.contains("Usage:"), rendered)
    }

    func testErrorsPreserveInputMarkerAndLoggerRejectsInjection() {
        XCTAssertEqual(NativeUploadWorkerCommand.scriptError([NSAppleScript.errorMessage: "SB_UPLOAD_INPUT_NOT_FOUND", NSAppleScript.errorNumber: -2700]), "execution error: SB_UPLOAD_INPUT_NOT_FOUND (-2700)")
        XCTAssertEqual(NativeUploadWorkerContext.confirmationLine("上傳"), "confirming file dialog: pressing named button \"上傳\"\n")
        XCTAssertNil(NativeUploadWorkerContext.confirmationLine("Open\nforged diagnostics"))
        XCTAssertNil(NativeUploadWorkerContext.confirmationLine("Delete"))
    }

    @MainActor
    func testObjectiveCBridgeIsCallableWithoutContextAndDoesNotTouchUI() throws {
        let script = try XCTUnwrap(NSAppleScript(source: """
        use framework "Foundation"
        return (current application's SBNativeUploadBridge's selectionForWindow:8128) as text
        """))
        var error: NSDictionary?
        let result = script.executeAndReturnError(&error)
        XCTAssertNil(error)
        XCTAssertEqual(result.stringValue, "OWNER_CHANGED")
        var expired = request(); expired.deadlineUptime = 0
        let bound = NativeUploadWorkerContext.$request.withValue(expired) {
            script.executeAndReturnError(&error).stringValue
        }
        XCTAssertNil(error)
        XCTAssertEqual(bound, "DEADLINE", "Objective-C dispatch must retain the TaskLocal request")
        XCTAssertNil(NativeUploadWorkerContext.request)
    }

    func testConfirmationAuthorizationRejectsBeforeWriting() {
        var writes: [String] = []; var clipboardReads = 0
        func attempt(_ value: NativeUploadRequest?, title: String = "Open", now: Double = 100, count: Int = 42) -> Bool {
            NativeUploadWorkerContext.authorizeConfirmation(title: title, request: value, now: {now},
                clipboardCount: { clipboardReads += 1; return count }, write: { writes.append($0) })
        }
        XCTAssertFalse(attempt(nil))
        XCTAssertFalse(attempt(request(), title: "open"))
        XCTAssertFalse(attempt(request(), title: "UPLOAD"))
        XCTAssertFalse(attempt(request(), title: "Open\nforged"))
        XCTAssertFalse(attempt(request(), now: 107))
        XCTAssertEqual(clipboardReads, 0)
        XCTAssertFalse(attempt(request(), count: 43))
        XCTAssertTrue(writes.isEmpty)
        XCTAssertTrue(attempt(request(), title: "上傳"))
        XCTAssertEqual(writes, ["confirming file dialog: pressing named button \"上傳\"\n"])
    }

    func testConfirmationAuthorizationRejectsFailedOrDelayedWriter() {
        enum WriteFailure: Error { case closed }
        var writes = 0; var count = 42; var now = 100.0
        func attempt(_ writer: () throws -> Void) -> Bool {
            NativeUploadWorkerContext.authorizeConfirmation(title: "Open", request: request(), now: {now}, clipboardCount: {count}) { _ in
                writes += 1; try writer()
            }
        }
        XCTAssertFalse(attempt({ throw WriteFailure.closed }))
        XCTAssertEqual(writes, 1)
        XCTAssertFalse(attempt({ count = 43 }))
        XCTAssertEqual(writes, 2)
        count = 42
        XCTAssertFalse(attempt({ now = 107 }))
        XCTAssertEqual(writes, 3)
    }

    /// The names of the bridge are looked up by AppleScript while it runs. Without a request, or after its time, nothing is
    /// asked of Safari.
    @MainActor
    func testTheBridgeAnswersNothingWithoutARequestOrTime() throws {
        for (call, answer, isTimed) in [("lookAt:\"front\"", "UNKNOWN", true), ("pressButton:\"Open\" readAt:1.5", "REFUSED", true), ("lookAfterwardsAt:\"anything\"", "UNKNOWN", false)] {
            let script = try XCTUnwrap(NSAppleScript(source: "use framework \"Foundation\"\nreturn (current application's SBNativeUploadBridge's \(call)) as text"))
            var error: NSDictionary?, expired = request(); expired.deadlineUptime = 0
            XCTAssertEqual(script.executeAndReturnError(&error).stringValue, answer, call); XCTAssertNil(error)
            guard isTimed else { continue }
            let late = NativeUploadWorkerContext.$request.withValue(expired) { script.executeAndReturnError(&error).stringValue }
            XCTAssertEqual(late, answer, call); XCTAssertNil(error)
        }
    }

    /// What is told after the last action has a time of its own, also when that of the upload is over.
    func testWhatIsToldAfterwardsHasATimeOfItsOwn() {
        var late = request(); late.deadlineUptime = 1
        let answer = NativeUploadWorkerContext.lookAfterwards("sheets", request: late, now: 500) { "\($0) \($1) \($2)" }
        XCTAssertEqual(answer, "sheets \(late.windowID) 500.8")
    }

    /// Right before the press the time and the clipboard are looked at once more, and the press is announced.
    func testThePressAsksOnceMore() {
        var writes: [String] = []
        func press(now: Double = 100, count: Int = 42, readAt: Double = 99) -> String {
            NativeUploadWorkerContext.press("上傳", readAt: readAt, request: request(), now: { now }, clipboardCount: { count }, write: { writes.append($0) }) { title, window, deadline, isAllowed in
                XCTAssertEqual(title, "上傳"); XCTAssertEqual(window, self.request().windowID); XCTAssertEqual(deadline, self.request().deadlineUptime)
                return isAllowed() ? "PRESSED" : "REFUSED"
            }
        }
        XCTAssertEqual(press(count: 43), "REFUSED"); XCTAssertEqual(press(now: 107, readAt: 106), "REFUSED"); XCTAssertEqual(press(readAt: 97.9), "OLD"); XCTAssertEqual(writes, [])
        XCTAssertEqual(press(readAt: 98), "PRESSED"); XCTAssertEqual(writes, ["confirming file dialog: pressing named button \"上傳\"\n"])
    }

    /// The age is that at the press: finding the button takes time, and so can the line on stderr before it (#169).
    func testTheAgeIsJudgedRightBeforeThePress() {
        for (finding, writing, answer, lines) in [(0.5, 0.5, "PRESSED", 1), (1.5, 0, "OLD", 0), (0.5, 1, "OLD", 1)] as [(Double, Double, String, Int)] {
            var clock = 100.0, writes = 0
            let said = NativeUploadWorkerContext.press("上傳", readAt: 99, request: request(), now: { clock }, clipboardCount: { 42 },
                                                       write: { _ in writes += 1; clock += writing }) { _, _, _, isAllowed in
                clock += finding
                return isAllowed() ? "PRESSED" : "REFUSED"
            }
            XCTAssertEqual(said, answer, "\(finding) \(writing)"); XCTAssertEqual(writes, lines, "\(finding) \(writing)")
        }
    }

    /// It comes in pieces through a pipe, and one that is too long is not read to its end.
    func testTheRequestIsReadFromAPipe() throws {
        var value = request(); value.selector = String(repeating: "é", count: 32_000)
        let whole = try value.encoded()
        for (sent, isWhole) in [(whole, true), (String(repeating: "A", count: 400_000), false)] {
            let pipe = Pipe(), writer = pipe.fileHandleForWriting
            _ = fcntl(writer.fileDescriptor, F_SETNOSIGPIPE, 1)
            DispatchQueue.global().async { try? writer.write(contentsOf: Data(sent.utf8)); try? writer.close() }
            let read = try NativeUploadWorkerCommand.readRequest(from: pipe.fileHandleForReading)
            try pipe.fileHandleForReading.close()
            if isWhole { XCTAssertEqual(try NativeUploadRequest.decode(read), value) } else {
                XCTAssertEqual(read.utf8.count, NativeUploadRequest.maximumEncodedBytes + 1)
                XCTAssertThrowsError(try NativeUploadRequest.decode(read))
            }
        }
    }

    func testActualWorkerEntryRejectsUnrelatedParentBeforeUI() async throws {
        var command = try NativeUploadWorkerCommand.parse([MCPWorkerContext.currentImageIdentifier()])
        do {
            try await command.run()
            XCTFail("An XCTest worker must not authorize its unrelated launcher")
        } catch {
            XCTAssertTrue(String(describing: error).contains("matching parent executable"), "Unexpected error: \(error)")
        }
    }
    private func constrainedRequest() throws -> NativeUploadRequest {
        var value = request()
        value.targetConstraint = try NativeUploadTargetConstraint.from(.urlMatch(.exact("https://fixture.invalid/upload")),
            resolved: .init(windowIndex: 1, tabIndexInWindow: nil, windowID: 8128, anchorTabIndex: 1, address: "https://fixture.invalid/upload"), firstMatch: false)
        return value
    }

    func testTargetConstraintSurvivesClosedRequestRoundTrip() throws {
        let value = try constrainedRequest()
        XCTAssertEqual(try NativeUploadRequest.decode(value.encoded()), value)
        XCTAssertTrue(value.makeScript().contains("my verifyUploadRequestedTarget()"))
        XCTAssertFalse(request().makeScript().contains("my verifyUploadRequestedTarget()"))
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(value)) as? [String: Any])
        let invalidConstraints: [[String: Any]] = [
            ["flag": "script", "pattern": "arbitrary", "address": "a", "isCut": false],
            ["flag": "exact", "pattern": 42, "address": "a", "isCut": false],
            ["flag": "exact", "pattern": "a", "isCut": false],
            ["address": NSNull(), "isCut": false], [:]
        ]
        for constraint in invalidConstraints {
            var invalid = object; invalid["targetConstraint"] = constraint
            XCTAssertThrowsError(try NativeUploadRequest.decode(JSONSerialization.data(withJSONObject: invalid).base64EncodedString()))
        }
    }

    func testTargetConstraintChecksTheAddressOfThePage() throws {
        let value = try constrainedRequest()
        func check(_ url: String) -> Bool {
            NativeUploadWorkerContext.targetMatches(windowID: 8128, url: url, request: value, now: {100}, clipboardCount: {42})
        }
        XCTAssertTrue(check("https://fixture.invalid/upload"))
        XCTAssertFalse(check("https://fixture.invalid/other"))
    }

    func testTargetConstraintRejectsAbsentExpiredOrWrongWindowBeforeClipboard() throws {
        var clipboardReads = 0
        let value = try constrainedRequest()
        func check(_ value: NativeUploadRequest?, windowID: Int = 8128, now: Double = 100) -> Bool {
            NativeUploadWorkerContext.targetMatches(windowID: windowID, url: "https://fixture.invalid/upload",
                request: value, now: {now},
                clipboardCount: { clipboardReads += 1; return 42 })
        }
        XCTAssertFalse(check(nil))
        XCTAssertFalse(check(request()))
        XCTAssertFalse(check(value, windowID: 8129))
        XCTAssertFalse(check(value, now: 107))
        XCTAssertEqual(clipboardReads, 0)
    }

    func testTargetConstraintRechecksClockAndClipboardAfterMatching() throws {
        let value = try constrainedRequest()
        for (times, counts) in [([100.0, 100.0], [42, 42]), ([100.0, 107.0], [42, 42]), ([100.0, 100.0], [42, 43]), ([100.0, 100.0], [43, 42])] {
            var timeIndex = 0; var countIndex = 0
            let result = NativeUploadWorkerContext.targetMatches(windowID: 8128, url: "https://fixture.invalid/upload",
                request: value,
                now: { defer { timeIndex += 1 }; return times[min(timeIndex, times.count - 1)] },
                clipboardCount: { defer { countIndex += 1 }; return counts[min(countIndex, counts.count - 1)] })
            XCTAssertEqual(result, times[1] < 107 && counts == [42, 42])
        }
    }

    @MainActor
    func testTargetConstraintObjCBridgeRejectsAbsentOrExpiredContextWithoutUI() throws {
        let script = try XCTUnwrap(NSAppleScript(source: """
        use framework "Foundation"
        return (current application's SBNativeUploadBridge's targetMatchesWindow:8128 urlString:"https://fixture.invalid/upload") as boolean
        """))
        var error: NSDictionary?
        XCTAssertFalse(script.executeAndReturnError(&error).booleanValue)
        XCTAssertNil(error)
        var expired = try constrainedRequest(); expired.deadlineUptime = 0
        let result = NativeUploadWorkerContext.$request.withValue(expired) { script.executeAndReturnError(&error) }
        XCTAssertFalse(result.booleanValue)
        XCTAssertNil(error)
    }

}
