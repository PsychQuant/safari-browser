import XCTest
@testable import SafariBrowser

/// What stands in a password field is not printed: a snapshot ends up in a transcript or a log, and Safari fills such a field
/// in by itself (#560).
final class SnapshotPasswordTests: XCTestCase {
    private func page() -> FakePage {
        let page = FakePage()
        _ = page.evaluate("""
            function field(type, value, more) {
              return Object.assign({ nodeType: 1, tagName: 'INPUT', type: type, value: value, id: '', placeholder: '', textContent: '', href: '',
                classList: [], childNodes: [], offsetParent: {}, matches: function() { return true; }, checkValidity: function() { return true; },
                getAttribute: function() { return null; }, getBoundingClientRect: function() { return { width: 9, height: 9 }; } }, more || {});
            }
            var fields = [field('text', 'plain'), field('email', 'me@a.example'), field('', '', { tagName: 'A', href: 'https://w1.example/a' }), field('password', 'hunter2'), field('password', ''), field('password', 'hunter2', { placeholder: 'Password' })];
            var body = { nodeType: 1, tagName: 'BODY', childNodes: fields, querySelectorAll: function() { return fields; }, getAttribute: function() { return null; } };
            var document = { body: body, title: 'T', readyState: 'complete', visibilityState: 'visible', URL: 'https://w1.example/53' };
            var location = { href: 'https://w1.example/53' };
            function getComputedStyle() { return { display: 'block', visibility: 'visible', position: 'static' }; }
            """)
        return page
    }

    // spectra-scenario: snapshot / A password field that is filled in / each form of the output
    func testThePasswordIsInNoFormOfTheOutput() async throws {
        for args in [[], ["--compact"], ["--json"], ["--page"], ["--page", "--json"]] {
            let page = page(), out = JSCommandRoundTripTests.FDCapture(STDOUT_FILENO)
            out.start()
            do {
                try await DaemonRequestContext.$current.withValue(DaemonRequestContext(probe: { _ in .clear }, environment: [:])) {
                    try await DaemonRequestContext.$appleScriptRunner.withValue({ try page.respond($0) }) { try await SnapshotCommand.parse(args).run() }
                }
            } catch { _ = out.stop(); throw error }
            let said = out.stop()
            XCTAssertFalse(said.contains("hunter2"), "\(args): \(said)")
            XCTAssertEqual(said.components(separatedBy: "@e").count - 1, 6, "\(args): \(said)")
            // A link without a text is known by its address; `--page` does not print one.
            XCTAssertEqual(said.replacingOccurrences(of: "\\/", with: "/").components(separatedBy: "https://w1.example/a\"").count - 1, args.contains("--page") ? 0 : 1, "\(args): \(said)")
            guard args != ["--json"] else { continue }   // it has no values at all
            for value in ["plain", "me@a.example"] { XCTAssertEqual(said.components(separatedBy: value).count - 1, 1, "\(args): \(said)") }
            XCTAssertEqual(said.components(separatedBy: "value=(hidden)").count - 1, 1, "the filled one without another label: \(args) \(said)")
        }
    }
}
