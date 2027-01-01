import XCTest
@testable import SafariBrowser

final class SnapshotVisibilityTests: XCTestCase {
    // spectra-scenario: snapshot-page / Single visibility check per visited element / Single visibility check per visited element
    func testContainersAreCheckedOnceAndHiddenSubtreesAreSkipped() async throws {
        for args in [["--page"], ["--page", "--json"]] {
            for hiddenRoot in [false, true] {
                let page = FakePage()
                _ = page.evaluate("""
                    var visited = [];
                    function node(id, tag, children, hidden) {
                        return {nodeType:1, tagName:tag, id:id, childNodes:children, hidden:hidden,
                                getAttribute:function(){return null;}, textContent:id,
                                matches:function(){return tag === 'BUTTON';}};
                    }
                    var first = node('first', 'BUTTON', []), last = node('last', 'BUTTON', []);
                    var body = node('root', 'BODY', [
                        node('main', 'MAIN', [node('wrap','DIV',[first])]),
                        node('off', 'DIV', [node('secret','BUTTON',[])], true), last
                    ], \(hiddenRoot));
                    var document = {body:body, title:'T', readyState:'complete', visibilityState:'visible'};
                    var location = {href:'https://w1.example/53'};
                    function getComputedStyle(el) {
                        visited.push(el.id);
                        return {display:el.hidden ? 'none' : 'block',visibility:'visible'};
                    }
                    """)
                try await DaemonRequestContext.$current.withValue(DaemonRequestContext(probe: { _ in .clear }, environment: [:])) {
                    try await DaemonRequestContext.$appleScriptRunner.withValue({ try page.respond($0) }) {
                        try await SnapshotCommand.parse(args).run()
                    }
                }
                XCTAssertEqual(page.evaluate("visited.join(',')"), hiddenRoot ? "root" : "root,main,wrap,first,off,last")
                XCTAssertEqual(page.evaluate("__sbRefs.map(x=>x.id).join(',')"), hiddenRoot ? "" : "first,last")
            }
        }
    }
}
