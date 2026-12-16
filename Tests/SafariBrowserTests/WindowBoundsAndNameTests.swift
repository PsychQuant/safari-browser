import Foundation
import XCTest
@testable import SafariBrowser

/// #363: the screenshot path reads a window's bounds and name as an AppleScript list in source
/// form, so the name, which ends with the page title, is a field of its own and is never split.
/// It used to follow the bounds after a U+001F in one string that the Swift side split on.
///
/// No Safari is involved: the decoder is given source form text, a fake runner answers the read,
/// and the script's reply expression runs through the real `osascript` on literal values. Whether
/// Safari's `name of window` or the Accessibility title keeps a U+001F from a page title is not
/// measured here.
final class WindowBoundsAndNameTests: XCTestCase {

    private static let bounds = "0,25,1440,900"

    private func sourceForm(name: String) -> String {
        "{\(FakeEnumeration.quote(Self.bounds)), \(FakeEnumeration.quote(name))}"
    }

    func testANameHoldingTheOldSeparatorIsReadWhole() throws {
        let name = "Bank\u{1F}evil"
        let read = try SafariBridge.decodeWindowBoundsAndName(sourceForm(name: name), windowIndex: 2)
        XCTAssertEqual(read.bounds, Self.bounds)
        XCTAssertEqual(read.name, name)
    }

    /// The issue's case: two windows with the same bounds, titled `Bank` and `Bank<U+001F>evil`,
    /// and the screenshot is asked for the second. Split on U+001F, its name read `Bank`, which
    /// is the first window's title, so the first window was captured.
    func testANameCutAtTheOldSeparatorNoLongerPicksAnotherSameBoundsWindow() throws {
        let accessibilityTitles = ["Bank", "Bank\u{1F}evil"]
        let read = try SafariBridge.decodeWindowBoundsAndName(sourceForm(name: "Bank\u{1F}evil"), windowIndex: 2)
        XCTAssertEqual(SafariBridge.uniqueTitleMatchIndex(titles: accessibilityTitles, target: read.name), 1)
        // The control: the cut name is evidence for the other window.
        XCTAssertEqual(SafariBridge.uniqueTitleMatchIndex(titles: accessibilityTitles, target: "Bank"), 0)
    }

    func testEveryCharacterOfANameStaysInTheName() throws {
        let names = [
            "", "a, b, 1,2,3,4", "q\"uote\\slash", "\u{0301}starts with a combining mark",
            "line\nbreak\r\n\ttab", "\u{1C}\u{1D}\u{1E}\u{1F}", "個人 — 標題 😀",
            "\"}, {\"0,0,1,1\", \"other\"}",
        ]
        for name in names {
            let read = try SafariBridge.decodeWindowBoundsAndName(sourceForm(name: name), windowIndex: 1)
            XCTAssertEqual(read.bounds, Self.bounds, name.debugDescription)
            XCTAssertEqual(read.name, name, name.debugDescription)
        }
    }

    func testAMissingNameIsAnEmptyName() throws {
        let read = try SafariBridge.decodeWindowBoundsAndName(#"{"0,25,1440,900", missing value}"#, windowIndex: 1)
        XCTAssertEqual(read.bounds, Self.bounds)
        XCTAssertEqual(read.name, "")
    }

    func testAnAnswerTheScriptCannotProduceFailsAndTheErrorDoesNotQuoteIt() {
        let secret = "SECRET-TITLE"
        let answers = [
            "", "\"0,25,1440,900\"", "{}", "{\"0,25,1440,900\"}",
            "{\"0,25,1440,900\", \"\(secret)\", \"x\"}", "{25, \"\(secret)\"}", "{\"0,25,1440,900\", 7}",
            "{\"0,25,1440,900\", {\"\(secret)\"}}", "{\"0,25,1440,900\", \"\(secret)",
            // What the script answered before #363, as a daemon's text runner would return it.
            "0,25,1440,900\u{1F}\(secret)",
        ]
        for answer in answers {
            XCTAssertThrowsError(
                try SafariBridge.decodeWindowBoundsAndName(answer, windowIndex: 3), answer.debugDescription
            ) { error in
                guard case SafariBrowserError.appleScriptFailed(let message) = error else {
                    return XCTFail("expected appleScriptFailed, got \(error)")
                }
                XCTAssertTrue(message.contains("window 3"), message)
                XCTAssertFalse(message.contains(secret), message)
                XCTAssertFalse(SafariBridge.isObjectNotFound(message), message)
            }
        }
    }

    func testTheScriptAnswersWithAListAndBuildsNoSeparatorCharacter() {
        let script = SafariBridge.windowBoundsAndNameScript(windowIndex: 4)
        XCTAssertTrue(script.contains("set b to bounds of window 4"), script)
        XCTAssertTrue(script.contains("set n to name of window 4"), script)
        XCTAssertTrue(script.contains(SafariBridge.windowBoundsAndNameReply), script)
        XCTAssertTrue(SafariBridge.windowBoundsAndNameReply.hasPrefix("return {"), script)
        XCTAssertFalse(script.contains("character id"), script)
        // Compile only: no Safari is asked for anything.
        var error: NSDictionary?
        let ok = NSAppleScript(source: script)?.compileAndReturnError(&error) ?? false
        XCTAssertTrue(ok, "windowBoundsAndNameScript does not compile: \(String(describing: error))")
    }

    /// The reply expression on literal bounds and a literal name, through the real `osascript -s s`
    /// and through the daemon's conversion: both give text the decoder reads the whole name from.
    func testTheReplyRunByOsascriptKeepsAUnitSeparatorInsideTheName() throws {
        let script = """
            set b to {0, 25, 1440, 900}
            set n to "Bank" & (character id 31) & "evil, \\"1,2\\""
            \(SafariBridge.windowBoundsAndNameReply)
            """
        let text = try AppleScriptSourceFormRenderTests.osascriptSourceForm(script)
        let read = try SafariBridge.decodeWindowBoundsAndName(text, windowIndex: 1)
        XCTAssertEqual(read.bounds, Self.bounds)
        XCTAssertEqual(read.name, "Bank\u{1F}evil, \"1,2\"")
        XCTAssertEqual(try AppleScriptSourceFormRenderTests.renderedSourceForm(script), text,
                       "the daemon's conversion and osascript must agree")
    }

    /// The read goes to the source form runner. The text runner here answers what the script
    /// answered before #363; a read that still went to it would fail to decode.
    func testTheReadAsksForSourceFormAndReturnsTheWholeName() async throws {
        let name = "個人 — Bank\u{1F}evil"
        let answer = sourceForm(name: name)
        let expectedScript = SafariBridge.windowBoundsAndNameScript(windowIndex: 2)
        let old = Self.bounds + "\u{1F}" + name
        let read: (bounds: String, name: String) = try await DaemonRequestContext.$appleScriptRunner.withValue({ _ in old }) {
            try await DaemonRequestContext.$appleScriptSourceFormRunner.withValue({ script in
                script == expectedScript ? answer : ""
            }) {
                try await SafariBridge.readWindowBoundsAndName(windowIndex: 2)
            }
        }
        XCTAssertEqual(read.bounds, Self.bounds)
        XCTAssertEqual(read.name, name)
    }

    /// Not a proof of behaviour: `getWindowIDViaAX` needs Accessibility permission, which a test
    /// run does not have, so this pins that it reads the window through `readWindowBoundsAndName`
    /// and no longer splits on U+001F.
    func testTheScreenshotWindowMatchUsesTheSourceFormRead() throws {
        let bridge = try String(
            contentsOf: URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
                .appendingPathComponent("Sources/SafariBrowser/SafariBridge.swift"),
            encoding: .utf8)
        guard let start = bridge.range(of: "private static func getWindowIDViaAX("),
              let end = bridge.range(of: "private static func getFrontWindowIDViaAX()", range: start.upperBound..<bridge.endIndex)
        else { return XCTFail("getWindowIDViaAX not found") }
        let body = String(bridge[start.upperBound..<end.lowerBound])
        // #353: the window is named by its id or its position; `readCaptureGeometry` reads either through
        // `windowBoundsAndNameScript` in source form (its own tests run it against a fake Safari).
        XCTAssertTrue(body.contains("try await readCaptureGeometry("), "the read is gone")
        XCTAssertFalse(body.contains(#"separatedBy: "\u{1F}""#), "the name is split on U+001F again")
        XCTAssertFalse(body.contains("character id 31"), "the script joins with U+001F again")
    }
}
