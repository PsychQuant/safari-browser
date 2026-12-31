import Foundation
import XCTest
@testable import SafariBrowser

/// The first Safari block of the worker's script, run by `osascript` with what it asks Safari replaced by fixed answers.
/// Nothing in Safari is raised or activated before every check has passed.
final class NativeUploadTargetGuardScriptTests: XCTestCase {
    private func opening(tab: Int?) throws -> String {
        let source = NativeUploadScript.make(selector: "#file", path: "/tmp/owned.txt", fileSize: 1,
            modificationTimeMilliseconds: 1, clipboardChangeCount: 1, timeout: 10,
            nonce: "fixture", windowID: 42, tabIndex: tab, deadlineUptime: 999999999,
            targetCheckRequired: true)
        let begin = try XCTUnwrap(source.range(of: "set uploadEndTime to "))
        let end = try XCTUnwrap(source.range(of: "try\n    my waitForUploadFront()", range: begin.upperBound..<source.endIndex))
        return String(source[begin.lowerBound..<end.lowerBound])
    }

    // spectra-scenario: file-upload / The page changes before the file dialog opens / nothing is raised
    // spectra-scenario: file-upload / The window or the tab is gone before the file dialog opens
    func testEveryCheckComesBeforeTheWindowIsRaised() async throws {
        for (tab, exists, tabs, current, allowed, expected) in [
            (2, true, 3, 2, true, "0:1:1"), (nil, true, 3, 1, true, "0:1:1"),
            (2, false, 3, 2, true, "9002:0:0"), (nil, false, 3, 2, true, "9002:0:0"),
            (2, true, 1, 1, true, "9003:0:0"), (2, true, 3, 1, true, "9001:0:0"),
            (2, true, 3, 2, false, "9001:0:0"),
        ] as [(Int?, Bool, Int, Int, Bool, String)] {
            var main = try opening(tab: tab)
            main = main.replacingOccurrences(of: "tell application \"Safari\"", with: "tell me")
                .replacingOccurrences(of: "(exists window id 42)", with: "windowExists")
                .replacingOccurrences(of: "(count of tabs of window id 42)", with: "tabCount")
                .replacingOccurrences(of: "set uploadTabIndex to index of current tab of window id uploadWindowID", with: "set uploadTabIndex to currentTab")
                .replacingOccurrences(of: "set uploadPageURL to URL of current tab of window id uploadWindowID", with: "set uploadPageURL to \"https://b.example/other\"")
                .replacingOccurrences(of: "set index of window id uploadWindowID to 1", with: "set raises to raises + 1")
                .replacingOccurrences(of: "    activate", with: "    set activations to activations + 1")
            let guardBody = NativeUploadScript.requestedTargetGuardScript()
                .replacingOccurrences(of: "current application's SBNativeUploadBridge's targetMatchesWindow:uploadWindowID urlString:uploadPageURL", with: "requestMatches")
            for text in [main, guardBody] {
                XCTAssertFalse(text.contains("tell application") || text.contains("current application") || text.contains("window id"), text)
            }
            let isolated = """
            property raises : 0
            property activations : 0
            property windowExists : \(exists)
            property tabCount : \(tabs)
            property currentTab : \(current)
            property requestMatches : \(allowed)
            property uploadWindowID : 0
            property uploadPageURL : ""
            property failure : 0
            on checkUploadDeadline()
            end checkUploadDeadline
            on checkUploadClipboard()
            end checkUploadClipboard
            on verifyUploadNativeTarget()
            end verifyUploadNativeTarget
            on verifyUploadRequestedTarget()
                \(guardBody)
            end verifyUploadRequestedTarget
            try
                \(main)
            on error number failureNumber
                set failure to failureNumber
            end try
            return (failure as text) & ":" & raises & ":" & activations
            """
            let result = try await SafariBridge.runShell("/usr/bin/osascript", ["-e", isolated], timeout: 5)
            XCTAssertEqual(result, expected, "tab \(String(describing: tab)) exists \(exists) tabs \(tabs) current \(current) allowed \(allowed)")
        }
    }
}
