import XCTest
@testable import SafariBrowser

/// When `screenshot --full` leaves out the 300 ms after the scroll to the top (screenshot,
/// "Take full page screenshot").
final class CaptureReadinessTests: XCTestCase {
    private static let settledPage = """
        var scrollX=0, scrollY=0, document = {readyState:'complete', fonts:{status:'loaded'},
            getAnimations:function(){return []}, images:[{complete:true}]};
        function scrollTo(){__count()}
        """

    // spectra-scenario: screenshot / The wait after the scroll to the top / a settled page at the top
    func testASettledPageAtTheTopIsNotScrolled() {
        let page = FakePage()
        _ = page.evaluate(Self.settledPage)
        XCTAssertEqual(page.evaluate(ScreenshotCommand.scrollForCapture), "ready")
        XCTAssertEqual(page.executions, 0)
    }

    // spectra-scenario: screenshot / The wait after the scroll to the top / any other page
    /// Each change alone makes the step scroll and ask for the wait.
    func testAnyOtherPageIsScrolledAndWaitedFor() {
        for change in ["scrollX=4", "scrollY=4",
                       "document.readyState='interactive'",
                       "document.fonts.status='loading'", "document.fonts=undefined",
                       "document.images=[{complete:true},{complete:false}]",
                       "document.getAnimations=function(){return [{}]}",
                       "document.getAnimations=undefined"] {
            let page = FakePage()
            _ = page.evaluate(Self.settledPage)
            _ = page.evaluate(change)
            XCTAssertEqual(page.evaluate(ScreenshotCommand.scrollForCapture), "wait", change)
            XCTAssertEqual(page.executions, 1, change)
        }
    }

    // spectra-scenario: screenshot / The wait after the scroll to the top / where the page was before
    func testTheWaitIsLeftOutOnlyForAPageThatWasAtTheTopBefore() {
        XCTAssertFalse(ScreenshotCommand.waitsAfterScroll(state: "ready", x: 0, y: 0))
        XCTAssertTrue(ScreenshotCommand.waitsAfterScroll(state: "ready", x: 0, y: 4))
        XCTAssertTrue(ScreenshotCommand.waitsAfterScroll(state: "ready", x: 4, y: 0))
        XCTAssertTrue(ScreenshotCommand.waitsAfterScroll(state: "ready", x: nil, y: nil))
        XCTAssertTrue(ScreenshotCommand.waitsAfterScroll(state: "wait", x: 0, y: 0))
        XCTAssertTrue(ScreenshotCommand.waitsAfterScroll(state: "", x: 0, y: 0))
    }
}
