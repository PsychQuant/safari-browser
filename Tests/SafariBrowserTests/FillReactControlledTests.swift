import XCTest
@testable import SafariBrowser

/// #385: `fill` and `type` against a page that runs what they send (`FakePage`, JavaScriptCore), with a
/// controlled input modelled the way React DOM wires one: a value tracker installed as an own `value`
/// property on the node (it records every assignment made through it), an `input` listener that calls
/// `onChange` only when the node's value differs from the tracked one, and a re-render that writes the
/// component's state back into the node.
///
/// This is a model, not React and not a DOM: it proves that the command's script reaches the
/// prototype's setter instead of the tracker, which is the mechanism the issue measured. It does not
/// prove that a given site keeps the value; that needs a real Safari.
final class FillReactControlledTests: XCTestCase, @unchecked Sendable {

    private let target = SafariBridge.TargetDocument.windowID(101, tabInWindow: 53)

    private static let page = """
        var Event = function(type, init) { this.type = type; this.bubbles = !!(init && init.bubbles); };
        function Input() { this._value = ''; this._listeners = {}; }
        Object.defineProperty(Input.prototype, 'value', { configurable: true, enumerable: true,
            get: function() { return this._value; }, set: function(v) { this._value = String(v); } });
        Input.prototype.addEventListener = function(t, f) { (this._listeners[t] = this._listeners[t] || []).push(f); };
        Input.prototype.dispatchEvent = function(e) { (this._listeners[e.type] || []).forEach(function(f) { f(e); }); return true; };
        var native = Object.getOwnPropertyDescriptor(Input.prototype, 'value');
        function controlled(initial) {
            var node = new Input(), tracked = initial;
            native.set.call(node, initial);
            Object.defineProperty(node, 'value', { configurable: true, enumerable: true,
                get: function() { return native.get.call(this); },
                set: function(v) { tracked = '' + v; native.set.call(this, v); } });
            node.state = initial; node.changes = 0;
            node.addEventListener('input', function() {
                var now = native.get.call(node);
                if (now !== tracked) { tracked = now; node.state = now; node.changes++; }
            });
            node.rerender = function() { node.value = node.state; };
            return node;
        }
        function plain() {
            var node = new Input(); node.events = [];
            node.addEventListener('input', function(e) { node.events.push('input:' + e.bubbles); });
            node.addEventListener('change', function(e) { node.events.push('change:' + e.bubbles); });
            return node;
        }
        var fields = { '#x': controlled(''), '#y': controlled('ab'), '#plain': plain(),
            '#div': { dispatchEvent: function() { return true; } } };
        var document = { querySelector: function(s) { return fields[s] || null; } };
        """

    private func run(_ command: String, _ args: [String], page: FakePage) async throws {
        let context = DaemonRequestContext(probe: { _ in .clear }, environment: [:])
        try await DaemonRequestContext.$current.withValue(context) {
            try await DaemonRequestContext.$appleScriptRunner.withValue({ script in try page.respond(script) }) {
                switch command {
                case "fill":
                    try await FillCommand.perform(selector: args[0], text: args[1], target: target, firstMatch: false,
                                                  warnWriter: nil, profile: nil)
                case "type":
                    try await TypeCommand.perform(selector: args[0], text: args[1], target: target, firstMatch: false,
                                                  warnWriter: nil, profile: nil)
                default:
                    XCTFail("unknown command \(command)")
                }
            }
        }
    }

    private func makePage() -> FakePage {
        let page = FakePage()
        _ = page.evaluate(Self.page)
        XCTAssertEqual(page.evaluate("typeof fields['#x'].rerender"), "function", "the model page did not load")
        return page
    }

    func testFillReachesTheStateOfAControlledInputSoARerenderKeepsTheValue() async throws {
        let page = makePage()
        try await run("fill", ["#x", "probe"], page: page)
        XCTAssertEqual(page.evaluate("fields['#x'].changes"), "1", "onChange did not run: the tracker saw the assignment")
        XCTAssertEqual(page.evaluate("fields['#x'].state"), "probe")
        _ = page.evaluate("fields['#x'].rerender()")
        XCTAssertEqual(page.evaluate("fields['#x'].value"), "probe", "the re-render put the old state back")
    }

    func testTypeAppendsThroughThePrototypeSetterAndSurvivesARerender() async throws {
        let page = makePage()
        try await run("type", ["#y", "c"], page: page)
        XCTAssertEqual(page.evaluate("fields['#y'].state"), "abc")
        _ = page.evaluate("fields['#y'].rerender()")
        XCTAssertEqual(page.evaluate("fields['#y'].value"), "abc")
    }

    func testFillOnAnUncontrolledInputStillSetsTheValueAndDispatchesInputThenChange() async throws {
        let page = makePage()
        try await run("fill", ["#plain", "hello"], page: page)
        XCTAssertEqual(page.evaluate("fields['#plain'].value"), "hello")
        XCTAssertEqual(page.evaluate("fields['#plain'].events.join(',')"), "input:true,change:true")
    }

    /// An element whose prototype chain has no `value` setter gets the plain assignment, as before #385.
    func testFillOnAnElementWithoutAValueSetterFallsBackToAssignment() async throws {
        let page = makePage()
        try await run("fill", ["#div", "v1"], page: page)
        XCTAssertEqual(page.evaluate("fields['#div'].value"), "v1")
    }

    func testFillOnAMissingElementIsStillElementNotFound() async {
        let page = makePage()
        do {
            try await run("fill", ["#nope", "x"], page: page)
            XCTFail("expected elementNotFound")
        } catch SafariBrowserError.elementNotFound(let selector) {
            XCTAssertEqual(selector, "#nope")
        } catch {
            XCTFail("unexpected \(error)")
        }
    }
}
