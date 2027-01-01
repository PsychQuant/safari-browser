import XCTest
@testable import SafariBrowser

final class SnapshotFilterTests: XCTestCase {
    // spectra-scenario: snapshot-filtering / Filter before layout reads / Filter before layout reads
    func testDepthAndVisibilityBeforeGeometry() async throws {
        for json in [false, true] {
            let page = FakePage()
            _ = page.evaluate("""
                var calls = [], fields = [];
                var body = { querySelectorAll: function(){return fields;} };
                function button(id, parent, position, hidden, zero) {
                    return {tagName: 'BUTTON', id: id, textContent: id, classList: [], parentElement: parent,
                        getAttribute: function(){return null;},
                        get offsetParent(){calls.push(id + '-offset'); return position === 'static' ? body : null;},
                        position:position, hidden:hidden,
                        getBoundingClientRect:function(){calls.push(id + '-box');return {width:zero?0:1,height:0};}};
                }
                function getComputedStyle(el){
                    calls.push(el.id + '-style');
                    return {position:el.position, display:el.hidden?'none':'block', visibility:'visible'};
                }
                fields = [button('deep', {parentElement:body}, 'static'),
                          button('fixed', body, 'fixed'), button('hidden', body, 'static', true),
                          button('zero', body, 'static', false, true), button('sticky', body, 'sticky')];
                var document = {body:body,visibilityState:'visible'};
                """)
            let args = ["--compact", "--depth", "1"] + (json ? ["--json"] : [])
            try await DaemonRequestContext.$current.withValue(DaemonRequestContext(probe: { _ in .clear }, environment: [:])) {
                try await DaemonRequestContext.$appleScriptRunner.withValue({ try page.respond($0) }) {
                    try await SnapshotCommand.parse(args).run()
                }
            }
            XCTAssertEqual(page.evaluate("__sbRefs.map(x=>x.id).join(',')"), "fixed,sticky")
            XCTAssertEqual(page.evaluate("calls.filter(x=>x.startsWith('deep-')).length"), "0")
            XCTAssertEqual(page.evaluate("calls.filter(x=>x.endsWith('-style')).length"), "4")
            XCTAssertEqual(page.evaluate("calls.filter(x=>x.endsWith('-box')).join(',')"), "fixed-box,zero-box,sticky-box")
        }
    }

    // spectra-scenario: snapshot-filtering / Filter before layout reads / Elements without an offset parent
    func testElementsWithoutAnOffsetParent() async throws {
        for json in [false, true] {
            let page = FakePage()
            _ = page.evaluate("""
                function element(id, tag, position, type) {
                    return {tagName: tag, id: id, type: type, textContent: id, classList: [], parentElement: null,
                        getAttribute: function(){return null;}, offsetParent: null, position: position};
                }
                function getComputedStyle(el){return {position: el.position, display: 'block', visibility: 'visible'};}
                var fields = [element('gone', 'BUTTON', 'static'), element('field', 'INPUT', 'static', 'text'),
                              element('fixed', 'BUTTON', 'fixed'), element('link', 'A', 'relative'),
                              element('sticky', 'BUTTON', 'sticky')];
                var document = {body: {querySelectorAll: function(){return fields;}}, visibilityState: 'visible'};
                """)
            try await DaemonRequestContext.$current.withValue(DaemonRequestContext(probe: { _ in .clear }, environment: [:])) {
                try await DaemonRequestContext.$appleScriptRunner.withValue({ try page.respond($0) }) {
                    try await SnapshotCommand.parse(json ? ["--json"] : []).run()
                }
            }
            XCTAssertEqual(page.evaluate("__sbRefs.map(x=>x.id).join(',')"), "field,fixed,sticky")
        }
    }
}
