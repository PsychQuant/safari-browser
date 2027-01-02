import ArgumentParser
import XCTest
@testable import SafariBrowser

final class PageRoundTripTests: XCTestCase {
    private func measure(_ args: [String], value: String = "") async throws -> (String, FakePage) {
        let page = FakePage()
        _ = page.evaluate("""
            var counts = [], el = {tagName:'BUTTON', value:'', isConnected:true, offsetParent:{},
                children:[], textContent:'x', getAttribute:function(){return 'x';},
                click:function(){counts.push('click')}, dispatchEvent:function(e){counts.push(e.type)},
                scrollIntoView:function(){},getBoundingClientRect:function(){return {left:0,top:0,width:5,height:5}}};
            var Event = function(type){this.type=type}, getComputedStyle = function(){return {}};
            var document = {querySelectorAll:function(){return [el]},querySelector:function(){return el},elementFromPoint:function(){return null}};
            """)
        _ = page.evaluate("el.innerHTML=el.textContent=\(value.jsStringLiteral)")
        return (try await run(args, on: page), page)
    }

    private func run(_ args: [String], on page: FakePage) async throws -> String {
        let capture = JSCommandRoundTripTests.FDCapture(STDOUT_FILENO)
        capture.start()
        do {
            try await DaemonRequestContext.$current.withValue(DaemonRequestContext(probe: { _ in .clear }, environment: [:])) {
                try await DaemonRequestContext.$appleScriptRunner.withValue({ try page.respond($0) }) {
                    var command = try SafariBrowser.parseAsRoot(args)
                    if var asyncCommand = command as? AsyncParsableCommand { try await asyncCommand.run() }
                    else { try command.run() }
                }
            }
        } catch { _ = capture.stop(); throw error }
        return capture.stop()
    }

    /// Exercise the benchmark's own page and counters in WebKit, with no Safari window.
    func testBenchmarkPageInWebKit() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["ROUNDTRIP_WEBKIT"] == "1",
                          "run swift scripts/benchmark-roundtrips.swift --webkit-test")
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Fixtures/roundtrip-benchmark.html")
        let tab = TabPDFWebKitTests.Tab()
        addTeardownBlock { await tab.close() }
        let html = try String(contentsOf: file, encoding: .utf8)
        await tab.load(html: html)
        for _ in 0..<100 {
            if tab.evaluate("String(document.readyState === 'complete' && !!window.events)") == "true" { break }
            try await Task.sleep(for: .milliseconds(50))
        }
        var examples: [([String], Int, String, Int)] = [
            (["find", "role", "button", "click"], 2, "click", 0),
            (["find", "placeholder", "bench", "fill", "ok"], 1, "input,change", 0),
            (["snapshot"], 1, "", -1),
        ]
        for kind in ["text", "html"] {
            for (selector, size) in [("#empty", 0), ("#short", 20), ("#large", 350_000)] {
                examples.append((["get", kind, selector], 1, "", size))
            }
        }
        for (args, expectedCalls, expectedEvents, size) in examples {
            XCTAssertEqual(tab.evaluate("window.queries=0;window.events=[];'ready'"), "ready")
            let page = FakePage()
            page.forced = { [weak tab] in tab?.evaluate($0) }
            let output = try await run(args, on: page)
            XCTAssertEqual(tab.evaluate("window.queries"), "1")
            XCTAssertEqual(tab.evaluate("window.events.join(',')"), expectedEvents)
            XCTAssertEqual(page.javaScripts.count, expectedCalls)
            if size < 0 { XCTAssertTrue(output.contains("@e1") && output.contains("@e2")) }
            else {
                let value = output.hasSuffix("\n") ? String(output.dropLast()) : output
                XCTAssertTrue(value == String(repeating: "x", count: size))
            }
        }
    }

    // spectra-scenario: document-targeting / The tab goes away between two steps of find / how often the page is asked
    func testFindCallsAndEventOrder() async throws {
        for (action, n, expected) in [(["click"], 2, "click"), (["fill","text"], 1, "input,change")] {
            let (_, page) = try await measure(["find","role","x"] + action)
            XCTAssertEqual(page.javaScripts.count, n)
            XCTAssertEqual(page.evaluate("counts.join(',')"), expected)
        }
    }

    // spectra-scenario: page-info / One question for an element / an answer that comes
    func testEmptyAndShortReadsNeedOneCall() async throws {
        for kind in ["text","html"] {
            for value in ["", "a", "=\u{301}42", "MISSING", "\0NOT_FOUND", "😀"] {
                let (out, page) = try await measure(["get",kind,"#x"], value:value)
                XCTAssertEqual(out, value.isEmpty && kind == "text" ? "" : value + "\n")
                XCTAssertEqual(page.javaScripts.count, 1)
            }
        }
    }

    // spectra-scenario: wait / The time between two polls / what is refused
    func testURLOnlyInterval() throws {
        XCTAssertNoThrow(try WaitCommand.parse(["--for-url","example","--poll-ms","100"]))
        for opts in [["--js","true"],["100"],["--for-url","example","--js","true"]] {
            XCTAssertThrowsError(try WaitCommand.parse(opts + ["--poll-ms","100"]))
        }
        for bad in ["-1","0","1","501"] {
            XCTAssertThrowsError(try WaitCommand.parse(["--for-url","example","--poll-ms",bad]))
        }
    }
}
