import XCTest
import Foundation
@testable import SafariBrowser

/// #329: a daemon-routed `exec --mark-tab` left the marker on the tab title. The daemon trims whitespace from
/// both ends of every answer, and Foundation's whitespace set includes U+200B, which is the marker: the restore
/// read the wrapped title without its marker, took that for "the title changed", and did not restore it.
/// `FakePage` runs the JavaScript the CLI sends; its `.daemon` transport trims the answer as the daemon does.
final class MarkTabDaemonTransportTests: XCTestCase, @unchecked Sendable {
    private let original = "Safari Browser Test Page"

    private func makePage(_ transport: FakePage.Transport, title: String) -> FakePage {
        let page = FakePage()
        page.transport = transport
        let data = try! JSONSerialization.data(withJSONObject: [title], options: [])
        _ = page.evaluate("var document = { title: \(String(decoding: data, as: UTF8.self))[0] };")
        return page
    }

    private func withPage<T: Sendable>(_ page: FakePage, _ body: @Sendable () async throws -> T) async rethrows -> T {
        let context = DaemonRequestContext(probe: { _ in .clear }, environment: [:])
        return try await DaemonRequestContext.$current.withValue(context) {
            try await DaemonRequestContext.$appleScriptRunner.withValue({ try page.respond($0) }) {
                try await body()
            }
        }
    }

    private func title(_ page: FakePage) -> String? { page.evaluate("document.title") }

    // MARK: - the premise, on the daemon's real text runner

    /// Not a test of the fix: it pins why there was a bug. If Foundation ever stops counting U+200B as
    /// whitespace this fails, and the reason in `getDocumentTitle` no longer holds.
    func testTheDaemonsTextRunnerTrimsTheMarkerOffAnUnframedAnswer() async throws {
        let cache = PreCompiledScripts.CompileCache()
        let answer = try await DaemonDispatch.Handlers.cachedScriptText(
            source: "return (character id 8203) & \"Page\" & (character id 8203)", cache: cache)
        XCTAssertEqual(answer, "Page")
    }

    func testAFramedTitleKeepsItsMarkerThroughTheDaemonsTextRunner() async throws {
        let cache = PreCompiledScripts.CompileCache()
        let answer = try await DaemonDispatch.Handlers.cachedScriptText(
            source: "return \"\(SafariBridge.documentTitleFramePrefix)\" & (character id 8203) & \"Page\" & (character id 8203) & (character id 30)",
            cache: cache)
        XCTAssertEqual(SafariBridge.parseDocumentTitleReply(answer), MarkerConstants.wrap(title: "Page"))
    }

    // MARK: - the read

    func testAMarkedTitleReadsAsMarkedOnBothTransports() async throws {
        for transport in [FakePage.Transport.daemon, .stateless] {
            let page = makePage(transport, title: MarkerConstants.wrap(title: original))
            let read = try await withPage(page) { try await SafariBridge.getDocumentTitle() }
            XCTAssertEqual(read, MarkerConstants.wrap(title: original), "\(transport)")
            XCTAssertTrue(MarkerConstants.hasMarker(title: read), "\(transport): `tab is-marked` reads this")
        }
    }

    func testTitlesWithSpaceAtTheEndsReadBackUnchanged() async throws {
        for transport in [FakePage.Transport.daemon, .stateless] {
            for value in ["", " lead", "trail ", "\u{00A0}nbsp\u{00A0}", "x\n"] {
                let page = makePage(transport, title: value)
                let read = try await withPage(page) { try await SafariBridge.getDocumentTitle() }
                XCTAssertEqual(read, value, "\(transport) \(value.debugDescription)")
            }
        }
    }

    // MARK: - the marker around a run

    func testAnEphemeralMarkerIsRemovedOnBothTransports() async throws {
        for transport in [FakePage.Transport.daemon, .stateless] {
            let page = makePage(transport, title: original)
            let during = try await withPage(page) {
                try await SafariBridge.markTabIfRequested(target: .frontWindow, mode: .ephemeral) {
                    page.evaluate("document.title")
                }
            }
            XCTAssertEqual(during, MarkerConstants.wrap(title: original), "\(transport): the title was marked during the run")
            XCTAssertEqual(title(page), original, "\(transport): the title must be byte-identical after the run")
        }
    }

    // spectra-scenario: tab-ownership-marker / daemon-routed exec --mark-tab restores the title
    /// The shape of the report: `exec.runScript` in the daemon with `markTab: ephemeral`.
    func testADaemonExecRunWithAnEphemeralMarkerRestoresTheTitle() async throws {
        let page = makePage(.daemon, title: original)
        let envelope: [String: Any] = ["steps": [], "targetArgs": [], "maxSteps": 100, "markTab": "ephemeral"]
        let data = try JSONSerialization.data(withJSONObject: envelope, options: [])
        _ = try await withPage(page) { try await DaemonDispatch.Handlers.execRunScript(paramsData: data) }
        XCTAssertEqual(title(page), original)
        XCTAssertEqual(page.javaScripts.filter { $0.contains("document.title = ") }.count, 2, "wrapped, then restored")
    }

    func testAPersistMarkerOnAMarkedTitleIsNotWrappedTwiceOverTheDaemon() async throws {
        let page = makePage(.daemon, title: MarkerConstants.wrap(title: original))
        try await withPage(page) {
            try await SafariBridge.markTabIfRequested(target: .frontWindow, mode: .persist) { () async throws -> Void in }
        }
        XCTAssertEqual(title(page), MarkerConstants.wrap(title: original))
    }

    // MARK: - the frame

    func testTheFrameIsReadByScalarAndAnUnframedReplyIsReturnedAsItCame() {
        XCTAssertEqual(SafariBridge.parseDocumentTitleReply("SBT:\u{1E}"), "")
        XCTAssertEqual(SafariBridge.parseDocumentTitleReply("SBT:\u{0301}x\u{1E}"), "\u{0301}x")
        XCTAssertEqual(SafariBridge.parseDocumentTitleReply("SBT:a\u{1E}b\u{1E}"), "a\u{1E}b")
        XCTAssertEqual(SafariBridge.parseDocumentTitleReply(""), "")
        XCTAssertEqual(SafariBridge.parseDocumentTitleReply("plain"), "plain")
    }
}
