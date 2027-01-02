import XCTest
@testable import SafariBrowser

/// Safari hands a large snapshot back at once, so it takes one call, and only an
/// answer that does not come is read in parts. `Work` has the windows 303 and 404; Safari's front window, 101, is Home's.
final class SnapshotTransferTests: XCTestCase {
    /// 6000 buttons. The page counts its scans and how often a text is read.
    private static func page(_ name: String, answersUpTo limit: Int? = nil) -> FakePage {
        let page = FakePage()
        page.maxAnswerUnits = limit
        _ = page.evaluate("""
            var scans=0, labels=0;
            var nodes=Array.from({length:6000},function(_,i){
              return {nodeType:1,tagName:'BUTTON',id:'button'+i,type:'button',offsetParent:{},classList:['a','b','c','ignored'],
                get textContent(){ labels++; return '  \(name)   item '+i+' abcdefghijklmnopqrstuvwxyz'; },
                matches:function(){return true},getAttribute:function(){return null}};
            });
            var document={body:{nodeType:1,tagName:'BODY',childNodes:nodes,getAttribute:function(){return null},
                querySelectorAll:function(){scans++;return nodes}},title:'Test',readyState:'complete',visibilityState:'visible'};
            var location={href:'https://w1.example/53'};
            function getComputedStyle(){return {}}
            """)
        return page
    }

    /// The text of `snapshot` with these arguments. Each window has a page of its own.
    private func snapshot(_ args: [String], front: FakePage, work: FakePage) async throws -> String {
        let safari = FakeSafari(windows: FakeSafari.workIsTwoAndThree), output = JSCommandRoundTripTests.FDCapture(STDOUT_FILENO)
        let other = FakeTabLists.perTab { try safari.respond($0) }
        output.start()
        do {
            try await safari.drive {
                try await DaemonRequestContext.$appleScriptRunner.withValue({ script in
                    guard script.contains("do JavaScript") else { return try await other(script) }
                    return try (script.contains("window id 303") ? work : front).respond(script)
                }) { try await SnapshotCommand.parse(args).run() }
            }
        } catch { _ = output.stop(); throw error }
        return output.stop()
    }

    // spectra-scenario: snapshot / A large snapshot that Safari returns
    func testALargeSnapshotThatSafariReturnsTakesOneCall() async throws {
        for args in [[], ["--json"], ["--page"], ["--page", "--json"]] {
            let front = Self.page("Home"), work = Self.page("測試")
            let text = try await snapshot(args + ["--profile", "Work"], front: front, work: work)
            XCTAssertEqual(work.javaScripts.count, 1, "\(args)")
            XCTAssertEqual(front.javaScripts.count, 0, "\(args): the window in front is another profile's")
            XCTAssertTrue(text.contains("測試 item 0"), "\(args)")
            XCTAssertFalse(text.contains("ignored"), "\(args)")
            XCTAssertEqual(work.evaluate("labels"), "6000", "\(args): each text is read once")
            XCTAssertEqual(work.evaluate("scans"), args.contains("--page") ? "0" : "1", "\(args)")
            XCTAssertEqual(work.evaluate("__sbRefs[5999]===nodes[5999]"), "true", "\(args)")
            XCTAssertEqual(work.keys(withPrefix: ResultSlot.keyPrefix), [], "\(args)")
            if args == ["--page"] { XCTAssertTrue(text.contains("truncated")) } else {
                XCTAssertTrue(text.contains("@e6000"), "\(args)")
                XCTAssertGreaterThan(text.utf16.count, ResultSlot.chunkSize, "\(args): longer than one chunk")
            }
        }
    }

    // spectra-scenario: snapshot / A large snapshot that does not come back, under a profile
    func testTheFallbackOfALargeSnapshotStaysInItsProfile() async throws {
        for args in [[], ["--json"], ["--page", "--json"]] {
            let front = Self.page("Home"), work = Self.page("測試", answersUpTo: ResultSlot.chunkSize + 200)
            let text = try await snapshot(args + ["--profile", "Work"], front: front, work: work)
            XCTAssertEqual(front.javaScripts.count, 0, "\(args): the window in front is another profile's")
            XCTAssertGreaterThan(work.javaScripts.count, 3, "\(args): the plain read, the store and the parts")
            XCTAssertTrue(text.contains("測試 item 5999"), "\(args)")
            XCTAssertEqual(work.keys(withPrefix: ResultSlot.keyPrefix), [], "\(args)")
        }
    }
}
