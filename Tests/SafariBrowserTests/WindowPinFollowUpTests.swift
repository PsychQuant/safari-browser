import ArgumentParser
import Foundation
import XCTest
@testable import SafariBrowser

/// #377: follow-ups of #354 (window number resolved to its id at command start) that need no real Safari and no
/// design decision. Items 5 and 7 are in `WindowPinCommandTests`.
final class WindowPinFollowUpTests: XCTestCase {

    // MARK: item 9 — an index read that answers something other than a window number

    /// `save-image --window N` asks for the pinned window's position (its early target check). An answer that is
    /// not a positive whole number is an error of its own, not the "window closed" miss, and the image is not read.
    func testAnUnexpectedPositionAnswerIsNotReportedAsAClosedWindow() async {
        for answer in ["0", "-3", "", "missing value", "abc"] {
            let fake = PinFakeSafari()
            fake.indexAnswer = answer
            let path = FileManager.default.temporaryDirectory
                .appendingPathComponent("pin-377-\(UUID().uuidString).png").path
            let error = await fake.run(SaveImageCommand.self, [path, "--element", "img", "--window", "2"])
            guard case SafariBrowserError.appleScriptFailed(let message)? = error else {
                XCTFail("\(answer.debugDescription): expected the unexpected-answer error, got \(String(describing: error))\n\(fake.transcript)")
                continue
            }
            XCTAssertTrue(message.contains("window 2 (window id 5822 at command start)"), message)
            XCTAssertTrue(message.contains("not a window number"), message)
            XCTAssertFalse(SafariBridge.isObjectNotFound(message), "must not read as a not-found answer: \(message)")
            XCTAssertFalse(fake.scripts.contains { $0.contains("do JavaScript") }, "the image is not read:\n\(fake.transcript)")
            XCTAssertFalse(FileManager.default.fileExists(atPath: path))
        }
    }

    /// A window that is really gone (-1728) is still the pinned miss.
    func testANotFoundPositionReadIsStillThePinnedMiss() async {
        let fake = PinFakeSafari()
        fake.closeAfterScripts = (1, 5822)
        let path = FileManager.default.temporaryDirectory
            .appendingPathComponent("pin-377-\(UUID().uuidString).png").path
        let error = await fake.run(SaveImageCommand.self, [path, "--element", "img", "--window", "2"])
        guard case SafariBrowserError.documentNotFound(let pattern, _)? = error else {
            return XCTFail("expected the pinned miss, got \(String(describing: error))\n\(fake.transcript)")
        }
        XCTAssertEqual(pattern, "window 2 (window id 5822 at command start)")
    }

    func testTheUnexpectedAnswerIsQuotedOnlyWhenShortAndPlain() {
        func message(_ answer: String) -> String {
            SafariBridge.unexpectedWindowIndexMessage(windowID: 7, pinnedFrom: 2, answer: answer)
        }
        // Named as the pinned miss names the window.
        XCTAssertTrue(message("0").contains("window 2 (window id 7 at command start)"), message("0"))
        XCTAssertTrue(SafariBridge.unexpectedWindowIndexMessage(windowID: 7, pinnedFrom: nil, answer: "0")
            .contains("position of window id 7,"))
        for plain in ["0", "-3", "missing value", "abc"] {
            XCTAssertTrue(message(plain).contains("\"\(plain)\""), message(plain))
        }
        XCTAssertTrue(message("").contains("an empty answer"))
        let long = String(repeating: "x", count: 21)
        XCTAssertFalse(message(long).contains(long))
        XCTAssertTrue(message(long).contains("an answer of 21 Unicode scalars"), message(long))
        XCTAssertTrue(message("\u{2028}").contains("an answer of 1 Unicode scalar for "), message("\u{2028}"))
        // Not quoted: a line break of any kind, a quote, a backslash, a combining mark, a direction override, and
        // a short-looking answer of many scalars.
        let unsafe = ["1\nwindow id 9", "1\u{2028}window id 9", "1\u{2029}x", "1\u{85}x", "1\"window id 9",
                      "1\\x", "e\u{301}", "1\u{202E}9", "1" + String(repeating: "\u{301}", count: 5000)]
        for answer in unsafe {
            let text = message(answer)
            XCTAssertFalse(text.contains(answer), text.debugDescription)
            XCTAssertTrue(text.contains("Unicode scalar"), text.debugDescription)
            XCTAssertFalse(text.unicodeScalars.contains { !(0x20...0x7E).contains($0.value) }, text.debugDescription)
            XCTAssertEqual(text.filter { $0 == "\"" }.count, 0, text.debugDescription)
        }
    }

    // MARK: item 2 — the pinned miss looks only at the profile's windows

    /// Under `--profile Work`, a miss on a tab of window id 4711 (a Home window) lists the Work profile's tabs and
    /// never the Home window's, even when the id it is given belongs to another profile.
    func testAPinnedTabMissUnderAProfileListsNoTabOfAnotherProfile() async throws {
        let fake = PinFakeSafari()
        let error = try await fake.drive {
            try await SafariBridge.pinnedWindowMiss(windowID: 4711, tab: 5, pinnedFrom: 1, profile: "Work")
        }
        guard case .documentNotFound(_, let available) = error else {
            return XCTFail("expected a targeting miss, got \(error)")
        }
        XCTAssertFalse(available.contains { $0.contains("home.example") }, "\(available)")
        XCTAssertTrue(available.contains { $0.contains("work.example/a1") }, "\(available)")
    }

    /// The same miss on a window of the profile still lists that window's tabs, as before.
    func testAPinnedTabMissUnderAProfileStillListsItsOwnWindowsTabs() async throws {
        let fake = PinFakeSafari()
        let error = try await fake.drive {
            try await SafariBridge.pinnedWindowMiss(windowID: 5822, tab: 5, pinnedFrom: 1, profile: "Work")
        }
        guard case .documentNotFound(_, let available) = error else {
            return XCTFail("expected a targeting miss, got \(error)")
        }
        XCTAssertEqual(available, ["window 2 tab 1 (window id 5822): https://work.example/a1",
                                   "window 2 tab 2 (window id 5822): https://work.example/a2"])
    }

    // MARK: item 10 — `exec` does not run the commands that read the window id themselves

    /// `tab`, `tabs`, `open` and `close` are not step commands of `exec`, also when the step would receive the id
    /// `exec` pinned; no child process is started for them.
    func testExecRejectsTabTabsOpenAndCloseWithAPinnedSharedTarget() async {
        let pinned = ["--window-id", "5822", "--pinned-from-window", "2"]
        let steps: [(String, [String])] = [
            ("tab new", []), ("tab 3", []), ("tab", ["3"]), ("tabs", []), ("tab focus", ["x"]),
            ("open", ["https://example.com/"]), ("open", ["https://example.com/", "--new-tab"]), ("close", []),
        ]
        for (cmd, args) in steps {
            let started = LockedCounter()
            do {
                _ = try await CommandDispatch.dispatch(cmd: cmd, args: args, sharedTargetArgs: pinned) { _, _ in
                    started.increment()
                    return ""
                }
                XCTFail("\(cmd) \(args): expected unsupportedInExec")
            } catch let error as ScriptDispatchError {
                XCTAssertEqual(error.code, "unsupportedInExec", "\(cmd) \(args)")
            } catch {
                XCTFail("\(cmd) \(args): unexpected error \(error)")
            }
            XCTAssertEqual(started.value, 0, "\(cmd) \(args): no child process is started")
            XCTAssertFalse(InProcessStepDispatcher.isSupported(cmd), "\(cmd): not run in-process either")
        }
    }
}

private final class LockedCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    func increment() { lock.withLock { count += 1 } }
    var value: Int { lock.withLock { count } }
}
