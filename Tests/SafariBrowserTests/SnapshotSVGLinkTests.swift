import XCTest
@testable import SafariBrowser

/// #663: the `href` of an SVG link is an object, and its address is the `baseVal` of it.
final class SnapshotSVGLinkTests: XCTestCase {
    // spectra-scenario: snapshot / Improved element descriptions / A link of an SVG without text
    func testALinkOfAnSVGHasItsAddressAndTheRestIsListed() async throws {
        for (json, expected) in [(false, [#"@e1  a  href="/chart#part @e9 button""#, #"@e2  a  href="https://w1.example/a""#,
                                          "@e3  a\n", #"@e4  button  "Save""#]),
                                 (true, [#""href" : "\/chart#part\n@e9  button""#, #""href" : "https:\/\/w1.example\/a""#, #""text" : "Save""#])] {
            let page = FakePage()
            _ = page.evaluate("""
                function element(tag, text, href) {
                    return {tagName: tag, textContent: text, href: href, classList: [], offsetParent: {},
                            getAttribute: function(){return null;}};
                }
                var fields = [element('a', '', {baseVal: '/chart#part\\n@e9  button', animVal: ''}),
                              element('A', '', 'https://w1.example/a'), element('a', '', {baseVal: ''}),
                              element('BUTTON', 'Save')];
                var document = {body: {querySelectorAll: function(){return fields;}}, visibilityState: 'visible'};
                """)
            let out = JSCommandRoundTripTests.FDCapture(STDOUT_FILENO)
            out.start()
            do {
                try await DaemonRequestContext.$current.withValue(DaemonRequestContext(probe: { _ in .clear }, environment: [:])) {
                    try await DaemonRequestContext.$appleScriptRunner.withValue({ try page.respond($0) }) {
                        try await SnapshotCommand.parse(json ? ["--json"] : []).run()
                    }
                }
            } catch { _ = out.stop(); throw error }
            let output = out.stop()
            for text in expected { XCTAssertTrue(output.contains(text), "\(text) is not in:\n\(output)") }
            XCTAssertEqual(output.components(separatedBy: #""href""#).count - 1, json ? 2 : 0)
            XCTAssertEqual(page.evaluate("__sbRefs.length"), "4")
        }
    }
}
