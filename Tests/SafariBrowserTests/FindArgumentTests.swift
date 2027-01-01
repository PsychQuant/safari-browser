import ArgumentParser
import XCTest
@testable import SafariBrowser

final class FindArgumentTests: XCTestCase {
    private func run(_ args: [String], on page: FakePage) async throws {
        try await DaemonRequestContext.$current.withValue(DaemonRequestContext(probe: { _ in .clear }, environment: [:])) {
            try await DaemonRequestContext.$appleScriptRunner.withValue({ try page.respond($0) }) {
                try await FindCommand.parse(args).run()
            }
        }
    }

    // spectra-scenario: find-elements / Validate find actions locally / Invalid action on a named window
    func testInvalidActionsNeverReachSafari() async {
        for (action, message) in [("typo", "Action must be click or fill"), ("FILL", "fill action requires text argument")] {
            let page = FakePage()
            do {
                try await run(["role", "x", action, "--window", "1"], on: page)
                XCTFail("Accepted invalid action")
            } catch {
                XCTAssertTrue(error is ValidationError)
                XCTAssertEqual(SafariBrowser.message(for: error), message)
            }
            XCTAssertTrue(page.sent.isEmpty)
        }
    }

    func testExplicitEmptyValueStillClearsTheField() async throws {
        let page = FakePage()
        _ = page.evaluate("""
            var el = {value: 'before', isConnected: true, getAttribute: function(){return 'x';}, dispatchEvent: function(){}};
            var document = {querySelectorAll: function(){return [el];}};
            function Event() {}
            """)
        try await run(["role", "x", "FiLl", ""], on: page)
        XCTAssertEqual(page.evaluate("el.value"), "")
    }
}
