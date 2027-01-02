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
        return (capture.stop(), page)
    }

    func testFindCallsAndEventOrder() async throws {
        for (action, n, expected) in [(["click"], 2, "click"), (["fill","text"], 1, "input,change")] {
            let (_, page) = try await measure(["find","role","x"] + action)
            XCTAssertEqual(page.javaScripts.count, n)
            XCTAssertEqual(page.evaluate("counts.join(',')"), expected)
        }
    }

    func testEmptyAndShortReadsNeedOneCall() async throws {
        for kind in ["text","html"] {
            for value in ["", "a", "=\u{301}42", "MISSING", "\0NOT_FOUND", "😀"] {
                let (out, page) = try await measure(["get",kind,"#x"], value:value)
                XCTAssertEqual(out, value.isEmpty && kind == "text" ? "" : value + "\n")
                XCTAssertEqual(page.javaScripts.count, 1)
            }
        }
    }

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
