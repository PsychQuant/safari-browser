import ArgumentParser
import Foundation
import XCTest
@testable import SafariBrowser

/// #353: `screenshot` reads the window it resolved by its id, and `open` reveals an existing tab by the id of
/// its window, in one script that checks the tab first.
///
/// Neither test reaches Accessibility, `screencapture` or the running Safari: the capture tests stop at the
/// AppleScript read that precedes the Accessibility match, and the Space of each window is injected.
final class WindowLevelCaptureAndFocusTests: XCTestCase {

    private typealias Fake = WindowLevelFakeSafari

    // MARK: screenshot

    /// What `ScreenshotCommand.run()` does with its target before Accessibility is involved: pin, resolve, and
    /// read the geometry.
    private func geometry(_ flags: [String], fake: Fake) async throws -> (bounds: String, name: String) {
        let command = try ScreenshotCommand.parse(flags + ["/tmp/out.png"])
        return try await fake.drive {
            guard let capture = try await command.resolveCapture().capture else {
                throw ValidationError("no explicit target")
            }
            return try await SafariBridge.readCaptureGeometry(
                window: capture.window, missTarget: capture.missTarget, profile: capture.profile)
        }
    }

    // spec-example: screenshot / geometry read by window id
    func testGeometryReadByWindowID() async throws {
        // --window 2: one script reads bounds and title of window id 5822; nothing raises or switches.
        let pinned = Fake()
        let raw = try await geometry(["--window", "2"], fake: pinned)
        XCTAssertEqual(raw.bounds, "0,25,1200,900")
        XCTAssertEqual(raw.name, "Tab 1")
        let reads = pinned.scripts.filter { $0.contains("bounds of") }
        XCTAssertEqual(reads.count, 1, pinned.transcript)
        XCTAssertTrue(reads[0].contains("set b to bounds of window id 5822"), reads[0])
        XCTAssertTrue(reads[0].contains("set n to name of window id 5822"), reads[0])
        XCTAssertTrue(reads[0].contains(SafariBridge.windowBoundsAndNameReply), "the answer is a list, read in source form")
        XCTAssertFalse(reads[0].contains("character id"), "no separator character joins the bounds and the name")
        XCTAssertEqual(pinned.scripts.last, reads[0], "the read is the last script before Accessibility")
        XCTAssertFalse(pinned.scripts(afterFirst: Fake.isAnchor).contains(where: Fake.namesAPosition), pinned.transcript)
        for forbidden in ["set index", "activate", "set current tab"] {
            XCTAssertFalse(pinned.scripts.contains { $0.contains(forbidden) }, "\(forbidden):\n\(pinned.transcript)")
        }
        XCTAssertEqual(pinned.actions, [])

        // The current tab found by its URL: the same window id.
        let byURL = Fake()
        _ = try await geometry(["--url", "work.example/a1"], fake: byURL)
        XCTAssertTrue(byURL.scripts.last?.contains("bounds of window id 5822") == true, byURL.transcript)
        XCTAssertFalse(byURL.scripts(afterFirst: Fake.isEnumeration).contains(where: Fake.namesAPosition), byURL.transcript)

        // A background tab: refused before any geometry is read.
        let background = Fake()
        do {
            _ = try await geometry(["--url", "work.example/a2"], fake: background)
            XCTFail("a background tab cannot be captured")
        } catch SafariBrowserError.backgroundTabNotCapturable {
            XCTAssertEqual(background.scripts.count, 1, background.transcript)
            XCTAssertFalse(background.scripts.contains { $0.contains("bounds of") })
        }

        // The pinned window closes after the id was read: the miss names `--window 2`, and nothing is read
        // from the window now in position 2.
        let closing = Fake()
        closing.after(script: 2) { $0.removeAll { $0.id == 5822 } }
        do {
            _ = try await geometry(["--window", "2"], fake: closing)
            XCTFail("the window is gone")
        } catch SafariBrowserError.documentNotFound(let pattern, _) {
            XCTAssertEqual(pattern, "window 2 (window id 5822 at command start)")
            XCTAssertFalse(closing.scripts.contains { $0.contains("bounds of window 2") || $0.contains("window id 6933") }, closing.transcript)
        }
    }

    /// `run()` reads the page (`--full`) through the options `resolveCapture()` returns, so they must be the
    /// pinned ones: `--window 2` has become the window's id.
    /// The read by window id asks for source form (#363): the text runner here answers what the script
    /// answered before, bounds + U+001F + name, and a read that went to it would not decode.
    func testTheGeometryByWindowIDIsReadInSourceForm() async throws {
        let name = "Work — Bank\u{1F}evil"
        let expected = SafariBridge.windowBoundsAndNameScript(windowReference: "window id 5822")
        let read = try await DaemonRequestContext.$appleScriptRunner.withValue({ _ in "0,25,1200,900\u{1F}" + name }) {
            try await DaemonRequestContext.$appleScriptSourceFormRunner.withValue({ script in
                script == expected ? "{\"0,25,1200,900\", \"Work — Bank\u{1F}evil\"}" : ""
            }) {
                try await SafariBridge.readCaptureGeometry(window: .id(5822), missTarget: .windowID(5822), profile: nil)
            }
        }
        XCTAssertEqual(read.bounds, "0,25,1200,900")
        XCTAssertEqual(read.name, name, "the whole name, U+001F included")
    }

    /// The window read is a step of a window-level command: under --profile its miss on a typed window id
    /// lists that profile's windows, as the command's other steps do.
    func testTheGeometryReadWordsItsMissForTheProfile() async throws {
        let fake = Fake()
        let command = try ScreenshotCommand.parse(["--window-id", "5822", "--profile", "Work", "/tmp/out.png"])
        let resolved = try await fake.drive { try await command.resolveCapture() }
        let capture = try XCTUnwrap(resolved.capture)
        try await change(fake) { $0.removeAll { $0.id == 5822 } }
        do {
            _ = try await fake.drive {
                try await SafariBridge.readCaptureGeometry(window: capture.window, missTarget: capture.missTarget, profile: capture.profile)
            }
            XCTFail("the window closed")
        } catch SafariBrowserError.documentNotFound(let pattern, let entries) {
            XCTAssertEqual(pattern, "window id 5822 (profile: \"Work\")")
            XCTAssertEqual(entries, ["window id 6933: https://work.example/b1"])
        }
    }

    func testResolveCaptureReturnsThePinnedOptions() async throws {
        let fake = Fake()
        let command = try ScreenshotCommand.parse(["--window", "2", "/tmp/out.png"])
        let resolved = try await fake.drive { try await command.resolveCapture() }
        XCTAssertNil(resolved.target.window)
        XCTAssertEqual(resolved.target.windowID, 5822)
        XCTAssertEqual(resolved.capture?.window, .id(5822))
        XCTAssertTrue(fake.scripts.first.map(Fake.isAnchor) == true, fake.transcript)
    }

    /// A session a test can pass `requireAvailable()` with.
    private static let session = GUISession(readDictionary: { ["CGSSessionScreenIsLocked": false] })

    /// Runs `ScreenshotCommand.captureWindow`, the function `run()` starts with, with `received` standing in
    /// for Accessibility: it records the window the capture resolver is handed.
    private func captureWindow(_ flags: [String], fake: Fake) async throws
        -> (received: [SafariBridge.ActingWindow?], capture: ScreenshotCommand.CaptureTarget?, options: TargetOptions) {
        let command = try ScreenshotCommand.parse(flags + ["/tmp/out.png"])
        var received: [SafariBridge.ActingWindow?] = []
        let result = try await fake.drive {
            try await command.captureWindow(session: Self.session, resolve: { window in
                received.append(window)
                return (cgID: "77", axWindow: nil)
            })
        }
        XCTAssertEqual(result.cgID, "77")
        return (received, result.capture, result.target)
    }

    /// `run()` cannot be driven in a test (Screen Recording, Accessibility), but the function it starts with
    /// can: the window the resolution found is the window the capture resolver is handed.
    func testTheCaptureResolverIsHandedTheResolvedWindow() async throws {
        let pinned = try await captureWindow(["--window", "2"], fake: Fake())
        XCTAssertEqual(pinned.received, [.id(5822)])
        let byURL = try await captureWindow(["--url", "work.example/a1"], fake: Fake())
        XCTAssertEqual(byURL.received, [.id(5822)])
        let scoped = try await captureWindow(["--profile", "Work"], fake: Fake())
        XCTAssertEqual(scoped.received, [.id(5822)], "--profile alone is a target: the profile's first window")
        let plain = try await captureWindow([], fake: Fake())
        XCTAssertEqual(plain.received, [nil])
        XCTAssertNil(plain.capture)

        // A locked or absent session stops before anything is resolved by Accessibility.
        let command = try ScreenshotCommand.parse(["--window", "2", "/tmp/out.png"])
        var asked = false
        do {
            _ = try await Fake().drive {
                try await command.captureWindow(session: GUISession(readDictionary: { nil }), resolve: { _ in
                    asked = true
                    return (cgID: "77", axWindow: nil)
                })
            }
            XCTFail("no GUI session")
        } catch {
            XCTAssertFalse(asked)
        }
    }

    /// Changes the fake's windows now: the change is applied after one more script, which is sent here.
    private func change(_ fake: Fake, _ body: @escaping (inout [Fake.Window]) -> Void) async throws {
        fake.after(script: fake.scripts.count + 1, body)
        _ = try await fake.drive { try await SafariBridge.runAppleScript("tell application \"Safari\"\nend tell") }
    }

    // spec-example: screenshot / page steps by window id
    func testPageStepsByWindowID() async throws {
        // --window 2: the page steps run in window id 5822, whatever is in position 2 by then.
        let pinnedFake = Fake()
        let pinned = try await captureWindow(["--window", "2"], fake: pinnedFake)
        let pinnedPage = try await pinnedFake.drive { try await ScreenshotCommand.pageTarget(capture: pinned.capture, options: pinned.options) }
        XCTAssertEqual(pinnedPage, .windowID(5822, tabInWindow: nil, pinnedFrom: 2))
        XCTAssertEqual(SafariBridge.resolveDocumentReference(pinnedPage), "document of window id 5822")
        try await change(pinnedFake) { windows in windows.insert(windows.removeLast(), at: 0) }
        XCTAssertEqual(pinnedFake.windows.map(\.id), [6933, 4711, 5822], "window id 5822 is window 3 by then")
        let sent = pinnedFake.scripts.count
        _ = try await pinnedFake.drive {
            try await ScreenshotCommand.runPageJS("window.scrollTo(0,0)", docTarget: pinnedPage, capture: pinned.capture)
        }
        let steps = Array(pinnedFake.scripts[sent...])
        XCTAssertFalse(steps.isEmpty)
        XCTAssertFalse(steps.contains(where: Fake.namesAPosition), steps.joined(separator: "\n---\n"))
        XCTAssertFalse(steps.contains(where: Fake.isEnumeration), "the options are not resolved a second time")
        XCTAssertTrue(steps.contains { $0.contains("do JavaScript") && $0.contains("document of window id 5822") })

        // The current tab found by its URL: that tab of window id 5822, only while it is still current.
        let byURLFake = Fake()
        let byURL = try await captureWindow(["--url", "work.example/a1"], fake: byURLFake)
        let page = try await byURLFake.drive { try await ScreenshotCommand.pageTarget(capture: byURL.capture, options: byURL.options) }
        XCTAssertEqual(page, .anchoredCurrentTab(windowID: 5822, tabInWindow: 1, profile: nil))
        let before = byURLFake.scripts.count
        _ = try await byURLFake.drive { try await ScreenshotCommand.runPageJS("1", docTarget: page, capture: byURL.capture) }
        let anchored = Array(byURLFake.scripts[before...])
        XCTAssertEqual(anchored.count, 1, anchored.joined(separator: "\n---\n"))
        // The three checks, in this order, then the step: there, current, URL check.
        assertOrder([
            "set _w to window id 5822",
            "if (count of tabs of _w) < 1 then error \"SB_TAB_GONE\" number 9003",
            "if (index of current tab of _w) is not 1 then error",
            "set _t to tab 1 of _w",
            "(URL of _t) is not equal to \"https://work.example/a1\"",
            "do JavaScript",
        ], in: anchored[0])
        XCTAssertFalse(anchored.contains(where: Fake.isEnumeration), "the windows are not enumerated a second time")

        // Another tab of that window becomes current, or another tab now matches the flag: the step fails;
        // it does not run in whichever tab a second resolution would find.
        let switched = Fake()
        let switchedCapture = try await captureWindow(["--url", "work.example/a1"], fake: switched)
        let switchedPage = try await switched.drive {
            try await ScreenshotCommand.pageTarget(capture: switchedCapture.capture, options: switchedCapture.options)
        }
        try await change(switched) { windows in
            windows[1].current = 2
            windows[2].tabs = ["https://work.example/a1"]
        }
        do {
            _ = try await switched.drive {
                try await ScreenshotCommand.runPageJS("1", docTarget: switchedPage, capture: switchedCapture.capture)
            }
            XCTFail("tab 1 of window id 5822 is no longer current")
        } catch SafariBrowserError.anchoredTargetChanged(let target) {
            XCTAssertTrue(target.contains("tab 1 of window id 5822"), target)
            XCTAssertFalse(switched.scripts.contains { $0.contains("window id 6933") && $0.contains("do JavaScript") }, switched.transcript)
        }

        // --first-match with a URL several tabs match: the window is resolved once, with the flag, and the page
        // steps run in that tab without resolving the URL again (a second resolution without the flag would
        // fail as ambiguous after the capture, #233 item 1).
        let ambiguousFake = Fake()
        let ambiguous = try await captureWindow(["--url", "work.example", "--first-match"], fake: ambiguousFake)
        XCTAssertEqual(ambiguous.received, [.id(5822)])
        let ambiguousPage = try await ambiguousFake.drive {
            try await ScreenshotCommand.pageTarget(capture: ambiguous.capture, options: ambiguous.options)
        }
        XCTAssertEqual(ambiguousPage, .anchoredCurrentTab(windowID: 5822, tabInWindow: 1, profile: nil))
        let enumerations = ambiguousFake.scripts.filter(Fake.isEnumeration).count
        _ = try await ambiguousFake.drive {
            try await ScreenshotCommand.runPageJS("1", docTarget: ambiguousPage, capture: ambiguous.capture)
        }
        XCTAssertEqual(ambiguousFake.scripts.filter(Fake.isEnumeration).count, enumerations, "no second resolution")
        // The chosen tab is closed and the next matching tab takes its position and is current. It satisfies
        // --url as well, so only a comparison with the URL the resolution read tells the two apart.
        try await change(ambiguousFake) { $0[1].tabs.removeFirst() }
        XCTAssertEqual(ambiguousFake.window(id: 5822)?.tabs, ["https://work.example/a2"])
        do {
            _ = try await ambiguousFake.drive {
                try await ScreenshotCommand.runPageJS("1", docTarget: ambiguousPage, capture: ambiguous.capture)
            }
            XCTFail("the step ran in another tab that matches the same flag")
        } catch SafariBrowserError.anchoredTargetChanged(let target) {
            XCTAssertTrue(target.contains("tab 1 of window id 5822"), target)
        }

        // The window closes: a miss on what was typed.
        let closing = Fake()
        let closingCapture = try await captureWindow(["--window", "2"], fake: closing)
        let closingPage = try await closing.drive {
            try await ScreenshotCommand.pageTarget(capture: closingCapture.capture, options: closingCapture.options)
        }
        try await change(closing) { $0.removeAll { $0.id == 5822 } }
        do {
            _ = try await closing.drive {
                try await ScreenshotCommand.runPageJS("1", docTarget: closingPage, capture: closingCapture.capture)
            }
            XCTFail("the window is gone")
        } catch SafariBrowserError.documentNotFound(let pattern, _) {
            XCTAssertEqual(pattern, "window 2 (window id 5822 at command start)")
        }

        // The same under --profile: the miss lists that profile's tabs with their window ids, as the command's
        // other steps do, not the one note a step without the profile gives.
        let scopedClosing = Fake()
        let scopedCapture = try await captureWindow(["--window", "1", "--profile", "Work"], fake: scopedClosing)
        XCTAssertEqual(scopedCapture.received, [.id(5822)])
        let scopedPage = try await scopedClosing.drive {
            try await ScreenshotCommand.pageTarget(capture: scopedCapture.capture, options: scopedCapture.options)
        }
        try await change(scopedClosing) { $0.removeAll { $0.id == 5822 } }
        do {
            _ = try await scopedClosing.drive {
                try await ScreenshotCommand.runPageJS("1", docTarget: scopedPage, capture: scopedCapture.capture)
            }
            XCTFail("the window is gone")
        } catch SafariBrowserError.documentNotFound(let pattern, let entries) {
            XCTAssertEqual(pattern, "window 1 (window id 5822 at command start)")
            XCTAssertEqual(entries.count, 1, "\(entries)")
            XCTAssertTrue(entries.first?.hasSuffix("(window id 6933): https://work.example/b1") == true, "\(entries)")
        }

        // A tab target whose window closes: the same document-not-found error, worded for the target that
        // was resolved, not "the tab is no longer current".
        let urlClosing = Fake()
        let urlClosingCapture = try await captureWindow(["--url", "work.example/a1"], fake: urlClosing)
        let urlClosingPage = try await urlClosing.drive {
            try await ScreenshotCommand.pageTarget(capture: urlClosingCapture.capture, options: urlClosingCapture.options)
        }
        try await change(urlClosing) { $0.removeAll { $0.id == 5822 } }
        do {
            _ = try await urlClosing.drive {
                try await ScreenshotCommand.runPageJS("1", docTarget: urlClosingPage, capture: urlClosingCapture.capture)
            }
            XCTFail("the window is gone")
        } catch SafariBrowserError.documentNotFound(let pattern, let entries) {
            XCTAssertTrue(pattern.hasPrefix("window id 5822 tab 1 (matched: "), pattern)
            XCTAssertFalse(pattern.contains("current tab"), "a closed window is not \"no longer the current tab\": \(pattern)")
            XCTAssertFalse(entries.contains { $0.contains("work.example/a1") }, "\(entries)")
        }
        // …and whose tab is gone from a window that is still open.
        let tabClosing = Fake()
        let tabClosingCapture = try await captureWindow(["--url", "work.example/b1"], fake: tabClosing)
        let tabClosingPage = try await tabClosing.drive {
            try await ScreenshotCommand.pageTarget(capture: tabClosingCapture.capture, options: tabClosingCapture.options)
        }
        XCTAssertEqual(tabClosingPage, .anchoredCurrentTab(windowID: 6933, tabInWindow: 1, profile: nil))
        try await change(tabClosing) { $0[2].tabs = [] }
        do {
            _ = try await tabClosing.drive {
                try await ScreenshotCommand.runPageJS("1", docTarget: tabClosingPage, capture: tabClosingCapture.capture)
            }
            XCTFail("the tab is gone")
        } catch SafariBrowserError.documentNotFound(let pattern, _) {
            XCTAssertTrue(pattern.hasPrefix("window id 6933 tab 1"), pattern)
        }

        // The tab is closed and its right neighbour takes position 1 and is current: by position and
        // current-tab the neighbour is the tab. The URL check tells them apart, and the step does not run.
        let neighbour = Fake()
        let neighbourCapture = try await captureWindow(["--url", "work.example/a1"], fake: neighbour)
        let neighbourPage = try await neighbour.drive {
            try await ScreenshotCommand.pageTarget(capture: neighbourCapture.capture, options: neighbourCapture.options)
        }
        try await change(neighbour) { $0[1].tabs.removeFirst() }
        XCTAssertEqual(neighbour.window(id: 5822)?.tabs, ["https://work.example/a2"])
        XCTAssertEqual(neighbour.window(id: 5822)?.current, 1)
        let beforeNeighbourStep = neighbour.scripts.count
        do {
            _ = try await neighbour.drive {
                try await ScreenshotCommand.runPageJS("window.scrollTo(0,0)", docTarget: neighbourPage, capture: neighbourCapture.capture)
            }
            XCTFail("the step ran in the tab that took the closed tab's position")
        } catch SafariBrowserError.anchoredTargetChanged(let target) {
            XCTAssertTrue(target.contains("tab 1 of window id 5822"), target)
            XCTAssertTrue(target.contains("does not show the URL the target was found at"), target)
            XCTAssertEqual(neighbour.scripts.count, beforeNeighbourStep + 1, "one script, and no second resolution")
        }

        // A tab named by its position, in a window that has no tab left: document-not-found for that tab.
        let emptied = Fake()
        let emptiedCapture = try await captureWindow(["--window-id", "5822", "--tab-in-window", "1"], fake: emptied)
        let emptiedPage = try await emptied.drive {
            try await ScreenshotCommand.pageTarget(capture: emptiedCapture.capture, options: emptiedCapture.options)
        }
        XCTAssertEqual(emptiedPage, .anchoredCurrentTab(windowID: 5822, tabInWindow: 1, profile: nil))
        XCTAssertEqual(emptiedCapture.capture?.pageChecks, SafariBridge.AnchoredStepChecks(urlGuard: nil))
        try await change(emptied) { $0[1].tabs = [] }
        do {
            _ = try await emptied.drive {
                try await ScreenshotCommand.runPageJS("1", docTarget: emptiedPage, capture: emptiedCapture.capture)
            }
            XCTFail("the window has no tab")
        } catch SafariBrowserError.documentNotFound(let pattern, _) {
            XCTAssertEqual(pattern, "window id 5822 tab 1")
        }

        // --profile alone: the profile's first window is resolved and captured, and the steps run in it.
        let scopedFake = Fake()
        let scoped = try await captureWindow(["--profile", "Work"], fake: scopedFake)
        XCTAssertEqual(scoped.received, [.id(5822)])
        let scopedDoc = try await scopedFake.drive { try await ScreenshotCommand.pageTarget(capture: scoped.capture, options: scoped.options) }
        XCTAssertEqual(SafariBridge.resolveDocumentReference(scopedDoc), "document of window id 5822")

        // --url-exact: a target like --url; the steps run in that tab after the three checks.
        // ...and --first-match is covered above: the next matching tab does not receive the step.
        let exactFake = Fake()
        let exact = try await captureWindow(["--url-exact", "https://work.example/a1"], fake: exactFake)
        XCTAssertEqual(exact.received, [.id(5822)])
        let exactPage = try await exactFake.drive { try await ScreenshotCommand.pageTarget(capture: exact.capture, options: exact.options) }
        XCTAssertEqual(exactPage, .anchoredCurrentTab(windowID: 5822, tabInWindow: 1, profile: nil))
        let beforeExact = exactFake.scripts.count
        _ = try await exactFake.drive { try await ScreenshotCommand.runPageJS("1", docTarget: exactPage, capture: exact.capture) }
        assertOrder(["(count of tabs of _w) < 1", "(index of current tab of _w) is not 1",
                     "(URL of _t) is not equal to \"https://work.example/a1\"", "do JavaScript"],
                    in: exactFake.scripts[beforeExact])

        // The scroll position cannot be restored (the tab stopped being current after the capture): one line
        // on stderr, and no error.
        let restoring = Fake()
        let restoringCapture = try await captureWindow(["--url", "work.example/a1"], fake: restoring)
        let restoringPage = try await restoring.drive {
            try await ScreenshotCommand.pageTarget(capture: restoringCapture.capture, options: restoringCapture.options)
        }
        var restoreWarnings: [String] = []
        try await restoring.drive {
            await ScreenshotCommand.restoreScroll(
                x: 0, y: 120, docTarget: restoringPage, capture: restoringCapture.capture, warn: { restoreWarnings.append($0) })
        }
        XCTAssertEqual(restoreWarnings, [], "restored: nothing to say")
        XCTAssertTrue(restoring.scripts.last?.contains("window.scrollTo(0,120)") == true, restoring.transcript)
        try await change(restoring) { $0[1].current = 2 }
        try await restoring.drive {
            await ScreenshotCommand.restoreScroll(
                x: 0, y: 120, docTarget: restoringPage, capture: restoringCapture.capture, warn: { restoreWarnings.append($0) })
        }
        XCTAssertEqual(restoreWarnings.count, 1, "\(restoreWarnings)")
        XCTAssertTrue(restoreWarnings.first?.contains("scroll position was not restored") == true, "\(restoreWarnings)")
        XCTAssertTrue(restoreWarnings.first?.contains("check that the capture shows the page you meant") == true, "\(restoreWarnings)")

        // By position (no flag, or a window number whose id could not be read): the options, as before.
        let plainFake = Fake()
        let plain = try await captureWindow([], fake: plainFake)
        let plainPage = try await plainFake.drive { try await ScreenshotCommand.pageTarget(capture: plain.capture, options: plain.options) }
        XCTAssertEqual(plainPage, .frontWindow)
        let unreadFake = Fake()
        unreadFake.anchorDoesNotAnswer = true
        let unread = try await captureWindow(["--window", "2"], fake: unreadFake)
        XCTAssertEqual(unread.received, [.position(2)])
        XCTAssertNil(unread.capture?.pageTarget)
        let unreadPage = try await unreadFake.drive { try await ScreenshotCommand.pageTarget(capture: unread.capture, options: unread.options) }
        XCTAssertEqual(unreadPage, .windowIndex(2))
    }

    /// `screenshot` never makes a tab current and never raises a window, whatever the target: what it sends
    /// before Accessibility is involved changes nothing in Safari.
    func testScreenshotChangesNothingInSafari() async throws {
        for flags in [["--window", "2"], ["--url", "work.example/a1"], ["--window-id", "5822"],
                      ["--window-id", "5822", "--tab-in-window", "1"], ["--document", "4"]] {
            let fake = Fake()
            let capture = try await captureWindow(flags, fake: fake)
            let window = try XCTUnwrap(capture.capture?.window, "\(flags)")
            let missTarget = try XCTUnwrap(capture.capture?.missTarget)
            _ = try await fake.drive {
                try await SafariBridge.readCaptureGeometry(window: window, missTarget: missTarget, profile: capture.capture?.profile)
            }
            XCTAssertEqual(fake.actions, [], "\(flags)")
            for forbidden in ["set current tab", "set index", "activate"] {
                XCTAssertFalse(fake.scripts.contains { $0.contains(forbidden) }, "\(flags): \(forbidden)\n\(fake.transcript)")
            }
        }
    }

    /// A shape check, not a proof: `run()` starts from `captureWindow()` and never reads the unpinned
    /// `self.target`, and its page steps take their document from `pageTarget(capture:options:)`.
    func testRunStartsFromTheResolvedCapture() throws {
        let source = try String(contentsOfFile: "Sources/SafariBrowser/Commands/ScreenshotCommand.swift", encoding: .utf8)
        let start = try XCTUnwrap(source.range(of: "    func run() async throws {"))
        let end = try XCTUnwrap(source.range(of: "\n    }\n", range: start.upperBound..<source.endIndex))
        let body = String(source[start.lowerBound..<end.upperBound])
        XCTAssertTrue(body.contains("let (target, capture, windowID, axWindow) = try await captureWindow()"),
                      "run() must take its window from captureWindow()")
        XCTAssertFalse(body.contains("self.target"), "run() must not read the unpinned options")
        XCTAssertFalse(body.contains("resolveWindowForCapture("), "run() must not find the window a second way")
        XCTAssertTrue(body.contains("let docTarget = try await Self.pageTarget(capture: capture, options: target)"))
        // Every JavaScript page step goes through `runPageJS` / `restoreScroll` / the checked bounds read, the
        // functions the tests above run: `run()` and the crop helpers send no JavaScript of their own.
        XCTAssertFalse(body.contains("SafariBridge.doJavaScript("), "run() must send its page steps through runPageJS")
        XCTAssertEqual(source.components(separatedBy: "SafariBridge.doJavaScript(").count - 1, 1,
                       "the one doJavaScript call of this file is inside runPageJS")
        XCTAssertTrue(source.contains("let result = try await Self.readElementBounds(\n                selector: selector, elementIndex: elementIndex, docTarget: docTarget, capture: capture)"),
                      "the element crop reads the bounds through readElementBounds, the function the tests run")
        XCTAssertEqual(source.components(separatedBy: "getElementBoundsInViewport(").count - 1, 1,
                       "the one bounds read of this file is inside readElementBounds")
        XCTAssertFalse(body.contains("target.resolveProfileScoped()"), "the page steps must not resolve the options again")
        XCTAssertFalse(source.contains("target: try await target.resolve"), "no page step resolves the options inline")
    }

    func testAnUnpinnedWindowNumberKeepsTheTwoPositionalReads() async throws {
        let fake = Fake()
        fake.anchorDoesNotAnswer = true
        _ = try await geometry(["--window", "2"], fake: fake)
        XCTAssertEqual(fake.diagnostics.count, 1, "\(fake.diagnostics)")
        XCTAssertEqual(fake.scripts.suffix(2).map { $0.contains("window 2") }, [true, true], fake.transcript)
        XCTAssertEqual(fake.scripts.suffix(2).first, SafariBridge.windowExistenceValidationScript(windowIndex: 2))
        XCTAssertTrue(fake.scripts.last?.contains("set b to bounds of window 2") == true, fake.transcript)
    }

    func testNoTargetingFlagResolvesNoCaptureTarget() async throws {
        let fake = Fake()
        let command = try ScreenshotCommand.parse(["/tmp/out.png"])
        let resolved = try await fake.drive { try await command.resolveCapture() }
        XCTAssertNil(resolved.capture)
        XCTAssertEqual(fake.scripts, [])
    }

    /// One page step of `screenshot --full <flags>` after `change` was applied to the windows the capture
    /// resolved in. Returns the error the step ended with and the scripts the step sent.
    private func pageStepOutcome(
        _ flags: [String], after change: @escaping (inout [Fake.Window]) -> Void
    ) async throws -> (error: Error?, scripts: [String]) {
        let fake = Fake()
        let capture = try await captureWindow(flags, fake: fake)
        let page = try await fake.drive { try await ScreenshotCommand.pageTarget(capture: capture.capture, options: capture.options) }
        try await self.change(fake, change)
        let sent = fake.scripts.count
        do {
            _ = try await fake.drive { try await ScreenshotCommand.runPageJS("1", docTarget: page, capture: capture.capture) }
            return (nil, Array(fake.scripts[sent...]))
        } catch {
            return (error, Array(fake.scripts[sent...]))
        }
    }

    // spec-example: document-targeting / checks of a step in a named tab
    func testChecksOfAStepInANamedTab() async throws {
        func assertChanged(_ outcome: (error: Error?, scripts: [String]), _ label: String, file: StaticString = #filePath, line: UInt = #line) {
            guard case SafariBrowserError.anchoredTargetChanged(let target)? = outcome.error else {
                return XCTFail("\(label): expected the error that names the tab, got \(String(describing: outcome.error))", file: file, line: line)
            }
            XCTAssertTrue(target.contains("tab 1 of window id 5822"), target, file: file, line: line)
            XCTAssertTrue(target.contains("is not the window's current tab, or does not show the URL the target was found at"), target, file: file, line: line)
            XCTAssertEqual(outcome.scripts.count, 1, "\(label): one script, no second resolution", file: file, line: line)
            XCTAssertFalse(outcome.scripts.contains(where: Fake.isEnumeration), label, file: file, line: line)
        }
        let byURL = ["--url", "work.example/a1"]

        // Nothing changed: the step runs in tab 1 of window id 5822.
        let unchanged = try await pageStepOutcome(byURL) { _ in }
        XCTAssertNil(unchanged.error)
        XCTAssertTrue(unchanged.scripts.first?.contains("in tab 1 of _w") == true, "\(unchanged.scripts)")

        // Tab 1 was closed; a2 is now tab 1 and current.
        assertChanged(try await pageStepOutcome(byURL) { $0[1].tabs.removeFirst() }, "the neighbour took the position")
        // Tab 2 became current.
        assertChanged(try await pageStepOutcome(byURL) { $0[1].current = 2 }, "another tab is current")
        // Tab 1 navigated away.
        assertChanged(try await pageStepOutcome(byURL) { $0[1].tabs[0] = "https://other.example/" }, "the tab navigated")
        // --first-match: the next tab that satisfies the same flag takes the position. Its URL is not the URL
        // the resolution read.
        assertChanged(try await pageStepOutcome(["--url", "work.example", "--first-match"]) { $0[1].tabs.removeFirst() },
                      "a neighbour that satisfies the same flag")
        // --url-regex: a URL the pattern still matches is not the URL the resolution read.
        assertChanged(try await pageStepOutcome(["--url-regex", "a1$"]) { $0[1].tabs[0] = "https://work.example/x/a1" },
                      "the regex still matches, the URL differs")

        // A tab named by its position has no URL check: with two tabs left the step runs at position 1.
        let positional = try await pageStepOutcome(["--window-id", "4711", "--tab-in-window", "1"]) { $0[0].tabs.removeFirst() }
        XCTAssertNil(positional.error, "\(String(describing: positional.error))")
        XCTAssertFalse(positional.scripts.first?.contains("URL of _t") == true, "\(positional.scripts)")
        XCTAssertTrue(positional.scripts.first?.contains("(count of tabs of _w) < 1") == true, "\(positional.scripts)")

        // The window has no tab left: document-not-found for the tab.
        let emptied = try await pageStepOutcome(["--window-id", "6933", "--tab-in-window", "1"]) { $0[2].tabs = [] }
        guard case SafariBrowserError.documentNotFound(let emptiedPattern, _)? = emptied.error else {
            return XCTFail("expected documentNotFound, got \(String(describing: emptied.error))")
        }
        XCTAssertEqual(emptiedPattern, "window id 6933 tab 1")

        // A tab to the left of the named tab closes. The named tab is still open, current and at its URL, one
        // position lower; a position is all the command has (#188), so the step does not run. When the named
        // tab was the last one, position 2 is gone: a miss. Otherwise position 2 holds another tab, and the
        // error says that a tab closed or moved to the left changes the position.
        var second = Fake.threeWindows
        second[1].current = 2
        let lastFake = Fake(windows: second)
        let last = try await captureWindow(["--url", "work.example/a2"], fake: lastFake)
        let lastPage = try await lastFake.drive { try await ScreenshotCommand.pageTarget(capture: last.capture, options: last.options) }
        XCTAssertEqual(lastPage, .anchoredCurrentTab(windowID: 5822, tabInWindow: 2, profile: nil))
        try await self.change(lastFake) { $0[1].tabs.removeFirst(); $0[1].current = 1 }
        do {
            _ = try await lastFake.drive { try await ScreenshotCommand.runPageJS("1", docTarget: lastPage, capture: last.capture) }
            XCTFail("position 2 is gone")
        } catch SafariBrowserError.documentNotFound(let pattern, _) {
            XCTAssertTrue(pattern.hasPrefix("window id 5822 tab 2"), pattern)
        }
        var middle = Fake.threeWindows
        middle[0].current = 2
        let middleFake = Fake(windows: middle)
        let mid = try await captureWindow(["--url", "home.example/2"], fake: middleFake)
        let midPage = try await middleFake.drive { try await ScreenshotCommand.pageTarget(capture: mid.capture, options: mid.options) }
        try await self.change(middleFake) { $0[0].tabs.removeFirst(); $0[0].current = 1 }
        do {
            _ = try await middleFake.drive { try await ScreenshotCommand.runPageJS("1", docTarget: midPage, capture: mid.capture) }
            XCTFail("position 2 now holds another tab")
        } catch SafariBrowserError.anchoredTargetChanged(let target) {
            XCTAssertTrue(target.contains("a tab closed or moved to its left also changes its position"), target)
        }

        // The order of the checks: with one tab left, position 2 is neither there nor current, and the answer
        // is document-not-found. The read of a native upload makes the same checks.
        let shrinking = Fake()
        shrinking.after(script: 2) { $0[1].tabs.removeLast(); $0[1].current = 1 }
        let upload = try UploadCommand.parse(["--native", "input[type=file]", "/tmp/window-level-fixture.txt",
                                              "--window-id", "5822", "--tab-in-window", "2"])
        do {
            _ = try await shrinking.drive { try await upload.nativeUploadPlan(expandedPath: "/tmp/window-level-fixture.txt", notice: { _ in }) }
            XCTFail("tab 2 is gone")
        } catch SafariBrowserError.documentNotFound(let pattern, _) {
            XCTAssertEqual(pattern, "window id 5822 tab 2", shrinking.transcript)
            XCTAssertFalse(shrinking.scripts.contains { $0.contains("do JavaScript") }, "the file input is not clicked")
        }
        // What the third check compares with: the URL the resolution read, for every URL flag; nothing for a
        // tab named by its position; and a refusal when a URL match carries no URL to compare with.
        let found = SafariBridge.ResolvedWindowTarget(
            windowIndex: 2, tabIndexInWindow: nil, windowID: 5822, anchorTabIndex: 1, matchedURL: "https://work.example/a1")
        for matcher in [SafariBridge.UrlMatcher.contains("work.example"), .exact("https://work.example/a1"), .endsWith("/a1")] {
            XCTAssertEqual(SafariBridge.stepChecks(for: found, named: .urlMatch(matcher)).urlGuard,
                           SafariBridge.exactURLGuardClause("https://work.example/a1"), "\(matcher)")
        }
        XCTAssertNil(SafariBridge.stepChecks(for: found, named: .windowID(5822, tabInWindow: 1)).urlGuard)
        let unread = SafariBridge.ResolvedWindowTarget(windowIndex: 2, tabIndexInWindow: nil, windowID: 5822, anchorTabIndex: 1)
        let refusal = try XCTUnwrap(SafariBridge.stepChecks(for: unread, named: .urlMatch(.contains("work.example"))).urlGuard)
        XCTAssertEqual(refusal, "error \"SB_TARGET_CHANGED\" number 9001", "no URL to compare with: the step is refused, not run unchecked")

        // The statements themselves: gone before current, the URL check last; and without checks, only the
        // one `js` makes (#180).
        XCTAssertEqual(SafariBridge.anchoredStepStatements(windowID: 5822, tab: 2, checks: nil).count, 1)
        let three = SafariBridge.anchoredStepStatements(
            windowID: 5822, tab: 2, checks: .init(urlGuard: SafariBridge.urlGuardClause(for: .contains("a2")))).joined(separator: "\n")
        assertOrder(["(count of tabs of _w) < 2 then error \"SB_TAB_GONE\" number 9003",
                     "(index of current tab of _w) is not 2 then error \"SB_TARGET_CHANGED",
                     "set _t to tab 2 of _w", "(URL of _t) does not contain \"a2\""], in: three)
    }

    /// The element-bounds read of `--element` is a page step too: it carries the capture's checks.
    func testTheElementBoundsReadMakesTheChecksOfTheCapture() async throws {
        let fake = Fake()
        let capture = try await captureWindow(["--url", "work.example/a1"], fake: fake)
        let page = try await fake.drive { try await ScreenshotCommand.pageTarget(capture: capture.capture, options: capture.options) }
        let sent = fake.scripts.count
        // The fake's JavaScript answer is not the JSON this read parses; only the script it sent matters here.
        _ = try? await fake.drive {
            try await ScreenshotCommand.readElementBounds(selector: "#x", elementIndex: nil, docTarget: page, capture: capture.capture)
        }
        let script = try XCTUnwrap(fake.scripts.dropFirst(sent).first, fake.transcript)
        XCTAssertTrue(script.contains("(count of tabs of _w) < 1"), script)
        XCTAssertTrue(script.contains("(URL of _t) is not equal to \"https://work.example/a1\""), script)
        // …and the read stops like any other step when the neighbour took the tab's position.
        try await change(fake) { $0[1].tabs.removeFirst() }
        do {
            _ = try await fake.drive {
                try await ScreenshotCommand.readElementBounds(selector: "#x", elementIndex: nil, docTarget: page, capture: capture.capture)
            }
            XCTFail("the read ran in the neighbour")
        } catch SafariBrowserError.anchoredTargetChanged {}
        // A window target: the read runs in the document of that window, not in the front window.
        let windowFake = Fake()
        let byWindow = try await captureWindow(["--window", "2"], fake: windowFake)
        let windowPage = try await windowFake.drive { try await ScreenshotCommand.pageTarget(capture: byWindow.capture, options: byWindow.options) }
        let before = windowFake.scripts.count
        _ = try? await windowFake.drive {
            try await ScreenshotCommand.readElementBounds(selector: "#x", elementIndex: nil, docTarget: windowPage, capture: byWindow.capture)
        }
        XCTAssertTrue(windowFake.scripts.dropFirst(before).first?.contains("in document of window id 5822") == true, windowFake.transcript)
    }

    // spec-example: document-targeting / every targeting flag is a target
    func testEveryTargetingFlagIsATarget() async throws {
        /// What `screenshot <flags>` does before Accessibility: the window it reads, or the error.
        func outcome(_ flags: [String]) async -> (window: SafariBridge.ActingWindow?, error: Error?, fake: Fake) {
            let fake = Fake()
            do {
                let result = try await captureWindow(flags, fake: fake)
                if let capture = result.capture {
                    _ = try await fake.drive {
                        try await SafariBridge.readCaptureGeometry(
                            window: capture.window, missTarget: capture.missTarget, profile: capture.profile)
                    }
                }
                return (result.received.first ?? nil, nil, fake)
            } catch {
                return (nil, error, fake)
            }
        }
        func assertNothingCaptured(_ fake: Fake, _ label: String) {
            XCTAssertFalse(fake.scripts.contains { $0.contains("bounds of") }, "\(label): no window is read for a capture\n\(fake.transcript)")
        }

        let scoped = await outcome(["--profile", "Work"])
        XCTAssertEqual(scoped.window, .id(5822))
        XCTAssertTrue(scoped.fake.scripts.last?.contains("set b to bounds of window id 5822") == true, scoped.fake.transcript)

        let noProfile = await outcome(["--profile", "Wrok"])
        guard case SafariBrowserError.documentNotFound? = noProfile.error else {
            return XCTFail("a profile with no window is a miss, got \(String(describing: noProfile.error))")
        }
        assertNothingCaptured(noProfile.fake, "--profile Wrok")

        let exact = await outcome(["--url-exact", "https://work.example/a1"])
        XCTAssertEqual(exact.window, .id(5822))
        XCTAssertTrue(exact.fake.scripts.last?.contains("set b to bounds of window id 5822") == true, exact.fake.transcript)

        let noMatch = await outcome(["--url-exact", "https://nowhere.example/"])
        guard case SafariBrowserError.documentNotFound? = noMatch.error else {
            return XCTFail("no match is a miss, got \(String(describing: noMatch.error))")
        }
        assertNothingCaptured(noMatch.fake, "--url-exact with no match")

        let suffix = await outcome(["--url-endswith", "/1"])
        XCTAssertEqual(suffix.window, .id(4711))

        let several = await outcome(["--url-regex", "work\\.example"])
        guard case SafariBrowserError.ambiguousWindowMatch? = several.error else {
            return XCTFail("three matches are ambiguous, got \(String(describing: several.error))")
        }
        assertNothingCaptured(several.fake, "--url-regex with three matches")

        let background = await outcome(["--url-exact", "https://work.example/a2"])
        guard case SafariBrowserError.backgroundTabNotCapturable? = background.error else {
            return XCTFail("a background tab is refused, got \(String(describing: background.error))")
        }
        assertNothingCaptured(background.fake, "a background tab")

        let plain = await outcome([])
        XCTAssertNil(plain.window)
        XCTAssertNil(plain.error)
        XCTAssertEqual(plain.fake.scripts, [], "no flag: nothing is resolved")
    }

    // MARK: open: reveal an existing tab

    private static let sameSpace = SafariBridge.SpaceProbe(current: { 1 }, ofWindow: { _ in 1 })
    /// Window 3 is on another Space.
    private static let window3Elsewhere = SafariBridge.SpaceProbe(current: { 1 }, ofWindow: { $0 == 3 ? 2 : 1 })

    private struct Reveal {
        let error: Error?
        let warnings: [String]
        /// The scripts sent after the enumeration that found the tab.
        let scripts: [String]
    }

    /// Runs `OpenCommand.revealExisting`, the first step of `open <url>`: the enumeration, the match, and the
    /// hand-over of the window id the enumeration read to the reveal.
    private func reveal(_ url: String, fake: Fake, spaces: SafariBridge.SpaceProbe) async -> Reveal {
        var warnings: [String] = []
        var failure: Error?
        do {
            let found = try await fake.drive {
                try await OpenCommand.revealExisting(url: url, warn: { warnings.append($0) }, spaces: spaces)
            }
            XCTAssertTrue(found, "a tab shows \(url)")
        } catch {
            failure = error
        }
        return Reveal(error: failure, warnings: warnings, scripts: fake.scripts(afterFirst: Fake.isEnumeration))
    }

    func testNoExistingTabIsNotARevealAndSendsNothingMore() async throws {
        let fake = Fake()
        var warnings: [String] = []
        let found = try await fake.drive {
            try await OpenCommand.revealExisting(url: "https://nowhere.example/", warn: { warnings.append($0) }, spaces: Self.sameSpace)
        }
        XCTAssertFalse(found)
        XCTAssertEqual(fake.scripts.count, 1, fake.transcript)
        XCTAssertTrue(fake.scripts.first.map(Fake.isEnumeration) == true)
        XCTAssertEqual(warnings, [])
        XCTAssertEqual(fake.actions, [])
    }

    private func assertOrder(_ needles: [String], in text: String, file: StaticString = #filePath, line: UInt = #line) {
        var cursor = text.startIndex
        for needle in needles {
            guard let range = text.range(of: needle, range: cursor..<text.endIndex) else {
                return XCTFail("missing, or out of order: \(needle)\n\(text)", file: file, line: line)
            }
            cursor = range.upperBound
        }
    }

    // spec-example: human-emulation / focus-existing by window id
    func testFocusExistingByWindowID() async {
        // Layer 1: the front tab of the front window.
        let front = Fake()
        let layer1 = await reveal("https://home.example/1", fake: front, spaces: Self.sameSpace)
        XCTAssertNil(layer1.error)
        XCTAssertEqual(layer1.scripts, [])

        // Layer 2: a background tab of the front window. One script; no raise.
        let sameWindow = Fake()
        let layer2 = await reveal("https://home.example/3", fake: sameWindow, spaces: Self.sameSpace)
        XCTAssertNil(layer2.error)
        XCTAssertEqual(layer2.scripts.count, 1, sameWindow.transcript)
        assertOrder(["set _t to tab 3 of window id 4711", "is not equal to \"https://home.example/3\"", "SB_TARGET_CHANGED",
                     "set current tab of window id 4711 to _t"], in: layer2.scripts.first ?? "")
        XCTAssertFalse(layer2.scripts.contains { $0.contains("set index") || $0.contains("activate") }, sameWindow.transcript)
        XCTAssertEqual(layer2.warnings, [])

        // Layer 3: a background tab of another window on this Space. One script: check, switch, raise, activate.
        let otherWindow = Fake()
        let layer3 = await reveal("https://work.example/a2", fake: otherWindow, spaces: Self.sameSpace)
        XCTAssertNil(layer3.error)
        XCTAssertEqual(layer3.scripts.count, 1, otherWindow.transcript)
        assertOrder(["set _t to tab 2 of window id 5822", "SB_TARGET_CHANGED", "set current tab of window id 5822 to _t",
                     "set index of window id 5822 to 1", "activate"], in: layer3.scripts.first ?? "")
        XCTAssertFalse(layer3.scripts.contains(where: Fake.namesAPosition), otherWindow.transcript)
        XCTAssertEqual(layer3.warnings.count, 1)

        // Layer 3, the tab is already current in its window: no tab switch.
        let currentElsewhere = Fake()
        let layer3Current = await reveal("https://work.example/b1", fake: currentElsewhere, spaces: Self.sameSpace)
        XCTAssertNil(layer3Current.error)
        XCTAssertEqual(layer3Current.scripts.count, 1, currentElsewhere.transcript)
        assertOrder(["set _t to tab 1 of window id 6933", "SB_TARGET_CHANGED", "set index of window id 6933 to 1", "activate"],
                    in: layer3Current.scripts.first ?? "")
        XCTAssertEqual(currentElsewhere.actions, [.raised(windowID: 6933), .activated], "tab 1 is current: no tab is made current")

        // Layer 4: the window is on another Space. It is not named at all; a new tab opens here.
        let elsewhere = Fake()
        let layer4 = await reveal("https://work.example/b1", fake: elsewhere, spaces: Self.window3Elsewhere)
        XCTAssertNil(layer4.error)
        XCTAssertFalse(layer4.scripts.isEmpty, "a new tab is opened")
        XCTAssertFalse(layer4.scripts.contains { $0.contains("window id 6933") }, elsewhere.transcript)
        XCTAssertEqual(layer4.warnings.count, 1)

        // The tab moved before it was revealed: nothing changes, and no new tab is opened instead.
        let moved = Fake()
        moved.after(script: 1) { $0[1].tabs[1] = "https://other.example/" }
        let stopped = await reveal("https://work.example/a2", fake: moved, spaces: Self.sameSpace)
        guard case SafariBrowserError.targetChangedBeforeActing(_, let stage)? = stopped.error else {
            return XCTFail("expected targetChangedBeforeActing, got \(String(describing: stopped.error))\n\(moved.transcript)")
        }
        XCTAssertEqual(stage, .beforeAnyAction)
        XCTAssertEqual(stopped.scripts.count, 1, moved.transcript)
        XCTAssertFalse(stopped.scripts.contains { $0.contains("make new") }, moved.transcript)
        XCTAssertEqual(moved.actions, [])
        XCTAssertEqual(stopped.warnings, [], "nothing was raised, so nothing says a window was raised")
    }

    // spec-example: non-interference / gradient actions by window id
    func testGradientActionsByWindowID() async {
        func outcome(_ url: String, spaces: SafariBridge.SpaceProbe, prepare: (Fake) -> Void = { _ in })
            async -> (actions: [Fake.Action], warnings: [String], error: Error?, scripts: [String]) {
            let fake = Fake()
            prepare(fake)
            let result = await reveal(url, fake: fake, spaces: spaces)
            return (fake.actions, result.warnings, result.error, result.scripts)
        }
        let layer1 = await outcome("https://home.example/1", spaces: Self.sameSpace)
        XCTAssertEqual(layer1.actions, [])
        XCTAssertEqual(layer1.warnings, [])

        let layer2 = await outcome("https://home.example/3", spaces: Self.sameSpace)
        XCTAssertEqual(layer2.actions, [.madeCurrent(windowID: 4711, tab: 3)])
        XCTAssertEqual(layer2.warnings, [], "a tab switch inside the front window is silent")

        let layer3 = await outcome("https://work.example/a2", spaces: Self.sameSpace)
        XCTAssertEqual(layer3.actions, [.madeCurrent(windowID: 5822, tab: 2), .raised(windowID: 5822), .activated])
        XCTAssertEqual(layer3.warnings.count, 1)
        XCTAssertTrue(layer3.warnings.first?.hasPrefix("warning:") == true, "\(layer3.warnings)")

        let layer4 = await outcome("https://work.example/b1", spaces: Self.window3Elsewhere)
        XCTAssertFalse(layer4.actions.contains { if case .raised = $0 { return true }; if case .madeCurrent = $0 { return true }; return false },
                       "\(layer4.actions)")
        XCTAssertEqual(layer4.warnings.count, 1)
        XCTAssertTrue(layer4.warnings.first?.hasPrefix("note:") == true, "\(layer4.warnings)")
        XCTAssertFalse(layer4.scripts.isEmpty, "a new tab opens in the front window")

        let moved = await outcome("https://work.example/a2", spaces: Self.sameSpace) {
            $0.after(script: 1) { $0[1].tabs[1] = "https://other.example/" }
        }
        XCTAssertEqual(moved.actions, [], "no tab is made current and no window is raised")
        XCTAssertEqual(moved.warnings, [], "the warning that a window was raised follows the raise")
        guard case SafariBrowserError.targetChangedBeforeActing? = moved.error else {
            return XCTFail("expected targetChangedBeforeActing, got \(String(describing: moved.error))")
        }
    }

    func testAWindowThatClosedBeforeItWasRevealedIsAMissNotANewTab() async {
        let fake = Fake()
        fake.after(script: 1) { $0.removeAll { $0.id == 5822 } }
        let result = await reveal("https://work.example/a2", fake: fake, spaces: Self.sameSpace)
        guard case SafariBrowserError.documentNotFound? = result.error else {
            return XCTFail("expected documentNotFound, got \(String(describing: result.error))\n\(fake.transcript)")
        }
        XCTAssertEqual(fake.actions, [])
        XCTAssertFalse(fake.scripts.contains { $0.contains("make new") }, fake.transcript)
        XCTAssertEqual(result.warnings, [])
    }

    /// The tab closed (its window is still open) before it was revealed: a miss, not Safari's "invalid index".
    func testATabThatClosedBeforeItWasRevealedIsAMiss() async {
        let fake = Fake()
        fake.after(script: 1) { $0[1].tabs.removeLast() }
        let result = await reveal("https://work.example/a2", fake: fake, spaces: Self.sameSpace)
        guard case SafariBrowserError.documentNotFound? = result.error else {
            return XCTFail("expected documentNotFound, got \(String(describing: result.error))\n\(fake.transcript)")
        }
        XCTAssertEqual(fake.actions, [])
        XCTAssertEqual(result.warnings, [])
    }

    func testAMatchWithoutAWindowIDFallsBackToThePosition() async throws {
        // The match carries the id the enumeration read…
        let windows = try SafariBridge.decodeWindowEnumeration(FakeEnumeration.sourceForm(Fake.threeWindows.map {
            .titledTabs(id: $0.id, profile: nil, urls: $0.tabs, currentTab: $0.current)
        }))
        XCTAssertEqual(SafariBridge.findExactMatch(url: "https://work.example/a2", in: windows)?.windowID, 5822)
        // …and without one (a record that carries no id; `open` cannot produce this from a live enumeration),
        // the reveal is the same one script by position: the checks, the switch, then the raise, because after
        // the raise `window 2` is another window.
        let fake = Fake()
        try await fake.drive {
            try await SafariBridge.focusExistingTab(
                window: 2, tabInWindow: 2, isCurrent: false, url: "https://work.example/a2",
                windowID: nil, warnWriter: { _ in }, spaces: Self.sameSpace)
        }
        XCTAssertEqual(fake.scripts.count, 1, fake.transcript)
        assertOrder(["if (count of tabs of window 2) < 2 then error \"SB_TAB_GONE\" number 9003",
                     "set _t to tab 2 of window 2", "is not equal to \"https://work.example/a2\"", "SB_TARGET_CHANGED",
                     "set current tab of window 2 to _t", "set index of window 2 to 1", "activate"],
                    in: fake.scripts.first ?? "")
        XCTAssertFalse(fake.scripts.contains { $0.contains("window id") }, fake.transcript)
        XCTAssertEqual(fake.actions, [.madeCurrent(windowID: 5822, tab: 2), .raised(windowID: 5822), .activated])

        // The checks are not lost with the id: a tab that shows another URL is left alone.
        var otherURL = Fake.threeWindows
        otherURL[1].tabs[1] = "https://other.example/"
        let moved = Fake(windows: otherURL)
        var warnings: [String] = []
        do {
            try await moved.drive {
                try await SafariBridge.focusExistingTab(
                    window: 2, tabInWindow: 2, isCurrent: false, url: "https://work.example/a2",
                    windowID: nil, warnWriter: { warnings.append($0) }, spaces: Self.sameSpace)
            }
            XCTFail("the tab in that position shows another URL")
        } catch SafariBrowserError.targetChangedBeforeActing {
            XCTAssertEqual(moved.actions, [])
            XCTAssertEqual(warnings, [])
        }
        // A window id of zero or less is no id.
        let zero = Fake()
        try await zero.drive {
            try await SafariBridge.focusExistingTab(
                window: 2, tabInWindow: 2, isCurrent: false, url: "https://work.example/a2",
                windowID: 0, warnWriter: { _ in }, spaces: Self.sameSpace)
        }
        XCTAssertFalse(zero.scripts.contains { $0.contains("window id") }, zero.transcript)
    }
}
