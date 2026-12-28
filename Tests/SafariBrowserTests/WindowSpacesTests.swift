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

    /// With 1 and 4 a window on the screen has a Space all the same, and one that no display shows has none. No test can make
    /// such a window, so a stand-in for the call keeps what it was asked: the kinds and the windows.
    // spectra-scenario: human-emulation / The Space of a window is read / a window on the screen
    func testTheSpacesThatNoDisplayShowsAreAskedForToo() {
        XCTAssertEqual(WindowSpaces.of(42) { _, kinds, windows in
            Unmanaged.passRetained((kinds == 7 && windows as NSArray == [42] ? [5, 9] : []) as CFArray)
        }, [5, 9])
        XCTAssertNil(WindowSpaces.of(43) { _, _, _ in Unmanaged.passRetained([] as CFArray) }, "none is named")
        XCTAssertNil(WindowSpaces.of(43) { _, _, _ in nil }); XCTAssertNil(WindowSpaces.of(43, read: nil), "a macOS without the call")
    }

    // spectra-scenario: human-emulation / The Space of a window is read / which window is asked for
    func testAWindowWithAnIdIsNotLookedForAtItsPosition() {
        for (id, known, expected, asked) in [(42, [7], [7], []), (42, nil, nil, []), (-1, [7], nil, []), (nil, [7], [9], [2])] as [(Int?, Set<UInt64>?, Set<UInt64>?, [Int])] {
            var positions: [Int] = []
            let spaces = SafariBridge.spaces(ofWindow: id, at: 2, byID: { $0 == 42 ? known : nil }, byPosition: { positions.append($0); return [9] })
            XCTAssertEqual(spaces, expected, "\(String(describing: id)) \(String(describing: known))"); XCTAssertEqual(positions, asked, "\(String(describing: id))")
        }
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
