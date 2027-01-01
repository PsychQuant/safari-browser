import XCTest
@testable import SafariBrowser

/// #595. Neither a successful process nor an old-style place is evidence of a completed close.
final class CloseReceiptTests: XCTestCase {
    func testOnlyConfirmedTargetSucceeds() throws {
        let place = SafariBridge.TabPlace(window: 5822, tab: 2)
        for (id, slot) in [(5822, 2), (nil, 2), (5822, nil), (nil, nil)] as [(Int?, Int?)] {
            XCTAssertEqual(try SafariBridge.confirmedClose("5822,2,closed\n", windowID: id, tab: slot), place)
            XCTAssertThrowsError(try SafariBridge.confirmedClose("5822,2,open\n", windowID: id, tab: slot)) {
                XCTAssertEqual(($0 as? TabStaysOpen)?.place, place)
            }
        }
    }

    func testMalformedOrForeignReplyCannotConfirmClosure() {
        for answer in ["", "OK", "5822,2", "5822,2,front", "5822,2,unknown", "5822,2,closed,open",
                       "5822,2,open,closed", "5822,,2,closed", "5822,2,closed\n5822,2,closed",
                       "5822,2,closed,", "5822,2,CLOSED", "5822,2, closed", "4711,2,closed",
                       "5822,1,closed", "4711,2,open", "https://private.example/,2,closed"] {
            XCTAssertThrowsError(try SafariBridge.confirmedClose(answer, windowID: 5822, tab: 2), answer) {
                let error = $0 as? TabStaysOpen
                XCTAssertEqual(error?.place, .init(window: 5822, tab: 2))
                let text = error?.errorDescription ?? ""
                XCTAssertTrue(text.contains("do not repeat the close"))
                XCTAssertTrue(text.contains("dialog list --window-id 5822"))
                XCTAssertFalse(text.contains("4711") || text.contains("private.example"))
            }
        }
    }

    func testUnpinnedCoordinatesStillHaveToBeValid() {
        for reply in ["0,2,closed", "-1,2,closed", "1,0,closed", "1,-2,closed", "1,+1,closed",
                      "01,1,closed", "1,01,closed", "1,9999999999999999999999,closed"] {
            XCTAssertThrowsError(try SafariBridge.confirmedClose(reply, windowID: nil, tab: nil)) {
                XCTAssertNil(($0 as? TabStaysOpen)?.place)
            }
        }
    }

    func testConcurrentTabChangeInvalidatesEarlierPositions() {
        for (state, shifted) in [("open", false), ("changed", true)] {
            XCTAssertThrowsError(try SafariBridge.confirmedClose("5822,2,\(state)", windowID: 5822, tab: 2)) {
                XCTAssertEqual(($0 as? TabStaysOpen)?.positionsMayHaveShifted, shifted)
            }
        }
    }

    func testMissingCurrentSlotKeepsOnlyKnownWindow() {
        XCTAssertThrowsError(try SafariBridge.confirmedClose("", windowID: 5822, tab: nil)) {
            let error = $0 as? TabStaysOpen
            XCTAssertNil(error?.place)
            XCTAssertEqual(error?.windowID, 5822)
        }
    }
}
