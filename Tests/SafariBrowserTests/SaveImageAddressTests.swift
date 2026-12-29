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

    /// Not every failure of the network layer is a `URLError`, and one that is not can keep the address as well.
    func testAnotherErrorOfTheNetworkLayerIsOneOfTheCommandToo() async throws {
        let address = "https://cdn.example/posix.jpg?token=MARKER"
        FailingURLProtocol.error = NSError(domain: NSPOSIXErrorDomain, code: 100, userInfo: [
            NSLocalizedDescriptionKey: "no protocol for \(address)", NSURLErrorFailingURLStringErrorKey: address])
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [FailingURLProtocol.self]
        do {
            _ = try await SaveImageCommand.fetchViaURLSession(address, page: page, configuration: configuration)
            XCTFail("it fails")
        } catch {
            assertHidden(error)
            guard case SafariBrowserError.downloadFailed(_, nil, let reason) = error else { return XCTFail("\(error)") }
            XCTAssertTrue(reason.contains("NSPOSIXErrorDomain 100"), reason)
        }
    }

    func testACancelledDownloadIsCancelledAndNotAFailure() async {
        let page = page
        let task = Task { () -> Error? in
            while !Task.isCancelled { await Task.yield() }
            let configuration = URLSessionConfiguration.ephemeral
            configuration.protocolClasses = [StubURLProtocol.self]
            do { _ = try await SaveImageCommand.fetchViaURLSession("https://cdn.example/x?token=MARKER", page: page, configuration: configuration); return nil } catch { return error }
        }
        task.cancel()
        let error = await task.value
        XCTAssertTrue(error is CancellationError, "\(String(describing: error))")
    }

    func testTheAddressIsSaidOnlyWhenItWasAskedForAndTheDownloadFailed() async throws {
        struct Failure: Error {}
        for (asked, fails) in [(true, true), (false, true), (true, false)] {
            var notes: [String] = []
            do {
                try await SaveImageCommand.sayingTheAddress("https://cdn.example/x?sig=1", onFailure: asked, note: { notes.append($0) }) {
                    if fails { throw Failure() }
                }
                XCTAssertFalse(fails)
            } catch { XCTAssertTrue(fails && error is Failure, "\(error)") }
            XCTAssertEqual(notes, asked && fails ? ["save-image: the address that failed: https://cdn.example/x?sig=1\n"] : [])
        }
        do {
            try await SaveImageCommand.sayingTheAddress("https://cdn.example/x", onFailure: true, note: { XCTFail($0) }) { throw CancellationError() }
            XCTFail("cancelled")
        } catch { XCTAssertTrue(error is CancellationError, "\(error)") }
    }

    func testEveryErrorWithAnAddressShortensIt() {
        for error in [SafariBrowserError.downloadFailed(url: RedactedURL(Self.signed), statusCode: nil, reason: "r"),
                      .downloadSizeCapExceeded(url: RedactedURL(Self.signed), capBytes: 1, actualBytes: 2),
                      .unsupportedURLScheme(url: RedactedURL("ftp://user:MARKER@files.example/x?MARKER"), scheme: "ftp")] {
            assertHidden(error)
            XCTAssertTrue((error.errorDescription ?? "").contains("--show-url"), "\(error)")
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

private final class FailingURLProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var error = NSError(domain: "none", code: 0)
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() { client?.urlProtocol(self, didFailWithError: Self.error) }
    override func stopLoading() {}
}
