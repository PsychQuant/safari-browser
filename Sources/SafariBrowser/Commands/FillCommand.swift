import ArgumentParser

struct FillCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "fill",
        abstract: "Clear and fill an input element"
    )

    @Argument(help: "CSS selector of the input element")
    var selector: String

    @Argument(help: "Text to fill")
    var text: String

    @OptionGroup var target: TargetOptions

    /// #385: writes `v` into `el` with the `value` setter of the element's prototype chain, not with
    /// `el.value = v`. React keeps a value tracker as an own `value` property on a controlled input:
    /// an assignment through it records the new value, so the `input` event that follows finds nothing
    /// changed, `onChange` never runs, and the next render puts React's old state back. The
    /// prototype's setter changes the element without touching the tracker. An element with no such
    /// setter on its chain gets the plain assignment, as before. Expects `el` and `v` in scope.
    static let setValueThroughPrototype = "var p = Object.getPrototypeOf(el), d; while (p && !(d = Object.getOwnPropertyDescriptor(p, 'value'))) p = Object.getPrototypeOf(p); if (d && d.set) d.set.call(el, v); else el.value = v;"

    /// Shared by this command and the in-process `exec` dispatcher (#219).
    static func perform(
        selector: String, text: String, target: SafariBridge.TargetDocument, firstMatch: Bool,
        warnWriter: ((String) -> Void)?, profile: String?
    ) async throws {
        let result = try await SafariBridge.doJavaScript(
            "(function(){ var el = \(selector.resolveRefJS); if (!el) return 'NOT_FOUND'; var v = '\(text.escapedForJS)'; \(setValueThroughPrototype) el.dispatchEvent(new Event('input', {bubbles: true})); el.dispatchEvent(new Event('change', {bubbles: true})); return 'OK'; })()",
            target: target, firstMatch: firstMatch, warnWriter: warnWriter, profile: profile
        )
        if result == "NOT_FOUND" {
            throw SafariBrowserError.elementNotFound(selector)
        }
    }

    func run() async throws {
        // #354: --window N becomes the id of that window, once, before anything reaches Safari.
        let target = try await self.target.pinWindowAtStart(for: .changes)
        try await Self.perform(
            selector: selector, text: text, target: target.resolve(), firstMatch: target.firstMatch,
            warnWriter: TargetOptions.stderrWarnWriter, profile: target.resolveProfile())
    }
}
