import Foundation
import JavaScriptCore
import XCTest
@testable import SafariBrowser

final class NativeUploadScriptTests: XCTestCase {
    private func script(windowID: Int = 901, tabIndex: Int? = nil, deadlineUptime: Double? = nil, targetCheckRequired: Bool = false) -> String {
        NativeUploadScript.make(selector: "input[data-name=\"a'\\b\"]", path: "/tmp/隱藏 ' café.txt", fileSize: 17, modificationTimeMilliseconds: 123456, clipboardChangeCount: 42, timeout: 8, nonce: "test-'\\nonce", windowID: windowID, tabIndex: tabIndex, deadlineUptime: deadlineUptime, targetCheckRequired: targetCheckRequired)
    }

    func testGeneratedScriptCompilesWithoutRunningSafari() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: dir) }
        for generated in [script(), script(windowID: 901, tabIndex: 4, deadlineUptime: 1234.5), script(windowID: 901, tabIndex: 4, deadlineUptime: 1234.5, targetCheckRequired: true)] {
            let source = dir.appendingPathComponent("upload.applescript")
            try generated.write(to: source, atomically: true, encoding: .utf8)
            _ = try await SafariBridge.runShell("/usr/bin/osacompile", ["-o", dir.appendingPathComponent("upload.scpt").path, source.path], timeout: 10)
        }
    }

    func testNoKeyboardFallbackAndBoundedNamedConfirmation() {
        let source = script()
        for forbidden in ["keystroke", "key code", "default button", "defaultBtn", "Go to Folder", "entire contents"] {
            XCTAssertFalse(source.contains(forbidden), forbidden)
        }
        XCTAssertTrue(source.contains("systemUptime"))
        XCTAssertTrue(source.contains("changeCount"))
        XCTAssertTrue(source.contains("set uploadWindowID to 901"))
        XCTAssertTrue(source.contains("Unexpected sheet before native upload"))
        XCTAssertTrue(source.contains("Nested sheet appeared"))
        XCTAssertTrue(source.contains("SBNativeUploadBridge's logConfirmation:confirmationTitle"))
        XCTAssertEqual(source.components(separatedBy: "perform action \"AXPress\" of confirmationButton").count - 1, 1)
        XCTAssertTrue(source.contains("my verifyUploadMenuState()\n        set uploadPasted to true\n        perform action \"AXPress\" of pasteItem"))
    }

    private func context() throws -> JSContext {
        let context = try XCTUnwrap(JSContext())
        context.evaluateScript(NativeUploadDOMFixture.source)
        return context
    }

    private func initialize(_ context: JSContext, milliseconds: Int64 = 123456) {
        XCTAssertEqual(context.evaluateScript(NativeUploadScript.initializeJS(selector: "#upload", nonce: "fixture", fileName: "café.txt", fileSize: 17, modificationTimeMilliseconds: milliseconds, receiptToken: NativeUploadDOMFixture.receipt))?.toString(), "OK")
        XCTAssertNil(context.exception)
    }

    private func result(_ context: JSContext) -> String? {
        let raw = context.evaluateScript(NativeUploadScript.completionJS(selector: "#upload", nonce: "fixture"))?.toString()
        return raw == NativeUploadDOMFixture.receipt ? "OK" : raw
    }

    func testMetadataValidatorExecutesRealJavaScript() throws {
        let context = try context()
        initialize(context)
        XCTAssertEqual(result(context), "PENDING")
        context.evaluateScript("input.files=[{name:'cafe\\u0301.txt',size:17,lastModified:123457}];listener({target:input,isTrusted:true});")
        XCTAssertEqual(result(context), "OK")
        for (mutation, expected) in [
            ("input.files=[]", "MISMATCH_COUNT"),
            ("input.files.push(input.files[0])", "MISMATCH_COUNT"),
            ("input.files[0].size=18", "MISMATCH_SIZE"),
            ("input.files[0].name='other.txt'", "MISMATCH_NAME"),
            ("input.files[0].lastModified=123458", "MISMATCH_TIME"),
            ("input.files[0].lastModified=NaN", "MISMATCH_TIME")
        ] {
            let fresh = try self.context()
            initialize(fresh)
            fresh.evaluateScript("input.files=[{name:'café.txt',size:17,lastModified:123456}];" + mutation + ";listener({target:input,isTrusted:true});")
            XCTAssertEqual(result(fresh), expected, mutation)
        }
        XCTAssertNil(context.exception)
    }

    // spectra-scenario: file-upload / Native timestamp loses fractional seconds
    // spectra-scenario: file-upload / Pre-epoch native timestamp
    func testTimestampAcceptsOnlyExactOrWholeSecondTruncation() throws {
        for (expected, observed, verdict) in [
            (123456, 123000, "OK"), (123999, 123000, "OK"),
            (-1999, -1000, "OK"), (-627, 0, "OK"),
            (123456, 124000, "MISMATCH_TIME"), (123456, 123100, "MISMATCH_TIME"),
            (123456, 122000, "MISMATCH_TIME"), (-1999, -2000, "OK"),
            (-1999, -3000, "MISMATCH_TIME")
        ] {
            let context = try context()
            initialize(context, milliseconds: Int64(expected))
            context.evaluateScript("input.files=[{name:'café.txt',size:17,lastModified:\(observed)}];listener({target:input,isTrusted:true});")
            XCTAssertEqual(result(context), verdict, "\(expected) → \(observed)")
            XCTAssertNil(context.exception, "negative timestamps must remain valid JavaScript")
        }
    }

    // spectra-scenario: file-upload / Directory attribute is present or added before opening
    func testDirectoryInputRejectedInitiallyAndBeforeOpen() throws {
        for property in ["input.webkitdirectory=true", "input.hasAttribute=function(name){return name==='webkitdirectory'}"] {
            let c = try context()
            c.evaluateScript(property)
            XCTAssertEqual(c.evaluateScript(NativeUploadScript.initializeJS(selector: "#upload", nonce: "fixture", fileName: "café.txt", fileSize: 17, modificationTimeMilliseconds: 123456, receiptToken: NativeUploadDOMFixture.receipt))?.toString(), "INVALID_INPUT")
            let d = try context()
            initialize(d)
            d.evaluateScript("var clicked=false;input.click=function(){clicked=true};" + property)
            XCTAssertEqual(d.evaluateScript(NativeUploadScript.openJS(selector: "#upload", nonce: "fixture"))?.toString(), "OWNER_CHANGED")
            XCTAssertFalse(d.evaluateScript("clicked")!.toBool())
        }
    }

    func testFirstDeliverySnapshotSurvivesLaterPageChanges() throws {
        let c = try context()
        initialize(c)
        c.evaluateScript("input.files=[{name:'café.txt',size:17,lastModified:123456}];listener({target:input,isTrusted:true});")
        c.evaluateScript("input.files[0].name='wrong.txt';input.files=[];input.isConnected=false;window.location.href='#received';listener({target:input,isTrusted:true});")
        XCTAssertEqual(result(c), "OK", "First delivery metadata must be copied, not reread or replaced")
        XCTAssertEqual(c.evaluateScript(NativeUploadScript.ownerJS(selector: "#upload", nonce: "fixture"))?.toString(), "OWNER_CHANGED", "A delivery snapshot must not authorize further file actions")
        XCTAssertEqual(c.evaluateScript(NativeUploadScript.cleanupJS(nonce: "fixture"))?.toString(), "OK")
        XCTAssertTrue(c.evaluateScript("listener===null && Object.keys(registered).length===0")!.toBool())
    }

    /// The end of the script, from the last press on, with what it reads from outside replaced: what the page answers, one
    /// after the other (the last one again and again), and whether a file dialog is seen. `error` is what a check before
    /// it ended with. The clock is a counter, so nothing waits.
    private func ending(answers: [String], sheets: [String], error: String? = nil, number: Int = -2700, pasted: Bool = true, opened: Bool = true,
                        limit: Int = 200) async throws -> (outcome: String, reads: Int, looks: Int, cleaned: Bool) {
        let source = script()
        func handler(_ name: String) throws -> String {
            let begin = try XCTUnwrap(source.range(of: "on \(name)(")), end = try XCTUnwrap(source.range(of: "end \(name)", range: begin.lowerBound..<source.endIndex))
            return String(source[begin.lowerBound..<end.upperBound])
        }
        let begin = try XCTUnwrap(source.range(of: "-- Nothing is pressed from here on"))
        let nested = "tell application \"System Events\" to tell process \"Safari\" to set nestedSheet to exists sheet 1 of sheet 1 of front window"
        var last = String(source[begin.lowerBound...])
        XCTAssertTrue(last.contains(nested))
        last = last.replacingOccurrences(of: nested, with: "set nestedSheet to nestedSheets")
        let read = try XCTUnwrap(try handler("lastLookAtUpload").split(separator: "\n").first { $0.contains("do JavaScript") })
        let handlers = try [handler("acceptedReceipt"), handler("refuseUploadResult"), handler("waitForUploadSheetToClose"),
                            handler("lastLookAtUpload").replacingOccurrences(of: String(read), with: "set rawReceipt to my nextAnswer()")
                                .replacingOccurrences(of: "((current application's NSProcessInfo's processInfo()'s systemUptime()) as real)", with: "0")].joined(separator: "\n")
        XCTAssertFalse((last + handlers).contains("tell application"), last + handlers)
        let receipt = try XCTUnwrap(handlers.range(of: #"SB_UPLOAD_RECEIPT:[0-9A-F-]{36}"#, options: .regularExpression)).lowerBound
        let token = String(handlers[receipt...].prefix { $0 != "\"" })
        func list(_ values: [String]) -> String { "{" + values.map { "\"\($0 == "RECEIPT" ? token : $0 == "nested" ? "open" : $0)\"" }.joined(separator: ", ") + "}" }
        let isolated = """
        property answers : \(list(answers))
        property sheets : \(list(sheets))
        property nestedSheets : \(sheets.contains("nested"))
        property reads : 0
        property looks : 0
        property ticks : 0
        property cleaned : false
        property uploadMenuTracking : false
        property uploadPasted : \(pasted)
        property uploadOpened : \(opened)
        property uploadResultKnown : false
        property selectionResult : "PENDING"
        on nextAnswer()
            set reads to reads + 1
            set ticks to ticks + 1
            set answer to item (my least(reads, count answers)) of answers
            if answer is "GONE" then error "no such tab" number -1728
            return answer
        end nextAnswer
        on least(a, b)
            if a < b then return a
            return b
        end least
        on readUploadCompletion()
            return my acceptedReceipt(my nextAnswer())
        end readUploadCompletion
        on uploadSheetState()
            set looks to looks + 1
            return item (my least(looks, count sheets)) of sheets
        end uploadSheetState
        on checkUploadDeadline()
            if ticks >= \(limit) then error "Native upload deadline expired" number \(NativeUploadScript.deadlineOver)
        end checkUploadDeadline
        on cancelOwnedUploadMenu()
        end cancelOwnedUploadMenu
        on cleanupUploadPage()
            set cleaned to true
        end cleanupUploadPage
        \(handlers)
        on finish()
            try
                \(error.map { "error \"\($0)\" number \(number)" } ?? "")
                \(last)
            return "done"
        end finish
        try
            set outcome to my finish()
            if outcome is "OK" then set outcome to "done"
        on error message number code
            set outcome to message & "|" & code
        end try
        return outcome & "\\n" & reads & "\\n" & looks & "\\n" & cleaned
        """.replacingOccurrences(of: "delay 0.1", with: "set ticks to ticks + 1")
        let fields = try await SafariBridge.runShell("/usr/bin/osascript", ["-e", isolated], timeout: 60).split(separator: "\n").map(String.init)
        guard fields.count == 4, let reads = Int(fields[1]), let looks = Int(fields[2]) else { throw NSError(domain: "ending", code: 1, userInfo: [NSLocalizedDescriptionKey: "\(fields)"]) }
        return (fields[0], reads, looks, fields[3] == "true")
    }

    /// The page has the file: nothing that is seen afterwards, and no check that fails, makes a failure of it.
    // spectra-scenario: file-upload / A file that arrived is a success
    // spectra-scenario: file-upload / Delivered chooser remains briefly observable
    func testAFileThatThePageHasIsNoFailure() async throws {
        let stops: [(String?, Int)] = [(nil, 0), ("Clipboard changed", -2700), ("Safari lost focus", -2700), ("The unique owned file dialog is unavailable", -2700),
                                       ("Can\u{2019}t get sheet 1", -1719), ("Native file selection is unavailable", -2700), ("over", NativeUploadScript.deadlineOver)]
        for (stop, number) in stops {
            for (answers, sheets) in [(["RECEIPT"], ["none"]), (["RECEIPT"], ["open", "open", "none"]), (["RECEIPT"], ["open"]), (["RECEIPT"], ["unknown"]),
                                      (["PENDING", "PENDING", "RECEIPT"], ["none"]), (["PENDING", "PENDING", "RECEIPT"], ["open", "open", "none"]),
                                      (Array(repeating: "PENDING", count: 9) + ["RECEIPT"], ["open"])] {
                let end = try await ending(answers: answers, sheets: sheets, error: stop, number: number)
                XCTAssertEqual(end.outcome, "done", "\(stop ?? "nothing"): \(answers) \(sheets)")
                XCTAssertTrue(end.cleaned)
            }
        }
        // A dialog that stays is waited for about three seconds, and not when the time is over: the clean-up needs the rest.
        let stays = try await ending(answers: ["RECEIPT"], sheets: ["open"]), late = try await ending(answers: ["RECEIPT"], sheets: ["open"], limit: 1)
        XCTAssertEqual(stays.outcome, "done"); XCTAssertEqual(stays.looks, 30)
        XCTAssertEqual(late.outcome, "done"); XCTAssertEqual(late.looks, 1); XCTAssertTrue(late.cleaned)
        // The dialog is still closing when the page has not answered yet.
        let slow = try await ending(answers: ["PENDING", "PENDING", "RECEIPT"], sheets: ["open", "open", "none"])
        XCTAssertEqual(slow.outcome, "done"); XCTAssertEqual(slow.reads, 3)
    }

    /// The page says at once that no new file comes. That is an error of its own, and not the time.
    // spectra-scenario: file-upload / The file dialog is cancelled
    func testACancelledDialogEndsAtOnce() async throws {
        let end = try await ending(answers: ["PENDING", "CANCELLED"], sheets: ["open", "none"])
        XCTAssertEqual(end.outcome, "The file dialog closed and the page got no new file: it was cancelled, or the field holds this file already|-2700")
        // One more look before the error is reported.
        XCTAssertEqual(end.reads, 3)
        // The check that failed is the one that saw the dialog going away, before Paste or after it, also at the end of the time.
        for (pasted, number) in [(true, -2700), (false, -2700), (true, NativeUploadScript.deadlineOver)] {
            let seen = try await ending(answers: ["CANCELLED"], sheets: ["none"], error: "The unique owned file dialog is unavailable", number: number, pasted: pasted)
            XCTAssertEqual(seen.outcome, end.outcome)
        }
        // Chosen by hand before Paste: the page has the file.
        let byHand = try await ending(answers: ["RECEIPT"], sheets: ["none"], error: "The unique owned file dialog is unavailable", pasted: false)
        XCTAssertEqual(byHand.outcome, "done")
    }

    /// The last questions are short, go to the tab by its place, and the page is cleaned up because it was prepared.
    func testTheLastLookIsShort() throws {
        let source = script()
        for (name, asks) in [("lastLookAtUpload", "in tab uploadTabIndex of window id uploadWindowID"), ("uploadSheetState", "count of sheets of front window"), ("cleanupUploadPage", "in tab uploadTabIndex of window id uploadWindowID")] {
            let begin = try XCTUnwrap(source.range(of: "on \(name)()")), end = try XCTUnwrap(source.range(of: "end \(name)", range: begin.lowerBound..<source.endIndex))
            let body = String(source[begin.lowerBound..<end.lowerBound])
            let limit = try XCTUnwrap(body.range(of: "with timeout of 1 second\n")), ask = try XCTUnwrap(body.range(of: asks)), over = try XCTUnwrap(body.range(of: "end timeout"))
            XCTAssertTrue(limit.lowerBound < ask.lowerBound && ask.lowerBound < over.lowerBound, body)
        }
        let prepared = try XCTUnwrap(source.range(of: "set uploadInitialized to true")), clicked = try XCTUnwrap(source.range(of: "set uploadOpened to true"))
        XCTAssertLessThan(prepared.lowerBound, clicked.lowerBound)
        // The tab by its place: a page can open another one when it gets the file.
        XCTAssertTrue(source.contains("on readUploadCompletion()\n    tell application \"Safari\" to set rawReceipt to do JavaScript"))
        XCTAssertFalse(source.contains("rawReceipt to do JavaScript \"\(NativeUploadScript.completionJS(selector: "#upload", nonce: "fixture").escapedForAppleScript)\" in current tab"))
        XCTAssertEqual(source.components(separatedBy: "\" in tab uploadTabIndex of window id uploadWindowID").count - 1, 3)
        // The menu that is open is closed first, whatever failed.
        XCTAssertTrue(source.contains("on error uploadError number uploadErrorNumber\n    my cancelOwnedUploadMenu()\n"))
        // Safari does not answer while its menu is open.
        XCTAssertTrue(source.contains("on cleanupUploadPage()\n    if uploadMenuTracking then return"))
        // While it waits for the dialog, too.
        let wait = try XCTUnwrap(source.range(of: "if selectionResult is not \"PENDING\" then my refuseUploadResult(selectionResult)\n        tell application \"System Events\" to tell process \"Safari\"\n            if exists sheet 1 of front window then\n                if (count sheets"))
        XCTAssertLessThan(clicked.lowerBound, wait.lowerBound)
    }

    /// What an error says of the dialog and of the page is what was seen last.
    // spectra-scenario: file-upload / The upload stops with its file dialog open / what was seen last
    // spectra-scenario: file-upload / The page changes when it gets the file
    func testAnErrorSaysWhatWasSeenLast() async throws {
        let dialog = NativeUploadScript.dialogMayBeOpen, page = NativeUploadScript.pageMayHaveTheFile
        for (answers, sheets, says) in [(["PENDING"], ["open"], dialog), (["PENDING"], ["none"], page), (["PENDING"], ["unknown"], page + dialog),
                                        (["GONE"], ["none"], page), (["OWNER_CHANGED"], ["none"], page), (["OWNER_CHANGED"], ["open"], page + dialog), (["GONE"], ["open"], page + dialog), (["PENDING", "OWNER_CHANGED"], ["open"], page + dialog),
                                        (["a text of the page"], ["none"], page)] {
            let end = try await ending(answers: answers, sheets: sheets, error: "stopped")
            XCTAssertEqual(end.outcome, "stopped\(says)|-2700", "\(answers) \(sheets)")
        }
        // Before Paste the page is not said to have the file, and before the click there is no dialog and no question.
        let before = try await ending(answers: ["PENDING"], sheets: ["open"], error: "stopped", pasted: false)
        XCTAssertEqual(before.outcome, "stopped\(dialog)|-2700")
        let gone = try await ending(answers: ["PENDING"], sheets: ["none"], error: "stopped", pasted: false)
        XCTAssertEqual(gone.outcome, "stopped|-2700")
        let early = try await ending(answers: ["RECEIPT"], sheets: ["open"], error: "stopped", pasted: false, opened: false)
        XCTAssertEqual(early.outcome, "stopped|-2700"); XCTAssertEqual(early.reads, 0)
        // A new document in the place of the page, after the last press.
        let changed = try await ending(answers: ["OWNER_CHANGED"], sheets: ["none"])
        XCTAssertEqual(changed.outcome, "The page or its file field changed while the file dialog was open\(page)|-2700")
        // Chosen by hand before Paste, and the page left with it.
        let left = try await ending(answers: ["OWNER_CHANGED"], sheets: ["none"], error: "stopped", pasted: false)
        XCTAssertEqual(left.outcome, "stopped\(page)|-2700")
        let closed = try await ending(answers: ["GONE"], sheets: ["none"], error: "stopped", pasted: false)
        XCTAssertEqual(closed.outcome, "stopped\(page)|-2700")
        // With the dialog still there, nothing was chosen in it.
        let waiting = try await ending(answers: ["OWNER_CHANGED"], sheets: ["open"], error: "stopped", pasted: false)
        XCTAssertEqual(waiting.outcome, "stopped\(dialog)|-2700")
        // What became of the file is known: a page that leaves after that adds nothing.
        for (answer, says) in [("MISMATCH_NAME", "Native upload selected file verification failed: the page got another file (MISMATCH_NAME)"),
                               ("CANCELLED", "The file dialog closed and the page got no new file: it was cancelled, or the field holds this file already")] {
            for gone in ["OWNER_CHANGED", "GONE"] {
                let known = try await ending(answers: [answer, gone], sheets: ["none"])
                XCTAssertEqual(known.outcome, says + "|-2700", gone)
            }
            // The last look says it as well, in the place of another error and of the time that is over.
            let last = try await ending(answers: [answer], sheets: ["none"], error: "stopped")
            XCTAssertEqual(last.outcome, says + "|-2700")
            let late = try await ending(answers: ["PENDING", answer], sheets: ["none"], error: "over", number: NativeUploadScript.deadlineOver)
            XCTAssertEqual(late.outcome, says + "|-2700")
        }
        // What the page answers is not shown: it can be any text.
        let text = try await ending(answers: ["x: execution error: SB_UPLOAD_INPUT_NOT_FOUND"], sheets: ["none"])
        XCTAssertEqual(text.outcome, "Native upload selected file verification failed: the page gave no valid answer\(page)|-2700")
        let nested = try await ending(answers: ["PENDING"], sheets: ["nested"])
        XCTAssertEqual(nested.outcome, "Safari asks something in its file dialog; nothing further was pressed\(dialog)|-2700")
        // The time has words of its own, which name both.
        let over = try await ending(answers: ["PENDING"], sheets: ["none"], limit: 6)
        XCTAssertEqual(over.outcome, "Native upload deadline expired|\(NativeUploadScript.deadlineOver)")
    }

    // spectra-scenario: file-upload / Cancel with an already matching file
    func testOldSelectionAndChangedOwnerCannotSucceed() throws {
        let context = try context()
        initialize(context)
        context.evaluateScript("input.files=[{name:'café.txt',size:17,lastModified:123456}]")
        XCTAssertEqual(result(context), "PENDING", "Old selection cannot prove this attempt succeeded")
        context.evaluateScript("window.location.href='https://fixture.invalid/elsewhere';listener({target:input,isTrusted:true})")
        XCTAssertEqual(result(context), "OWNER_CHANGED")
    }

    func testElementReplacementAndDetachmentRejected() throws {
        for mutation in ["input.isConnected=false", "document.querySelector=function(){return {}}", "input.ownerDocument={}", "input.type='text'", "input.disabled=true"] {
            let context = try context()
            initialize(context)
            context.evaluateScript(mutation)
            XCTAssertEqual(result(context), "OWNER_CHANGED", mutation)
        }
    }

    func testCleanupRemovesOnlyOwnPageStateAndListener() throws {
        let context = try context()
        initialize(context)
        XCTAssertEqual(context.evaluateScript(NativeUploadScript.cleanupJS(nonce: "fixture"))?.toString(), "OK")
        XCTAssertTrue(context.evaluateScript("listener === null")!.toBool())
        XCTAssertEqual(result(context), "OWNER_CHANGED")
    }

    func testUntrustedChangeCannotTurnOldSelectionIntoSuccess() throws {
        let context = try context()
        initialize(context)
        context.evaluateScript("input.files=[{name:'café.txt',size:17,lastModified:123456}];listener({target:input,isTrusted:false})")
        XCTAssertEqual(result(context), "PENDING")
    }

    func testRefSelectorAndEscapedNonceExecuteWithoutInjection() throws {
        let context = try context()
        context.evaluateScript("window.__sbRefs=[input]")
        let nonce = "'\\\n\u{2028};throw Error('injected');"
        XCTAssertEqual(context.evaluateScript(NativeUploadScript.initializeJS(selector: "@e1", nonce: nonce, fileName: "café.txt", fileSize: 17, modificationTimeMilliseconds: 123456, receiptToken: NativeUploadDOMFixture.receipt))?.toString(), "OK")
        XCTAssertEqual(context.evaluateScript(NativeUploadScript.ownerJS(selector: "@e1", nonce: nonce))?.toString(), "OK")
        context.evaluateScript("window.__sbRefs=[{}]")
        XCTAssertEqual(context.evaluateScript(NativeUploadScript.ownerJS(selector: "@e1", nonce: nonce))?.toString(), "OWNER_CHANGED")
        XCTAssertNil(context.exception)
    }

    func testActualAppleScriptGuardsRejectBeforeDispatch() async throws {
        let source = script()
        func handler(_ name: String) throws -> String {
            let begin = try XCTUnwrap(source.range(of: "on \(name)()"))
            let end = try XCTUnwrap(source.range(of: "end \(name)", range: begin.lowerBound..<source.endIndex))
            return String(source[begin.lowerBound..<end.upperBound])
        }
        let deadline = try handler("checkUploadDeadline").replacingOccurrences(
            of: "((current application's NSProcessInfo's processInfo()'s systemUptime()) as real)", with: "clockTick")
        let clipboard = try handler("checkUploadClipboard").replacingOccurrences(
            of: "((current application's NSPasteboard's generalPasteboard()'s changeCount()) as integer)", with: "pasteboardCount")
        XCTAssertFalse(deadline.contains("current application"))
        XCTAssertFalse(clipboard.contains("current application"))
        for (beforeTick, afterTick, beforeClipboard, afterClipboard, owner, prefix, checked) in [
            (0, 1, 42, 42, true, "OK", true),
            (10, 10, 42, 42, true, "Native upload deadline expired", false),
            (0, 10, 42, 42, true, "Native upload deadline expired", true),
            (0, 1, 43, 42, true, "Clipboard changed", false),
            (0, 1, 42, 43, true, "Clipboard changed", true),
            (0, 1, 42, 42, false, "owner", true)
        ] {
            let isolated = """
            property clockTick : \(beforeTick)
            property pasteboardCount : \(beforeClipboard)
            property uploadEndTime : 10
            property ownerChecked : false
            \(deadline)
            \(clipboard)
            on verifyUploadOwner()
                set ownerChecked to true
                if not \(owner ? "true" : "false") then error "owner"
                set clockTick to \(afterTick)
                set pasteboardCount to \(afterClipboard)
            end verifyUploadOwner
            try
                \(NativeUploadScript.stateGuardScript())
                return "OK:" & ownerChecked
            on error messageText
                return messageText & ":" & ownerChecked
            end try
            """
            let outcome = try await SafariBridge.runShell("/usr/bin/osascript", ["-e", isolated], timeout: 3)
            XCTAssertTrue(outcome.hasPrefix(prefix), outcome)
            XCTAssertTrue(outcome.hasSuffix(checked ? ":true" : ":false"), outcome)
        }
    }

    func testInitialNativeTabIsCapturedBeforeActivation() {
        let source = script()
        XCTAssertTrue(source.contains("set uploadTabIndex to index of current tab of window id uploadWindowID"))
        XCTAssertTrue(source.contains("if index of current tab of window id uploadWindowID is not uploadTabIndex"))
        XCTAssertTrue(source.contains("my verifyUploadNativeTarget()\n    activate"))
        XCTAssertTrue(source.contains("my verifyUploadNativeTarget()\n    set index of window id uploadWindowID to 1"))
    }

    func testMenuTrackingAvoidsSafariAppleEventsAndCancelsOwnedMenuBeforePageCleanup() throws {
        let source = script()
        let opened = try XCTUnwrap(source.range(of: "perform action \"AXPress\" of editItem"))
        let pasted = try XCTUnwrap(source.range(of: "perform action \"AXPress\" of pasteItem", range: opened.upperBound..<source.endIndex))
        let tracking = String(source[opened.upperBound..<pasted.lowerBound])
        for forbidden in ["verifyUploadPanel()", "verifyUploadState()", "verifyUploadOwner()", "verifyUploadNativeTarget()", "do JavaScript", "tell application \"Safari\""] {
            XCTAssertFalse(tracking.contains(forbidden), forbidden)
        }
        XCTAssertTrue(tracking.contains("my verifyUploadMenuState()"))
        XCTAssertTrue(source.contains("if uploadMenuTracking then return"))
    }

    func testMenuGuardTransitiveHelpersNeverSendSafariAppleEvents() throws {
        let source = script()
        for name in ["verifyUploadMenuState", "verifyUploadAXPanel", "verifyUploadAXOwner", "checkUploadDeadline", "checkUploadClipboard"] {
            let begin = try XCTUnwrap(source.range(of: "on \(name)()"))
            let end = try XCTUnwrap(source.range(of: "end \(name)", range: begin.lowerBound..<source.endIndex))
            let handler = String(source[begin.lowerBound..<end.upperBound])
            for forbidden in ["tell application \"Safari\"", "do JavaScript", "verifyUploadState()", "verifyUploadOwner()", "verifyUploadNativeTarget()"] {
                XCTAssertFalse(handler.contains(forbidden), "\(name): \(forbidden)")
            }
        }
    }

    func testPasteExplicitlyClosesOwnedEditMenuBeforeSafariCalls() throws {
        let source = script()
        XCTAssertFalse(source.contains("AXSelected"))
        XCTAssertFalse(source.contains("awaitUploadMenuClosed"))
        // The title is read just before the menu opens, and compared only while it is open.
        let title = try XCTUnwrap(source.range(of: "set uploadAXWindowName to name of front window")), press = try XCTUnwrap(source.range(of: "perform action \"AXPress\" of editItem"))
        XCTAssertLessThan(title.lowerBound, press.lowerBound)
        XCTAssertEqual(source.components(separatedBy: "my verifyUploadAXOwner()").count, 2)
        let pasted = try XCTUnwrap(source.range(of: "perform action \"AXPress\" of pasteItem"))
        let resumed = try XCTUnwrap(source.range(of: "my verifyUploadCompletionTarget()", range: pasted.upperBound..<source.endIndex))
        XCTAssertTrue(source[pasted.upperBound..<resumed.lowerBound].contains("my closeOwnedUploadMenu()"))
    }

    /// The menu that this script opened is closed whatever else changed, and once.
    func testTheEditMenuIsClosedOnce() async throws {
        let source = script()
        func handler(_ name: String) throws -> String {
            let begin = try XCTUnwrap(source.range(of: "on \(name)()")), end = try XCTUnwrap(source.range(of: "end \(name)", range: begin.lowerBound..<source.endIndex))
            return String(source[begin.lowerBound..<end.upperBound])
                .replacingOccurrences(of: "tell application \"System Events\" to tell process \"Safari\"", with: "tell me")
                .replacingOccurrences(of: "perform action \"AXCancel\" of menu 1 of uploadEditItem", with: "my simulateAXCancel()")
        }
        let handlers = try handler("closeOwnedUploadMenu") + "\n" + handler("cancelOwnedUploadMenu")
        XCTAssertFalse(handlers.contains("tell application") || handlers.contains("verifyUpload"), handlers)
        for (cancelFails, expected) in [(false, "1:false"), (true, "1:true")] {
            let isolated = """
            property uploadMenuTracking : true
            property uploadMenuCancelAttempted : false
            property dispatchCount : 0
            \(handlers)
            on simulateAXCancel()
                set dispatchCount to dispatchCount + 1
                if \(cancelFails) then error "unknown cancel outcome"
            end simulateAXCancel
            try
                my closeOwnedUploadMenu()
            end try
            my cancelOwnedUploadMenu()
            return (dispatchCount as text) & ":" & uploadMenuTracking
            """
            let outcome = try await SafariBridge.runShell("/usr/bin/osascript", ["-e", isolated], timeout: 60)
            XCTAssertEqual(outcome, expected)
        }
    }

    func testAbsoluteDeadlineAndStableTargetContract() throws {
        let source = script(windowID: 901, tabIndex: 4, deadlineUptime: 1234.5)
        XCTAssertTrue(source.contains("set uploadEndTime to 1234.5"))
        XCTAssertFalse(source.contains("systemUptime()) as real) + 8"))
        XCTAssertTrue(source.contains("set uploadWindowID to 901"))
        XCTAssertTrue(source.contains("if uploadTabIndex is not 4 then error"))
        XCTAssertTrue(source.contains("with timeout of 1 second"))
        let tabCheck = try XCTUnwrap(source.range(of: "if uploadTabIndex is not 4 then error"))
        let raise = try XCTUnwrap(source.range(of: "set index of window id uploadWindowID to 1"))
        XCTAssertLessThan(tabCheck.lowerBound, raise.lowerBound)
        for name in ["cancelOwnedUploadMenu", "cleanupUploadPage"] {
            let begin = try XCTUnwrap(source.range(of: "on \(name)()"))
            let end = try XCTUnwrap(source.range(of: "end \(name)", range: begin.lowerBound..<source.endIndex))
            XCTAssertTrue(source[begin.lowerBound..<end.upperBound].contains("with timeout of 1 second"))
        }
    }

    /// The script stops itself, with the number that the caller knows the timeout by, and cleans up before the watchdog comes.
    func testTheScriptStopsItselfWhenTheTimeIsOver() async throws {
        let source = script(deadlineUptime: 5)
        let begin = try XCTUnwrap(source.range(of: "on checkUploadDeadline()")), end = try XCTUnwrap(source.range(of: "end checkUploadDeadline", range: begin.lowerBound..<source.endIndex))
        let assignment = try XCTUnwrap(source.split(separator: "\n").first { $0.hasPrefix("set uploadEndTime to ") })
        let isolated = """
        use framework "Foundation"
        use scripting additions
        property uploadEndTime : 0
        \(source[begin.lowerBound..<end.upperBound])
        \(assignment)
        try
            my checkUploadDeadline()
        on error message number code
            return message & "|" & code
        end try
        """
        let result = try await SafariBridge.runShell("/usr/bin/osascript", ["-e", isolated], timeout: 60)
        XCTAssertEqual(result, "Native upload deadline expired|\(NativeUploadScript.deadlineOver)")
        let stopped = try await ending(answers: ["PENDING"], sheets: ["open"], limit: 6)
        XCTAssertEqual(stopped.outcome, result); XCTAssertTrue(stopped.cleaned)
    }

    /// The two places that say whether the field was clicked and whether the file was pasted come before what they are about.
    func testWhatWasDoneIsNotedBeforeItIsDone() throws {
        let source = script()
        for (note, act) in [("set uploadOpened to true", "set openResult to do JavaScript"), ("set uploadPasted to true", "perform action \"AXPress\" of pasteItem")] {
            let noted = try XCTUnwrap(source.range(of: note)), done = try XCTUnwrap(source.range(of: act))
            XCTAssertLessThan(noted.lowerBound, done.lowerBound, note)
        }
        XCTAssertTrue(source.contains("if openResult is not \"OK\" then set uploadOpened to false"))
    }

    func testPreconfirmationExecutesNativeSelectionAndRejectsUncertainEvidence() async throws {
        let source = script()
        let begin = try XCTUnwrap(source.range(of: "-- Paste can accept directly"))
        let end = try XCTUnwrap(source.range(of: "-- Nothing is pressed from here on", range: begin.upperBound..<source.endIndex))
        var fragment = String(source[begin.lowerBound..<end.lowerBound])
        let selection = try XCTUnwrap(fragment.split(separator: "\n").first { $0.contains("set selectionResult to my readUploadCompletion()") })
        fragment = fragment.replacingOccurrences(of: String(selection), with: "set selectionResult to observedDelivery")
        let buttons = try XCTUnwrap(fragment.range(of: "set fileButtons to buttons of sheet 1 of front window"))
        let title = try XCTUnwrap(fragment.range(of: "set confirmationTitle to title of confirmationButton", range: buttons.lowerBound..<fragment.endIndex))
        fragment.replaceSubrange(buttons.lowerBound..<title.upperBound, with: "set confirmationTitle to \"Open\"")
        fragment = fragment
            .replacingOccurrences(of: "tell application \"System Events\" to tell process \"Safari\"", with: "tell me")
            .replacingOccurrences(of: "(exists sheet 1 of front window)", with: "true")
            .replacingOccurrences(of: "perform action \"AXPress\" of confirmationButton", with: "set dispatchCount to dispatchCount + 1")
            .replacingOccurrences(of: "current application's SBNativeUploadBridge's logConfirmation:confirmationTitle", with: "my recordConfirmation(confirmationTitle)")
        XCTAssertFalse(fragment.contains("tell application"))
        for (delivery, evidence, clipboardChangesAtRead, expectedDispatch, minimumReads, allowLog) in [
            ("PENDING", "MATCH", 0, 1, 1, true),
            ("PENDING", "UNKNOWN", 0, 0, 1, true),
            ("PENDING", "MISMATCH", 0, 0, 1, true),
            ("PENDING", "AMBIGUOUS", 0, 0, 1, true),
            ("PENDING", "MATCH", 1, 0, 1, true),
            ("PENDING", "MATCH", 2, 0, 2, true),
            ("OK", "UNKNOWN", 0, 0, 0, true),
            ("PENDING", "MATCH", 0, 0, 2, false)
        ] {
            let isolated = """
            property observedDelivery : "\(delivery)"
            property dispatchCount : 0
            property reads : 0
            property staleClipboard : false
            on checkUploadDeadline()
            end checkUploadDeadline
            on checkUploadClipboard()
                if staleClipboard then error "clipboard changed"
            end checkUploadClipboard
            on verifyUploadCompletionTarget()
                my checkUploadClipboard()
            end verifyUploadCompletionTarget
            on verifyUploadPanel()
                my checkUploadClipboard()
            end verifyUploadPanel
            on readUploadSelection()
                set reads to reads + 1
                if reads is \(clipboardChangesAtRead) then set staleClipboard to true
                return "\(evidence)"
            end readUploadSelection
            on recordConfirmation(t)
                return \(allowLog ? "true" : "false")
            end recordConfirmation
            try
                \(fragment)
            end try
            return (dispatchCount as text) & ":" & reads
            """
            let outcome = try await SafariBridge.runShell("/usr/bin/osascript", ["-e", isolated], timeout: 3)
            print("native evidence adapter: \(delivery)/\(evidence)/\(clipboardChangesAtRead) -> \(outcome)")
            let fields = outcome.split(separator: ":")
            XCTAssertEqual(fields.first, Substring(String(expectedDispatch)), "\(delivery)/\(evidence)/\(clipboardChangesAtRead): \(outcome)")
            XCTAssertGreaterThanOrEqual(Int(fields.last ?? "") ?? -1, minimumReads)
        }
    }

}
