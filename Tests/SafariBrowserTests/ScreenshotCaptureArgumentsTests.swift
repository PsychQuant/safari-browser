import XCTest
@testable import SafariBrowser

/// #382: how `screenshot` hands a window to `screencapture`.
final class ScreenshotCaptureArgumentsTests: XCTestCase {
    // spectra-scenario: screenshot / Screenshot captures background window without raising / how the window is captured
    // spectra-scenario: non-interference / Background-window screenshot is fully non-interfering / no sound
    func testTheWindowIsCapturedByItsNumberAndWithoutASound() {
        XCTAssertEqual(ScreenshotCommand.captureArguments(windowID: "4242", path: "/tmp/plaud.png"), ["-x", "-l", "4242", "/tmp/plaud.png"])
    }
}
