import XCTest
@testable import SafariBrowser

final class SnapshotValidationTests: XCTestCase {
    // spectra-scenario: snapshot-page / Passive validation reporting / Invalid fields remain untouched
    func testReadingValidationDoesNotRunPageHandlers() async throws {
        for args in [["--page"], ["--page", "--json"]] {
            let page = FakePage()
            _ = page.evaluate("""
                var events = 0;
                function field(tag, participates, valid, message) {
                    return {nodeType: 1, tagName: tag, willValidate: participates, validity: {valid: valid},
                        validationMessage: message, matches: function(){return true;}, getAttribute: function(){return null;},
                        checkValidity: function(){
                            if (!this.willValidate || this.validity.valid) return true;
                            events++; return false;
                        }};
                }
                var document = {body: {nodeType: 1, tagName: 'BODY', getAttribute: function(){return null;},
                    childNodes: [field('INPUT', true, false, 'Missing input'), field('SELECT', false, false, 'Excluded'),
                                 field('TEXTAREA', true, true, 'Valid control'), field('SELECT', true, false, 'Missing choice')]},
                    title: 'T', readyState: 'complete', visibilityState: 'visible'};
                var location = {href:'https://w1.example/53'};
                function getComputedStyle(){return {display:'block',visibility:'visible'};}
                """)
            let out = JSCommandRoundTripTests.FDCapture(STDOUT_FILENO)
            out.start()
            do {
                try await DaemonRequestContext.$current.withValue(DaemonRequestContext(probe: { _ in .clear }, environment: [:])) {
                    try await DaemonRequestContext.$appleScriptRunner.withValue({ try page.respond($0) }) {
                        try await SnapshotCommand.parse(args).run()
                    }
                }
            } catch { _ = out.stop(); throw error }
            let output = out.stop()
            XCTAssertEqual(page.evaluate("events"), "0")
            XCTAssertTrue(output.contains("Missing input"))
            XCTAssertTrue(output.contains("Missing choice"))
            XCTAssertFalse(output.contains("Excluded"))
            XCTAssertFalse(output.contains("Valid control"))
            if args.contains("--json") {
                let object = try JSONSerialization.jsonObject(with: Data(output.utf8)) as? [String: Any]
                let validation = try XCTUnwrap(object?["validation"] as? [[String: String]])
                XCTAssertEqual(validation.compactMap { $0["ref"] }, ["@e1", "@e4"])
            }
        }
    }
}
