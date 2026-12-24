import XCTest
@testable import SafariBrowser

/// #229: the address of a resource is chosen by a page and often signed: its query is a credential. No error of
/// `save-image` prints it, in the text a person sees or in the text a daemon logs.
final class SaveImageAddressTests: XCTestCase {
    private static let secret = "MARKER"
    private static let signed = "https://user:MARKER@cdn.example/x.jpg?X-Amz-Signature=MARKER#MARKER"
    private let page = SafariBridge.SourcePage(url: "https://page.example/", userAgent: "")

    private func assertHidden(_ error: Error, _ note: String = "", line: UInt = #line) {
        for text in ["\(error)", String(reflecting: error), error.localizedDescription, (error as? SafariBrowserError)?.errorDescription ?? "none"] {
            XCTAssertFalse(text.contains(Self.secret), "\(note): \(text)", line: line)
        }
        guard error is SafariBrowserError else { return XCTFail("\(note): \(type(of: error))", line: line) }
    }

    private func fetch(_ address: String) async -> Error? {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubURLProtocol.self]
        do { _ = try await SaveImageCommand.fetchViaURLSession(address, page: page, configuration: configuration); return nil } catch { return error }
    }

    // spectra-scenario: save-image / the address of a resource in an error / a signed address that has expired
    func testAnExpiredSignedAddressIsNotPrinted() async throws {
        let address = "https://cdn.example/expired.jpg?X-Amz-Signature=MARKER"
        StubURLProtocol.responses[address] = (403, [:], Data())
        let answer = await fetch(address)
        let error = try XCTUnwrap(answer)
        assertHidden(error)
        let text = try XCTUnwrap((error as? SafariBrowserError)?.errorDescription)
        XCTAssertTrue(text.contains("https://cdn.example/expired.jpg?…") && text.contains("HTTP 403"), text)
        XCTAssertTrue(text.contains("save-image --show-url"), text)
    }

    // spectra-scenario: save-image / the address of a resource in an error / a server that does not answer
    func testAFailedConnectionIsAnErrorOfTheCommandWithoutTheAddress() async throws {
        let answer = await fetch("https://cdn.example/nobody.jpg?token=MARKER")   // the stub fails it with a URLError
        let error = try XCTUnwrap(answer)
        assertHidden(error)
        guard case SafariBrowserError.downloadFailed(_, nil, let reason) = error else { return XCTFail("\(error)") }
        XCTAssertTrue(reason.contains("URLError \(URLError.Code.fileDoesNotExist.rawValue)"), reason)
    }

    func testEveryErrorWithAnAddressShortensIt() {
        for error in [SafariBrowserError.downloadFailed(url: RedactedURL(Self.signed), statusCode: nil, reason: "r"),
                      .downloadSizeCapExceeded(url: RedactedURL(Self.signed), capBytes: 1, actualBytes: 2),
                      .unsupportedURLScheme(url: RedactedURL("ftp://user:MARKER@files.example/x?MARKER"), scheme: "ftp")] {
            assertHidden(error)
        }
        for data in ["data:image/png;base64", "data:image/png;base64,MARKER!", "data:text/plain,%ffMARKER"] {
            XCTAssertThrowsError(try SaveImageCommand.decodeDataURL(data)) { assertHidden($0, data) }
        }
        let whole = SafariBrowserError.downloadFailed(url: RedactedURL("https://cdn.example/x.jpg"), statusCode: 404, reason: "r").errorDescription ?? ""
        XCTAssertFalse(whole.contains("--show-url"), "nothing was left out: \(whole)")
    }

    // spectra-scenario: save-image / the whole address on request / --show-url
    func testTheWholeAddressIsPrintedOnRequestAndNeverADataAddress() throws {
        XCTAssertTrue(try SaveImageCommand.parse(["out", "--element", "img", "--show-url"]).showURL)
        XCTAssertFalse(try SaveImageCommand.parse(["out", "--element", "img"]).showURL)
        XCTAssertEqual(SaveImageCommand.wholeAddressLine("https://cdn.example/x.jpg?sig=1\u{1B}[2J"),
                       "save-image: the address that failed: \(TerminalText.escaped("https://cdn.example/x.jpg?sig=1\u{1B}[2J"))\n")
        XCTAssertFalse(try XCTUnwrap(SaveImageCommand.wholeAddressLine("https://x/\u{1B}[2J")).contains("\u{1B}"))
        XCTAssertNil(SaveImageCommand.wholeAddressLine("data:image/png;base64,AAAA"))
    }
}
