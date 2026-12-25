import CoreGraphics
import XCTest
@testable import SafariBrowser

/// #473: the call that `open` asked for the Space of a window answers nothing on macOS 27, and no test said so, because
/// they all hand the Spaces to the policy.
final class WindowSpacesTests: XCTestCase {
    /// Any window that can be seen has a Space, whichever program it belongs to. Nothing is changed, and no window is made.
    // spectra-scenario: human-emulation / The Space of a window is read / a window on the screen
    func testTheMacNamesTheSpaceOfAWindowThatIsOnTheScreen() throws {
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        let ids = windows.filter { $0[kCGWindowLayer as String] as? Int == 0 }.compactMap { ($0[kCGWindowNumber as String] as? NSNumber)?.uint32Value }
        guard !ids.isEmpty else { throw XCTSkip("no window is on the screen of this Mac") }
        // A window can be closed between the list and the question, so one answer is enough.
        XCTAssertTrue(ids.contains { WindowSpaces.of($0) != nil }, "none of \(ids.count) windows has a Space")
        XCTAssertNotNil(WindowSpaces.shown())
        // What `open` asks when no test says something else.
        XCTAssertTrue(ids.contains { SafariBridge.windowSpaces(1, Int($0)) != nil })
        XCTAssertNotNil(SafariBridge.shownSpaces())
        XCTAssertNil(WindowSpaces.of(CGWindowID.max), "no window has this number")
    }

    // spectra-scenario: human-emulation / The Space of a window is read / two displays
    func testEachDisplayShowsASpaceOfItsOwn() {
        func display(_ space: Any?) -> [String: Any] { ["Spaces": [["id64": 1], ["id64": 2]], "Current Space": space.map { ["id64": $0] } ?? [:]] }
        XCTAssertEqual(WindowSpaces.shown(on: [display(1)]), [1])
        XCTAssertEqual(WindowSpaces.shown(on: [display(1), display(5)]), [1, 5])
        XCTAssertNil(WindowSpaces.shown(on: []))
        // A display that is not known could be the one with the window.
        XCTAssertNil(WindowSpaces.shown(on: [display(1), display(nil)]))
        XCTAssertNil(WindowSpaces.shown(on: [display("x")]))
    }
}
