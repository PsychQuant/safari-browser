import XCTest
@testable import SafariBrowser

/// #382: how `screenshot` hands a window to `screencapture`.
final class ScreenshotCaptureArgumentsTests: XCTestCase {
    // spectra-scenario: screenshot / Screenshot captures background window without raising / how the window is captured
    // spectra-scenario: non-interference / Background-window screenshot is fully non-interfering / no sound
    // spectra-scenario: non-interference / Screenshot is silent
    func testTheWindowIsCapturedByItsNumberAndWithoutASound() async throws {
        let path = NSTemporaryDirectory() + "sb-capture-\(UUID().uuidString).png"
        defer { try? FileManager.default.removeItem(atPath: path) }
        var calls: [[String]] = []
        try await ScreenshotCommand.runCapture(windowID: "4242", path: path) { executable, arguments in
            calls.append([executable] + arguments)
            try Data("picture".utf8).write(to: URL(fileURLWithPath: path))
        }
        XCTAssertEqual(calls, [["/usr/sbin/screencapture", "-x", "-l", "4242", path]])
    }
}
