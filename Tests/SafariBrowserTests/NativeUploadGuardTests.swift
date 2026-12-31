import AppKit
import Foundation
import JavaScriptCore
import XCTest
@testable import SafariBrowser

/// The checks and the look-ups of the worker's script, run by `osascript`. What they ask Safari and System Events is
/// replaced by variables; the comparisons, the names and the order are those of the script. In every case one answer is
/// another one, so a check that is left out lets something be clicked or pressed.
final class NativeUploadGuardTests: XCTestCase {
    private static let handlers = ["checkUploadDeadline", "checkUploadClipboard", "verifyUploadNativeTarget", "verifyUploadOwner", "verifyUploadState",
                                   "verifyUploadCompletionTarget", "verifyUploadAXOwner", "verifyUploadAXPanel", "verifyUploadPanel", "verifyUploadMenuState", "verifyFreshUploadMenuState",
                                   "lookAt", "waitForUploadFront", "verifyUploadFrontmost", "uploadSheetCount"]
    private let source = NativeUploadScript.make(selector: "#file", path: "/tmp/owned.txt", fileSize: 5, modificationTimeMilliseconds: 1000,
        clipboardChangeCount: 42, timeout: 8, nonce: "guards", windowID: 901, deadlineUptime: 100)

    private func handler(_ name: String) throws -> String {
        let begin = try XCTUnwrap(source.range(of: "on \(name)(")), end = try XCTUnwrap(source.range(of: "end \(name)", range: begin.lowerBound..<source.endIndex))
        return String(source[begin.lowerBound..<end.upperBound])
    }

    private func part(from: String, to: String, included: Bool = true) throws -> String {
        let begin = try XCTUnwrap(source.range(of: from), from), end = try XCTUnwrap(source.range(of: to, range: begin.upperBound..<source.endIndex), to)
        return String(source[begin.lowerBound..<(included ? end.upperBound : end.lowerBound)])
    }

    /// Runs `body` with the handlers of the script. `answers` are the ones that differ from those of an upload that is all right.
    private func run(_ body: String, _ answers: [String: String] = [:], afterPreparing: [String: String] = [:], helpers: String = "", result: String) async throws -> String {
        let owner = NativeUploadScript.ownerJS(selector: "#file", nonce: "guards").escapedForAppleScript
        let initial = try part(from: "set initialResult to do JavaScript \"", to: "\" in current tab of window id uploadWindowID\n")
        let open = try part(from: "set openResult to do JavaScript \"", to: "\" in current tab of window id uploadWindowID\n")
        var text = try Self.handlers.map(handler).joined(separator: "\n") + "\n" + helpers + "\non body()\n\(body)\nend body"
        for (asked, answer) in [
            (initial, "set initialResult to my prepare()\n"), (open, "set openResult to my clickField()\n"),
            ("do JavaScript \"\(owner)\" in current tab of window id uploadWindowID", "ownerAnswer"),
            ("tell application \"System Events\" to tell process \"Safari\"", "tell me"), ("tell application \"Safari\"", "tell me"),
            ("(current application's NSProcessInfo's processInfo()'s systemUptime()) as real", "uptime"),
            ("(current application's NSPasteboard's generalPasteboard()'s changeCount()) as integer", "clipboardCount"),
            ("(exists window id uploadWindowID)", "windowIsThere"), ("index of current tab of window id uploadWindowID", "currentTab"),
            ("URL of current tab of window id uploadWindowID", "currentURL"), ("id of front window", "frontID"), ("(current application's SBNativeUploadBridge's lookAt:uploadQuestion) as text", "my seen(uploadQuestion)"),
            ("(current application's SBNativeUploadBridge's lookAfterwardsAt:\"sheets\") as text", "my seen(\"sheets\")"),
        ] { text = text.replacingOccurrences(of: asked, with: answer) }
        for left in ["tell application", "do JavaScript", "current application", "window id", "front window", "perform action"] {
            XCTAssertFalse(text.contains(left), "\(left) is not replaced: \(text)")
        }
        var state = ["windowIsThere": "true", "currentTab": "2", "currentURL": "\"https://a.example/Up\"", "frontID": "901", "isFirst": "true", "ownerAnswer": "\"OK\"",
                     "isFrontmost": "true", "sheetCount": "1", "nested": "false", "unreadable": "\"\"", "silentLooks": "1000", "lateLook": "0", "frontAtLook": "0", "slowTimes": "0", "uptime": "1", "clipboardCount": "42", "answer": "\"OK\""]
        for (name, value) in answers { XCTAssertNotNil(state[name], name); state[name] = value }
        let isolated = """
        property uploadWindowID : 901
        property uploadPageURL : "https://a.example/Up"
        property uploadTabIndex : 2
        property uploadEndTime : 100
        property uploadOpened : false
        property uploadPasted : false
        property uploadInitialized : false
        property uploadMenuTracking : false
        property uploadEditItem : missing value
        \(source.components(separatedBy: "\n").filter { $0.contains("property uploadFrontLimit :") || $0.contains("property uploadFreshLimit :") }.joined(separator: "\n"))
        property slowSheets : 0
        property frontLooks : 0
        property prepared : 0
        property asked : 0
        property clicks : 0
        \(state.map { "property \($0.key) : \($0.value)" }.sorted().joined(separator: "\n"))
        on prepare()
            set prepared to prepared + 1
        \(afterPreparing.map { "    set \($0.key) to \($0.value)" }.joined(separator: "\n"))
            return answer
        end prepare
        on seen(question)
            if question is unreadable then
                set asked to asked + 1
                if asked > silentLooks then set unreadable to ""
                if asked is lateLook then set uptime to 100
                if unreadable is not "" then return "UNKNOWN"
            end if
            if question is "sheets" then
                set slowSheets to slowSheets + 1
                if slowSheets <= slowTimes then set uptime to uptime + 2.5
                return sheetCount as text
            end if
            set answer to missing value
            if question is "front" then
                set answer to isFrontmost
                set frontLooks to frontLooks + 1
                if frontAtLook > 0 then
                    set answer to frontLooks is frontAtLook
                    set uptime to uptime + 4
                end if
            end if
            if question is "first" then set answer to isFirst
            if question is "nested" then set answer to nested
            if answer then return "YES"
            return "NO"
        end seen
        on clickField()
            set clicks to clicks + 1
            return "OK"
        end clickField
        \(text)
        set outcome to "passed"
        try
            my body()
        on error message
            set outcome to message
        end try
        return outcome & "|" & \(result)
        """
        return try await SafariBridge.runShell("/usr/bin/osascript", ["-e", isolated], timeout: 60)
    }

    /// Each check before an action on the file dialog stops the script by itself.
    // spectra-scenario: file-upload / Incomplete or conflicting selection evidence
    func testEveryCheckStopsTheScriptByItself() async throws {
        let panel = [("windowIsThere", "false", "target window disappeared"), ("currentTab", "1", "target tab changed"), ("currentURL", "\"https://a.example/other\"", "target page changed"),
                     ("currentURL", "\"https://a.example/up\"", "target page changed"), ("frontID", "902", "target window changed"), ("ownerAnswer", "\"OWNER_CHANGED\"", "document or input changed"),
                     ("isFrontmost", "false", "lost focus"), ("sheetCount", "0", "file dialog is unavailable"), ("sheetCount", "2", "file dialog is unavailable"), ("nested", "true", "Nested sheet"),
                     ("uptime", "100", "deadline expired"), ("clipboardCount", "43", "Clipboard changed")]
            + ["front", "sheets", "nested"].map { ("unreadable", "\"\($0)\"", "could not be read") }
        let menu = panel.filter { ["isFrontmost", "sheetCount", "nested", "unreadable", "uptime", "clipboardCount"].contains($0.0) }
            + [("isFirst", "false", "window in front changed"), ("unreadable", "\"first\"", "could not be read")]
        let completion = panel.filter { ["windowIsThere", "currentTab", "frontID", "isFrontmost", "uptime", "clipboardCount"].contains($0.0) || $0.1 == "\"front\"" }
        for (check, faults, ignored) in [("verifyUploadPanel", panel, ["isFirst": "false"]),
                                         // Safari answers nothing while its menu is open.
                                         ("verifyUploadMenuState", menu, ["frontID": "902", "currentURL": "\"x\"", "ownerAnswer": "\"x\""]),
                                         // The page may have used the file already.
                                         ("verifyUploadCompletionTarget", completion, ["currentURL": "\"x\"", "ownerAnswer": "\"x\"", "sheetCount": "0", "isFirst": "false"])] {
            let fine = try await run("my \(check)()", ignored, result: "0")
            XCTAssertEqual(fine, "passed|0", check)
            for (name, value, says) in faults {
                let outcome = try await run("my \(check)()", [name: value], result: "0")
                XCTAssertTrue(outcome.contains(says), "\(check), \(name) = \(value): \(outcome)")
            }
        }
    }

    /// macOS can keep Safari from the front, for example while it asks for a password: that is said, before anything is clicked.
    // spectra-scenario: file-upload / Safari does not come to the front
    func testSafariThatDoesNotComeToTheFrontIsNotWaitedForToTheEnd() async throws {
        for (answers, expected) in [(["frontAtLook": "2"], "passed|2"), (["frontAtLook": "99"], "|3"), (["isFrontmost": "false", "uptime": "100"], "deadline expired|0"), (["clipboardCount": "43"], "|0")] {
            let outcome = try await run("my waitForUploadFront()", answers, result: "frontLooks")
            XCTAssertTrue(outcome.hasSuffix(expected), outcome)
            XCTAssertEqual(outcome.contains("did not come to the front, so nothing was clicked"), answers["frontAtLook"] == "99", outcome)
        }
    }

    /// Nothing is pasted on what was seen more than two seconds before.
    // spectra-scenario: file-upload / Safari stops for a moment in the last check
    func testWhatWasSeenBeforePasteIsNotOld() async throws {
        for (slow, expected) in [("0", "passed|1"), ("1", "passed|2"), ("4", "passed|5"), ("5", "nothing was pasted|5")] {
            let outcome = try await run("my verifyFreshUploadMenuState()", ["slowTimes": slow], result: "slowSheets")
            XCTAssertTrue(outcome.hasSuffix(expected), "\(slow): \(outcome)")
        }
        let paste = try part(from: "set pasteItem to item 1 of pasteItems", to: "perform action \"AXPress\" of pasteItem")
        XCTAssertTrue(paste.contains("my verifyFreshUploadMenuState()"), paste)
        for line in ["property uploadFrontLimit : 10\n", "property uploadUnclearLimit : 3\n", "property uploadFreshLimit : 2.0\n", "property uploadLookLimit : 0.75\n"] { XCTAssertTrue(source.contains(line), line) }
    }

    /// Safari can be busy for a moment: it is asked again. What stays unread stops the script, and the time that is over is said as that.
    // spectra-scenario: file-upload / The window and its dialog are read / Safari is busy for a moment
    func testABusySafariIsAskedAgain() async throws {
        for (question, check) in [("front", "verifyUploadPanel"), ("sheets", "verifyUploadPanel"), ("nested", "verifyUploadPanel"), ("first", "verifyUploadMenuState")] {
            for (answers, expected) in [(["silentLooks": "2"], "passed|3"), ([:], "could not be read; no further file action was sent|5"), (["lateLook": "2"], "deadline expired|2")] as [([String: String], String)] {
                let outcome = try await run("my \(check)()", ["unreadable": "\"\(question)\""].merging(answers) { $1 }, result: "asked")
                XCTAssertTrue(outcome.hasSuffix(expected), "\(question) \(answers): \(outcome)")
            }
        }
    }

    /// Nothing is written into the page, and nothing is clicked, when something is wrong before that step.
    // spectra-scenario: file-upload / A dialog is open before a native upload
    func testNothingIsClickedWhenSomethingIsWrongBefore() async throws {
        let body = try part(from: "my verifyUploadNativeTarget()\n    tell application \"Safari\"\n        if id of front window is not uploadWindowID then error \"Native upload target window changed before opening\"", to: "if openResult is not \"OK\" then error \"The page or its file field changed before the file dialog was opened\"")
        let faults = [("windowIsThere", "false"), ("currentTab", "1"), ("currentURL", "\"https://a.example/other\""), ("frontID", "902"), ("sheetCount", "1"), ("uptime", "100"), ("clipboardCount", "43")]
        let fine = try await run(body, ["sheetCount": "0"], result: "prepared & \":\" & clicks & \":\" & uploadOpened")
        XCTAssertEqual(fine, "passed|1:1:true")
        for (name, value) in faults {
            let before = try await run(body, ["sheetCount": "0"].merging([name: value]) { $1 }, result: "prepared & \":\" & clicks & \":\" & uploadOpened")
            XCTAssertTrue(before.hasSuffix("|0:0:false") && !before.hasPrefix("passed"), "\(name) before: \(before)")
        }
        for (name, value) in faults + [("ownerAnswer", "\"OWNER_CHANGED\""), ("isFrontmost", "false")] {
            let after = try await run(body, ["sheetCount": "0"], afterPreparing: [name: value], result: "prepared & \":\" & clicks & \":\" & uploadOpened")
            XCTAssertTrue(after.hasSuffix("|1:0:false") && !after.hasPrefix("passed"), "\(name) after: \(after)")
        }
        // What the page answers is worded by the script, and nothing of it is shown.
        for (answer, says) in [("NOT_FOUND", "SB_UPLOAD_INPUT_NOT_FOUND"), ("INVALID_INPUT", "--native needs an enabled <input type=file>"), ("text of the page", "The file field could not be prepared")] {
            let outcome = try await run(body, ["sheetCount": "0", "answer": "\"\(answer)\""], result: "clicks")
            XCTAssertTrue(outcome.contains(says) && outcome.hasSuffix("|0") && !outcome.contains("text of the page"), outcome)
        }
    }

    /// The wait for the file dialog: it ends with one dialog, and with everything that says that none will come.
    // spectra-scenario: file-upload / The file dialog is cancelled
    func testTheWaitForTheFileDialog() async throws {
        let body = try part(from: "my verifyUploadState()\n        -- The person can have cancelled it", to: "        delay 0.1\n    end repeat")
            .replacingOccurrences(of: "delay 0.1", with: "error \"waits\"")
        for (answers, page, expected) in [
            ([:], "PENDING", "passed"), (["sheetCount": "0"], "PENDING", "waits"), (["sheetCount": "2"], "PENDING", "Multiple native upload sheets"),
            (["ownerAnswer": "\"OWNER_CHANGED\""], "PENDING", "document or input changed"), (["isFrontmost": "false"], "PENDING", "lost focus"),
            (["sheetCount": "0"], "CANCELLED", "refused CANCELLED"), ([:], "OK", "refused OK"),
        ] as [([String: String], String, String)] {
            let outcome = try await run("repeat\n" + body, answers, helpers: """
            property selectionResult : "PENDING"
            on readUploadCompletion()
                return "\(page)"
            end readUploadCompletion
            on refuseUploadResult(uploadResult)
                error "refused " & uploadResult
            end refuseUploadResult
            """, result: "0")
            XCTAssertTrue(outcome.contains(expected), "\(answers) \(page): \(outcome)")
        }
    }

    /// What is not seen is not said to be closed.
    func testWhatIsSeenOfTheDialog() async throws {
        for (answers, expected) in [([:], "open"), (["sheetCount": "0"], "none"), (["frontID": "902"], "unknown"), (["unreadable": "\"sheets\""], "unknown")] as [([String: String], String)] {
            let text = try handler("uploadSheetState")
            let outcome = try await run("return 0", answers, helpers: text, result: "my uploadSheetState()")
            XCTAssertEqual(outcome, "passed|\(expected)", "\(answers)")
        }
    }

    /// `whose` is for the elements of an application; here the same names pick from a list.
    private func picking(_ text: String) throws -> String {
        let query = try NSRegularExpression(pattern: #"set (\w+) to (menu bar items of menu bar 1|menu items of menu 1 of editItem) whose name is "([^"]+)" or name is "([^"]+)""#)
        XCTAssertEqual(query.numberOfMatches(in: text, range: NSRange(text.startIndex..., in: text)), 2)
        return query.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: "set $1 to my picked(\"$2\", {\"$3\", \"$4\"})")
    }

    /// One Edit menu and one Paste, by their names, and only when they can be used.
    func testTheMenuItemsAreFoundByTheirNames() async throws {
        let body = try picking(part(from: "tell application \"System Events\" to tell process \"Safari\"\n        set editMenus to", to: "perform action \"AXPress\" of pasteItem\n    end tell"))
            .replacingOccurrences(of: "perform action \"AXPress\" of editItem", with: "set opened to opened + 1")
            .replacingOccurrences(of: "perform action \"AXPress\" of pasteItem", with: "set pastes to pastes + 1")
        func items(_ list: [(String, Bool)]) -> String { "{" + list.map { "{|name|:\"\($0.0)\", |enabled|:\($0.1)}" }.joined(separator: ", ") + "}" }
        func outcome(menus: [(String, Bool)], items paste: [(String, Bool)], _ answers: [String: String] = [:]) async throws -> String {
            try await run(body.replacingOccurrences(of: "enabled of", with: "|enabled| of"), answers, helpers: """
            property opened : 0
            property pastes : 0
            on picked(place, names)
                set found to {}
                set pool to \(items(paste))
                if place starts with "menu bar" then set pool to \(items(menus))
                repeat with candidate in pool
                    if names contains {|name| of candidate} then set end of found to contents of candidate
                end repeat
                return found
            end picked
            """, result: "opened & \":\" & pastes & \":\" & uploadPasted")
        }
        for (menu, paste) in [("Edit", "Paste"), ("編輯", "貼上")] {
            let found = try await outcome(menus: [("File", true), (menu, true)], items: [("Copy", true), (paste, true), ("Paste and Match Style", true)])
            XCTAssertEqual(found, "passed|1:1:true", menu)
        }
        let edit = [("Edit", true)], paste = [("Paste", true)]
        for (menus, items, answers, ends) in [
            ([("File", true)], paste, [:], "|0:0:false"), ([("Edit", true), ("編輯", true)], paste, [:], "|0:0:false"), ([("Edit", false)], paste, [:], "|0:0:false"),
            (edit, [("Copy", true)], [:], "|1:0:false"), (edit, [("Paste", true), ("貼上", true)], [:], "|1:0:false"), (edit, [("Paste", false)], [:], "|1:0:false"),
            (edit, paste, ["sheetCount": "0"], "|0:0:false"), (edit, paste, ["clipboardCount": "43"], "|0:0:false"), (edit, paste, ["ownerAnswer": "\"OWNER_CHANGED\""], "|0:0:false"),
        ] as [([(String, Bool)], [(String, Bool)], [String: String], String)] {
            let refused = try await outcome(menus: menus, items: items, answers)
            XCTAssertTrue(refused.hasSuffix(ends) && !refused.hasPrefix("passed"), "\(menus) \(items) \(answers): \(refused)")
        }
    }

    // spectra-scenario: file-upload / The Edit menu is filled a moment after it opens / looks at the menu
    func testPasteIsLookedForAgainWhenTheMenuIsNotReadyYet() async throws {
        let body = try picking(part(from: "tell application \"System Events\" to tell process \"Safari\"\n        set editMenus to", to: "perform action \"AXPress\" of pasteItem\n    end tell"))
            .replacingOccurrences(of: "perform action \"AXPress\" of editItem", with: "set opened to opened + 1")
            .replacingOccurrences(of: "perform action \"AXPress\" of pasteItem", with: "set pastes to pastes + 1")
            .replacingOccurrences(of: "enabled of", with: "|enabled| of")
        // `early` is what the first two looks at the menu find: no menu at all, no Paste, or one that cannot be used yet.
        func outcome(_ early: String, readyAt look: Int, then: String = "") async throws -> String {
            try await run(body, helpers: """
            property opened : 0
            property pastes : 0
            property looks : 0
            on picked(place, names)
                if place starts with "menu bar" then return {{|name|:"Edit", |enabled|:true}}
                set looks to looks + 1
                \(then)
                if looks < \(look) then \(early)
                return {{|name|:"Paste", |enabled|:true}}
            end picked
            """, result: "opened & \":\" & pastes & \":\" & looks")
        }
        for early in ["error \"Can’t get menu 1.\" number -1719", "return {}", "return {{|name|:\"Paste\", |enabled|:false}}"] {
            let ready = try await outcome(early, readyAt: 3)
            XCTAssertEqual(ready, "passed|1:1:3", early)
            // It is not looked for without end, and the menu is opened once.
            let never = try await outcome(early, readyAt: 1000)
            XCTAssertTrue(never.hasSuffix("|1:0:10") && !never.hasPrefix("passed"), "\(early): \(never)")
            // Between two looks the person can go to another app, or copy something: then nothing is pasted.
            for change in ["isFrontmost to false", "clipboardCount to 43", "uptime to 101"] {
                let left = try await outcome(early, readyAt: 3, then: "set \(change)")
                XCTAssertTrue(left.hasSuffix("|1:0:1") && !left.hasPrefix("passed"), "\(early), \(change): \(left)")
            }
        }
    }

    /// Which button it is, is read by `NativeUploadPanelReader`. Without one that can be pressed the script stops.
    // spectra-scenario: file-upload / The button of the file dialog / no button
    func testWithoutAButtonTheScriptStops() async throws {
        let body = try part(from: "set confirmationTitle to my lookAt(\"button\")", to: "\n        -- Safari can stop for a moment", included: false)
        for (seen, expected) in [("上傳", "passed|"), ("NONE", "A unique named Open/Upload button is unavailable"), ("DISABLED", "The named upload confirmation button is disabled")] {
            let outcome = try await run(body.replacingOccurrences(of: "my lookAt(\"button\")", with: "\"\(seen)\""), result: "\"\"")
            XCTAssertTrue(outcome.hasPrefix(expected), outcome)
        }
    }

    /// Only a file field that can be used gets the state of an upload.
    func testOnlyAFileFieldIsPrepared() throws {
        for change in ["input.tagName='BUTTON'", "input.type='text'", "input.disabled=true", "input.isConnected=false", "input.ownerDocument={}", "input.webkitdirectory=true"] {
            let context = try XCTUnwrap(JSContext())
            context.evaluateScript(NativeUploadDOMFixture.source); context.evaluateScript(change)
            let answer = context.evaluateScript(NativeUploadScript.initializeJS(selector: "#upload", nonce: "f", fileName: "a", fileSize: 1, modificationTimeMilliseconds: 1, receiptToken: "r"))
            XCTAssertEqual(answer?.toString(), "INVALID_INPUT", change)
            XCTAssertEqual(context.evaluateScript("Object.keys(registered).length")?.toInt32(), 0, change)
        }
    }

    /// A dialog that is open already stops the command before the worker, as it stops every command that runs JavaScript.
    // spectra-scenario: file-upload / A dialog is open before a native upload
    func testADialogThatIsOpenAlreadyStopsTheUpload() async throws {
        let file = try NativeUploadRun.file(); defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        for target in [[], ["--window-id", "4711"], ["--url", "home.example/1"]] {
            let fake = WindowLevelFakeSafari(), count = await MainActor.run { NSPasteboard(name: NativeUploadRun.board).changeCount }
            fake.dialogs = { _ in .present(.init(message: "Leave the page?", buttons: ["OK"])) }
            let error = await UploadCommand.$fileDialog.withValue(NativeUploadRun.dialog { _ in XCTFail("no worker") }) {
                await fake.run(UploadCommand.self, ["--native", "#file", file.path] + target)
            }
            let after = await MainActor.run { NSPasteboard(name: NativeUploadRun.board).changeCount }
            XCTAssertEqual(after, count)
            guard case SafariBrowserError.javaScriptDialogBlocking("Leave the page?", ["OK"])? = error else { XCTFail("\(target): \(String(describing: error))"); continue }
        }
    }

    /// Under XCTest nothing goes to System Events, to a worker or to the clipboard of the person (#544).
    @MainActor
    func testATestReachesNothingUnlessItSaysSo() async throws {
        let dialog = UploadCommand.fileDialog
        XCTAssertNotEqual(dialog.pasteboard().name, .general)
        try await DaemonRequestContext.$appleScriptRunner.withValue({ _ in XCTFail("System Events is asked"); return "" }) { try await dialog.prepare() }
        do { try await dialog.run(.init(selector: "#f", path: "/a", fileSize: 1, modificationTimeMilliseconds: 1, clipboardChangeCount: 1, timeout: 1, nonce: "n", windowID: 1, deadlineUptime: 1)); XCTFail("a worker is started") } catch { XCTAssertTrue(error is SafariBridge.FileDialogInATest) }
    }
}
