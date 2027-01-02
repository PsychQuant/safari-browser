import XCTest
@testable import SafariBrowser

/// #272: `doJavaScriptLarge` with a slot of its own (`get text`, `get html`, `snapshot`, an `exec` step) read the
/// length `undefined` both for a slot that was gone (the page replaced between the store and the length read, or the
/// slot reclaimed after a stall) and for a slot with nothing stored, and printed an empty result for both. A slot that
/// is gone is now an incomplete transfer; a slot with nothing stored and a result that is really empty print nothing.
final class ResultSlotGoneTests: XCTestCase, @unchecked Sendable {

    /// The page is replaced just before the length read: the store ran in the old document, the slot went with it.
    private func replacedBeforeTheLengthRead(_ page: FakePage) -> () -> Bool {
        // Force the compatibility path: the store ran but its acknowledgement was lost.
        page.forced = { js in
            guard js.contains("s.text = r") else { return nil }
            _ = page.evaluate(js)
            return ""
        }
        var replaced = false
        page.beforeRun = { script in
            if !replaced, script.contains("'' + s.len : 'undefined'") { replaced = true; page.replaceDocument() }
        }
        return { replaced }
    }

    private func withPage<T: Sendable>(_ page: FakePage, _ body: @Sendable () async throws -> T) async throws -> T {
        let context = DaemonRequestContext(probe: { _ in .clear }, environment: [:])
        return try await DaemonRequestContext.$current.withValue(context) {
            try await DaemonRequestContext.$appleScriptRunner.withValue({ try page.respond($0) }) { try await body() }
        }
    }

    /// Runs a command over the page and returns what it printed, or the message of the error it threw.
    private func outcome(_ page: FakePage, _ body: @escaping @Sendable () async throws -> Void) async -> (stdout: String, error: String?) {
        let out = JSCommandRoundTripTests.FDCapture(STDOUT_FILENO)
        out.start()
        do {
            try await withPage(page) { try await body() }
            return (out.stop(), nil)
        } catch let error as SafariBrowserError {
            let stdout = out.stop()
            if case .appleScriptFailed(let message) = error { return (stdout, message) }
            return (stdout, "\(error)")
        } catch {
            return (out.stop(), "\(error)")
        }
    }

    private func progressReads(_ page: FakePage) -> Int {
        page.javaScripts.filter { $0.contains("'gone'") }.count
    }

    // spectra-scenario: js-execution / The last chunk says whether the slot was removed / the scripts of a result
    func testNormalOwnedTransferNeedsOnlyStoreAndChunks() async throws {
        for count in [7, ResultSlot.chunkSize + 3] {
            let page = FakePage()
            let result = try await withPage(page) {
                try await SafariBridge.doJavaScriptLarge("(__count(), 'x'.repeat(\(count)))")
            }
            XCTAssertEqual(result.count, count)
            XCTAssertEqual(page.executions, 1)
            XCTAssertEqual(page.javaScripts.count, count == 7 ? 2 : 3)
            XCTAssertEqual(page.keys(withPrefix: "__sbr_"), [])
        }
    }

    /// A page can make the slot permanent: the last chunk then has no mark, and the removal is asked for as before.
    // spectra-scenario: js-execution / The last chunk says whether the slot was removed / a slot that the page keeps
    func testALastChunkWithoutTheMarkIsFollowedByARemoval() async throws {
        let page = FakePage()
        page.beforeRun = { script in
            guard script.contains("substring(") else { return }
            _ = page.evaluate("Object.keys(window).forEach(function(k){ if (k.indexOf('__sbr_') === 0) Object.defineProperty(window, k, { configurable: false }); })")
        }
        let result = try await withPage(page) { try await SafariBridge.doJavaScriptLarge("(__count(), 'kept')") }
        XCTAssertEqual(result, "kept")
        XCTAssertEqual(page.executions, 1)
        XCTAssertEqual(page.javaScripts.count, 3, "the store, one chunk and the removal")
    }

    // spectra-scenario: js-execution / The last chunk says whether the slot was removed / the answer of the store is lost
    func testLostStoreAckReadsTheSlotWithoutReplaying() async throws {
        let page = FakePage()
        page.forced = { js in
            guard js.contains("s.text = r") else { return nil }
            _ = page.evaluate(js)
            return ""
        }
        let result = try await withPage(page) { try await SafariBridge.doJavaScriptLarge("(__count(), 'ok')") }
        XCTAssertEqual(result, "ok")
        XCTAssertEqual(page.executions, 1)
        XCTAssertTrue(page.javaScripts.contains { $0.contains("'' + s.len : 'undefined'") })
    }

    // MARK: - the bridge

    func testASlotGoneBeforeTheLengthReadIsAnIncompleteTransfer() async throws {
        let page = FakePage()
        let replaced = replacedBeforeTheLengthRead(page)
        do {
            let result = try await withPage(page) { try await SafariBridge.doJavaScriptLarge("(__count(), 'x'.repeat(10))") }
            XCTFail("a slot that was gone printed \(result.debugDescription)")
        } catch let error as SafariBrowserError {
            XCTAssertTrue(ResultSlot.isIncompleteTransfer(error), "\(error)")
        }
        XCTAssertTrue(replaced(), "the length read was never reached, so nothing was tested")
        XCTAssertEqual(page.executions, 1, "the expression ran again")
    }

    func testAnEmptyStringResultIsStillEmptyWithNoProgressRead() async throws {
        let page = FakePage()
        let result = try await withPage(page) { try await SafariBridge.doJavaScriptLarge("''") }
        XCTAssertEqual(result, "")
        XCTAssertEqual(progressReads(page), 0, "an empty result costs no extra round trip")
        XCTAssertEqual(page.keys(withPrefix: "__sbr_"), [])
    }

    /// The slot is there and holds nothing, because the expression threw: an error too (#569).
    func testASlotThatIsThereWithNothingStoredIsAnError() async {
        let page = FakePage()
        do {
            let result = try await withPage(page) { try await SafariBridge.doJavaScriptLarge("(function(){ throw 'boom' })()") }
            XCTFail("the result is \(result.debugDescription)")
        } catch { XCTAssertEqual((error as? LocalizedError)?.errorDescription, PageAnswer.threwWhenRead.errorDescription) }
        XCTAssertEqual(progressReads(page), 1)
        XCTAssertEqual(page.keys(withPrefix: "__sbr_"), [])
    }

    /// The page says nothing when it is asked for the progress: that is no error that it threw (#570).
    // spectra-scenario: page-info / An empty value is told from no answer / the page stops answering while a large value is read
    func testAPageThatStopsAnsweringWhileTheProgressIsAskedIsSaid() async {
        let page = FakePage()
        page.forced = { $0.contains("'gone'") ? "" : nil }
        do {
            let result = try await withPage(page) { try await SafariBridge.doJavaScriptLarge("(function(){ throw 'boom' })()") }
            XCTFail("the result is \(result.debugDescription)")
        } catch { XCTAssertEqual((error as? LocalizedError)?.errorDescription, PageAnswer.silentWhenRead.errorDescription) }
        XCTAssertEqual(progressReads(page), 1)
    }

    /// A caller that passed its own slot (`js --large`) still gets "" and reads the progress itself.
    func testACallerWithItsOwnSlotStillGetsAnEmptyResult() async throws {
        let page = FakePage()
        let slot = ResultSlot.make()
        let replaced = replacedBeforeTheLengthRead(page)
        let result = try await withPage(page) { try await SafariBridge.doJavaScriptLarge("'x'.repeat(10)", slot: slot) }
        XCTAssertTrue(replaced())
        XCTAssertEqual(result, "")
        XCTAssertEqual(progressReads(page), 0)
    }

    // MARK: - the commands

    func testGetTextWithASelectorReportsASlotThatWasGone() async {
        let page = FakePage()
        page.maxAnswerUnits = 100                    // the plain answer comes back empty, so the chunked read runs
        _ = page.evaluate("var document = { querySelector: function(){ return { textContent: 'x'.repeat(500) }; } };")
        let replaced = replacedBeforeTheLengthRead(page)
        let result = await outcome(page) { try await GetText.parse(["#big"]).run() }
        XCTAssertTrue(replaced())
        XCTAssertEqual(result.stdout, "")
        XCTAssertTrue(result.error?.hasPrefix(ResultSlot.incompleteTransferPrefix) == true, result.error ?? "printed nothing and exited 0")
    }

    func testGetHTMLWithASelectorReportsASlotThatWasGone() async {
        let page = FakePage()
        page.maxAnswerUnits = 100
        _ = page.evaluate("var document = { querySelector: function(){ return { innerHTML: 'h'.repeat(500) }; } };")
        let replaced = replacedBeforeTheLengthRead(page)
        let result = await outcome(page) { try await GetHTML.parse(["#big"]).run() }
        XCTAssertTrue(replaced())
        XCTAssertEqual(result.stdout, "")
        XCTAssertTrue(result.error?.hasPrefix(ResultSlot.incompleteTransferPrefix) == true, result.error ?? "printed nothing and exited 0")
    }

    /// `get text` with no selector: the native text is empty here (the fake answers nothing that is not JavaScript),
    /// so the page's innerText is read through the slot.
    func testGetTextFallbackReportsASlotThatWasGone() async {
        let page = FakePage()
        page.setDocument(innerText: "body text")
        let replaced = replacedBeforeTheLengthRead(page)
        let result = await outcome(page) { try await GetText.parse([]).run() }
        XCTAssertTrue(replaced())
        XCTAssertEqual(result.stdout, "")
        XCTAssertTrue(result.error?.hasPrefix(ResultSlot.incompleteTransferPrefix) == true, result.error ?? "printed nothing and exited 0")
    }

    func testGetTextFallbackStillPrintsTheText() async {
        let page = FakePage()
        page.setDocument(innerText: "body text")
        let result = await outcome(page) { try await GetText.parse([]).run() }
        XCTAssertNil(result.error)
        XCTAssertEqual(result.stdout, "body text\n")
    }
}
