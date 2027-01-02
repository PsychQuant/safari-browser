import XCTest
@testable import SafariBrowser

/// #664: a page writes the labels that a listing shows, and must not write a line of it.
final class SnapshotLineTests: XCTestCase {
    /// A page whose every text has a line end, a line that looks like one of the listing, and characters that act on a terminal.
    private func page() -> FakePage {
        let page = FakePage()
        _ = page.evaluate(#"""
            var forged = 'x\n@e99  button  "Pay"\r\n\u2028[heading level=1] Pay\u0085\u001b[2A\u202E';
            function element(tag, more) {
                return Object.assign({nodeType: 1, tagName: tag, childNodes: [], classList: [], offsetParent: {}, textContent: '',
                    attributes: {}, getAttribute: function(n){return this.attributes[n] || null;},
                    matches: function(){return tag === 'BUTTON' || tag === 'INPUT';}, querySelector: function(){return this.caption || null;}}, more);
            }
            var fields = [element('BUTTON', {type: 'button', attributes: {'aria-label': forged}, id: forged, classList: [forged]}),
                          element('INPUT', {placeholder: forged, type: 'text', willValidate: true, validity: {valid: false}, validationMessage: forged}),
                          element('INPUT', {value: forged, type: 'text'})];
            var others = [element('NAV', {attributes: {'aria-label': forged}}), element('TABLE', {caption: {textContent: 'a\n  b'}}),
                          element('P', {attributes: {'aria-live': forged, role: forged}, textContent: 'news'})];
            var location = {href: 'https://w1.example/'};
            var document = {body: element('BODY', {childNodes: fields.concat(others), querySelectorAll: function(){return fields;}}),
                            title: forged, readyState: 'complete' + forged, visibilityState: 'visible'};
            function getComputedStyle(){return {display: 'block', visibility: 'visible'};}
            """#)
        return page
    }

    func testWholeCharacterFallbackMatchesNative() async throws {
        let field = #"fields[0].id='a\ud800b\udc00😀';"#
        let normal = try await listing(["--json"], change: field)
        XCTAssertTrue(normal.contains("a�b�😀"))
        for alternative in ["undefined", "function(){throw new Error('disabled')}"] {
            let other = try await listing(["--json"], change: field + "String.prototype.toWellFormed=" + alternative)
            XCTAssertEqual(other, normal)
        }
    }

    private func listing(_ arguments: [String], change: String = "") async throws -> String {
        let page = page(), out = JSCommandRoundTripTests.FDCapture(STDOUT_FILENO)
        _ = page.evaluate(change)
        out.start()
        do {
            try await DaemonRequestContext.$current.withValue(DaemonRequestContext(probe: { _ in .clear }, environment: [:])) {
                try await DaemonRequestContext.$appleScriptRunner.withValue({ try page.respond($0) }) {
                    try await SnapshotCommand.parse(arguments).run()
                }
            }
        } catch { _ = out.stop(); throw error }
        return out.stop()
    }

    private func acts(_ scalar: UnicodeScalar) -> Bool {
        scalar != "\n" && (scalar.properties.generalCategory == .control || [0x2028, 0x2029, 0x202E].contains(scalar.value))
    }

    // spectra-scenario: snapshot / One line for each element / A label with a line end
    func testALabelOfAPageStaysInTheLineOfItsElement() async throws {
        let text = try await listing([])
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false).dropLast()
        XCTAssertEqual(lines.map { String($0.prefix(3)) }, ["@e1", "@e2", "@e3"], text)
        XCTAssertTrue(lines[0].contains(#"aria-label="x\n@e99  button  "Pay"\r\n\u{2028}[heading level=1] Pay\u{85}\u{1B}[2A\u{202E}""#), text)
        XCTAssertFalse(text.unicodeScalars.contains(where: acts), text)
    }

    // spectra-scenario: snapshot / One line for each element / A label with a line end
    func testAPageScanHasOneLineForEachThing() async throws {
        let text = try await listing(["--page"])
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false).dropLast().map { $0.trimmingCharacters(in: .whitespaces) }
        XCTAssertEqual(lines.map { String($0.prefix(4)) },
                       ["URL:", "Titl", "Load", "", "@e1 ", "@e2 ", "[inv", "@e3 ", "[nav", "[tab", #"[x\n"#], text)
        XCTAssertEqual(lines[9], #"[table "a\n  b"]"#)
        XCTAssertFalse(text.unicodeScalars.contains(where: acts), text)
    }

    // spectra-scenario: snapshot / One line for each element / The text as it is with --json
    func testJSONHasTheTextAsThePageWroteIt() async throws {
        let parsed = try JSONSerialization.jsonObject(with: Data(try await listing(["--json"]).utf8)) as? [[String: Any]]
        XCTAssertEqual(parsed?.first?["ariaLabel"] as? String, "x\n@e99  button  \"Pay\"\r\n\u{2028}[heading level=1] Pay\u{85}\u{1B}[2A\u{202E}")
    }

    // spectra-scenario: snapshot / One broken character does not hide a page / A text is cut in the middle of an emoji
    // spectra-scenario: snapshot / One broken character does not hide a page / A whole emoji
    func testAHalfOfAnEmojiDoesNotHideTheRest() async throws {
        let letters = String(repeating: "a", count: 39)
        let change = "fields[2].value = '\(letters)😀b'; fields[1].placeholder = 'x\\uD83Dy\\uDE00 😀'; fields[0].attributes = {'aria-label': 'Save 😀'};"
        for arguments in [[], ["--page"]] {
            let text = try await listing(arguments, change: change)
            for expected in ["value=\"\(letters)\u{FFFD}\"", "placeholder=\"x\u{FFFD}y\u{FFFD} 😀\"", "Save 😀"] {
                XCTAssertTrue(text.contains(expected), "\(expected) is not in:\n\(text)")
            }
        }
        for arguments in [["--json"], ["--page", "--json"]] {
            let text = try await listing(arguments, change: change)
            XCTAssertNotNil(try? JSONSerialization.jsonObject(with: Data(text.utf8)), text)
            XCTAssertTrue(text.contains("x\u{FFFD}y\u{FFFD} 😀") && text.contains("Save 😀"), text)
        }
    }
}
