import Foundation
import XCTest
@testable import SafariBrowser

/// #366: `SafariBridge.tabURLs(windowID:)` answers with an AppleScript list read in source form,
/// so a URL is one quoted string and no character in it separates entries. It used to join the
/// URLs with U+001D and split on it in Swift.
///
/// No Safari is involved: the decoder is given source form text, a fake runner answers the read,
/// and a literal list runs through the real `osascript`. Whether Safari's `URL of tab` can hold
/// U+001D at all is not measured here.
final class TabURLsSourceFormTests: XCTestCase {

    private func sourceForm(_ urls: [String]) -> String {
        "{" + urls.map(FakeEnumeration.quote).joined(separator: ", ") + "}"
    }

    func testAURLHoldingTheOldSeparatorStaysOneEntryAndLaterTabsKeepTheirPosition() throws {
        let urls = ["https://a.example/", "https://b.example/x\u{1D}https://forged.example/", "https://c.example/"]
        XCTAssertEqual(try SafariBridge.decodeTabURLs(sourceForm(urls), windowID: 101), urls)
    }

    func testEveryCharacterOfAURLStaysInItsEntry() throws {
        let urls = [
            "", "about:blank", "https://a.example/?q=\"x\"\\y", "\u{0301}https://a.example/",
            "https://a.example/\u{1D}\u{0301}", "data:text/plain,a, b\", \"c}, {\"d", "https://a.example/\n\t\u{1C}\u{1E}\u{1F}",
            "https://例え.example/😀",
        ]
        XCTAssertEqual(try SafariBridge.decodeTabURLs(sourceForm(urls), windowID: 101), urls)
    }

    func testATabWithoutAURLReadsAsEmptyAndAWindowWithoutTabsAsNoEntries() throws {
        XCTAssertEqual(try SafariBridge.decodeTabURLs(#"{"https://a.example/", missing value, "https://c.example/"}"#, windowID: 7),
                       ["https://a.example/", "", "https://c.example/"])
        XCTAssertEqual(try SafariBridge.decodeTabURLs("{}", windowID: 7), [])
    }

    func testAnAnswerTheScriptCannotProduceFailsAndTheErrorDoesNotQuoteIt() {
        let secret = "https://secret.example/?token=SECRET"
        let answers = [
            "", "\"\(secret)\"", "{\"\(secret)\", 7}", "{{\"\(secret)\"}}", "{\"\(secret)\"", "missing value",
            // What the script answered before #366, as a daemon's text runner would return it.
            "\(secret)\u{1D}https://b.example/\u{1D}",
        ]
        for answer in answers {
            XCTAssertThrowsError(try SafariBridge.decodeTabURLs(answer, windowID: 4711), answer.debugDescription) { error in
                guard case SafariBrowserError.appleScriptFailed(let message) = error else {
                    return XCTFail("expected appleScriptFailed, got \(error)")
                }
                XCTAssertTrue(message.contains("window id 4711"), message)
                XCTAssertFalse(message.contains("SECRET"), message)
                XCTAssertFalse(message.contains("secret.example"), message)
                XCTAssertFalse(SafariBridge.isObjectNotFound(message), message)
            }
        }
    }

    func testTheScriptReturnsTheListAndBuildsNoSeparatorCharacter() {
        let script = SafariBridge.tabURLsScript(windowID: 101)
        XCTAssertTrue(script.contains("set urls to URL of every tab of window id 101"), script)
        XCTAssertTrue(script.contains("return urls"), script)
        XCTAssertFalse(script.contains("character id"), script)
        XCTAssertFalse(script.contains("repeat"), script)
        // Compile only: no Safari is asked for anything.
        var error: NSDictionary?
        let ok = NSAppleScript(source: script)?.compileAndReturnError(&error) ?? false
        XCTAssertTrue(ok, "tabURLsScript does not compile: \(String(describing: error))")
    }

    /// A list of the kinds the script returns (text, `missing value`, a text holding U+001D),
    /// through the real `osascript -s s` and through the daemon's conversion.
    func testAListRunByOsascriptKeepsAGroupSeparatorInsideItsURL() throws {
        let script = #"return {"https://a.example/", missing value, "https://b.example/x" & (character id 29) & "y"}"#
        let text = try AppleScriptSourceFormRenderTests.osascriptSourceForm(script)
        XCTAssertEqual(try SafariBridge.decodeTabURLs(text, windowID: 1),
                       ["https://a.example/", "", "https://b.example/x\u{1D}y"])
        XCTAssertEqual(try AppleScriptSourceFormRenderTests.renderedSourceForm(script), text,
                       "the daemon's conversion and osascript must agree")
    }

    /// The read goes to the source form runner. The text runner here answers what the script
    /// answered before #366; a read that still went to it would fail to decode.
    func testTheReadAsksForSourceFormAndReturnsOneEntryPerTab() async throws {
        let urls = ["https://a.example/", "https://b.example/x\u{1D}y", "https://c.example/"]
        let answer = sourceForm(urls)
        let expectedScript = SafariBridge.tabURLsScript(windowID: 101)
        let old = urls.map { $0 + "\u{1D}" }.joined()
        let read: [String] = try await DaemonRequestContext.$appleScriptRunner.withValue({ _ in old }) {
            try await DaemonRequestContext.$appleScriptSourceFormRunner.withValue({ script in
                script == expectedScript ? answer : ""
            }) {
                try await SafariBridge.tabURLs(windowID: 101)
            }
        }
        XCTAssertEqual(read, urls)
    }
}
