import ArgumentParser

struct TypeCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "type",
        abstract: "Type text into an element (appends to existing value)"
    )

    @Argument(help: "CSS selector of the input element")
    var selector: String

    @Argument(help: "Text to type")
    var text: String

    @OptionGroup var target: TargetOptions

    /// Shared by this command and the in-process `exec` dispatcher (#219).
    static func perform(
        selector: String, text: String, target: SafariBridge.TargetDocument, firstMatch: Bool,
        warnWriter: ((String) -> Void)?, profile: String?
    ) async throws {
        let result = try await SafariBridge.doJavaScript(
            "(function(){ var el = \(selector.resolveRefJS); if (!el) return 'NOT_FOUND'; var v = el.value + '\(text.escapedForJS)'; \(FillCommand.setValueThroughPrototype) el.dispatchEvent(new Event('input', {bubbles: true})); return 'OK'; })()",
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
