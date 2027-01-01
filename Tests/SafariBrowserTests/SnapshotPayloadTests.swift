import XCTest
@testable import SafariBrowser

final class SnapshotPayloadTests: XCTestCase {
    // spectra-scenario: snapshot / One representation per snapshot / One scan fits the inline budget
    func testOnlySelectedRepresentationCrossesBridge() async throws {
        for args in [[], ["--json"], ["--page"], ["--page", "--json"]] {
            let page = FakePage()
            // Both original dual-format replies exceed this limit. Each single format fits.
            page.maxAnswerUnits = 105_000
            _ = page.evaluate("""
                var fields = Array.from({length: 1000}, function(_, i) {
                    return {nodeType: 1, tagName: 'BUTTON', type: 'button', id: 'b' + i, textContent: 'Button ' + i,
                            classList: ['primary'], offsetParent: {}, matches: function(){return true;},
                            getAttribute: function(){return null;}};
                });
                var document = {body: {nodeType: 1, tagName: 'BODY', childNodes: fields,
                    querySelectorAll: function(){return fields;}, getAttribute: function(){return null;}},
                    title: 'T', readyState: 'complete', visibilityState: 'visible'};
                var location = {href:'https://w1.example/53'};
                function getComputedStyle(){return {display:'block',visibility:'visible'};}
                var encode = JSON.stringify, keys, scans = 0;
                JSON.stringify = function(o) {
                    var result = encode(o);
                    if (o && (o.meta || o.refs || o.json)) {
                        scans++; keys = Object.keys(o).sort().join(',')
                    }
                    return result;
                };
                """)
            let full = args.contains("--page"), json = args.contains("--json")
            let expected = full ? (json ? "jsonRefs,jsonTree,jsonValidation,meta" : "lines,meta,totalLines,truncated")
                                : (json ? "json" : "refs")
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
            XCTAssertEqual(page.evaluate("keys"), expected)
            XCTAssertEqual(page.evaluate("scans"), "1")
            XCTAssertEqual(page.evaluate("__sbRefs[999] === fields[999]"), "true")
            XCTAssertEqual(output.components(separatedBy: "@e").count - 1, 1000)
            XCTAssertTrue(output.contains("Button 999"))
        }
    }
}
