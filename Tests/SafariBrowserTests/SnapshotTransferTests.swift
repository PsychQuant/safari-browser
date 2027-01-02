import XCTest
@testable import SafariBrowser

final class SnapshotTransferTests: XCTestCase {
    func testOneScanAndOneLabelReadForOversizedSnapshots() async throws {
        for args in [[], ["--json"], ["--page"], ["--page","--json"]] {
            let page = FakePage()
            page.maxAnswerUnits = 262_344
            _ = page.evaluate("""
                var scans=0, labels=0;
                var nodes=Array.from({length:6000},function(_,i){
                  return {nodeType:1,tagName:'BUTTON',id:'button'+i,type:'button',offsetParent:{},classList:['a','b','c','ignored'],
                    get textContent(){ labels++; return '  測試   item '+i+' abcdefghijklmnopqrstuvwxyz'; },
                    matches:function(){return true},getAttribute:function(){return null}};
                });
                var document={body:{nodeType:1,tagName:'BODY',childNodes:nodes,getAttribute:function(){return null},
                    querySelectorAll:function(){scans++;return nodes}},title:'Test',readyState:'complete',visibilityState:'visible'};
                var location={href:'https://w1.example/53'};
                function getComputedStyle(){return {}}
                """)
            let output = JSCommandRoundTripTests.FDCapture(STDOUT_FILENO)
            output.start()
            do {
                try await DaemonRequestContext.$current.withValue(DaemonRequestContext(probe:{ _ in .clear },environment:[:])) {
                    try await DaemonRequestContext.$appleScriptRunner.withValue({ try page.respond($0) }) {
                        try await SnapshotCommand.parse(args).run()
                    }
                }
            } catch { _ = output.stop(); throw error }
            let text = output.stop()
            XCTAssertTrue(text.contains("測試 item 0"))
            XCTAssertFalse(text.contains("ignored"))
            XCTAssertEqual(page.evaluate("labels"),"6000")
            XCTAssertEqual(page.evaluate("scans"),args.contains("--page") ? "0" : "1")
            XCTAssertEqual(page.evaluate("__sbRefs[5999]===nodes[5999]"),"true")
            XCTAssertEqual(page.keys(withPrefix:"__sbr_"),[])
            if args == ["--page"] { XCTAssertTrue(text.contains("truncated")) }
            else { XCTAssertTrue(text.contains("@e6000")) }
        }
    }

    func testTailFormatsOnlyTheLastMessagesOfALargeBuffer() throws {
        let page = FakePage()
        _ = page.evaluate("""
            var reads = 0, msgs = [];
            function msg(n) { return {toString:function() { reads++; return n + ':😀\\r\\nx\\x1b'; }} }
            for (var i = 0; i < 10000; i++) msgs.push(msg(i));
            """)
        let all = try XCTUnwrap(page.evaluate(PageLog.script(reading: "msgs")))
        XCTAssertEqual(page.evaluate("reads"), "10000")
        _ = page.evaluate("reads = 0")
        let last = try XCTUnwrap(page.evaluate(PageLog.script(reading: "msgs", tail: 2)))
        XCTAssertEqual(page.evaluate("reads"), "2")
        XCTAssertEqual(last, "9998:😀\n    x\u{1b}\n9999:😀\n    x\u{1b}")
        XCTAssertTrue(all.hasSuffix(last))
        XCTAssertTrue(PageLog.text(all).hasSuffix(PageLog.text(last)))
        XCTAssertFalse(PageLog.text(last).contains("\u{1b}"))
        _ = page.evaluate("msgs.push('a'.repeat(70000))")
        XCTAssertEqual(page.evaluate(PageLog.script(reading: "msgs", tail: 1)), String(repeating: "a", count: 70000))
        XCTAssertEqual(page.evaluate("msgs.length"), "10001")
        XCTAssertEqual(page.evaluate("reads"), "2")
    }

    func testRecentMessagesAreSlicedBeforeJoining() throws {
        let page = FakePage()
        _ = page.evaluate("var msgs = ['old','two\\nlines','last']")
        XCTAssertEqual(page.evaluate(PageLog.script(reading:"msgs",tail:2)), "two\n    lines\nlast")
        XCTAssertEqual(page.evaluate(PageLog.script(reading:"msgs",tail:0)), "")
        XCTAssertEqual(page.evaluate("msgs.length"),"3")
        XCTAssertThrowsError(try ConsoleCommand.parse(["--tail","-1"]))
        XCTAssertThrowsError(try ErrorsCommand.parse(["--tail","1","--clear"]))
    }
}
