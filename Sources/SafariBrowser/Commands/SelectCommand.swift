import ArgumentParser

struct SelectCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "select",
        abstract: "Select a dropdown option by value"
    )

    @Argument(help: "CSS selector of the <select> element")
    var selector: String

    @Argument(help: "Option value to select")
    var value: String

    @OptionGroup var target: TargetOptions

    func run() async throws {
        // #354: --window N becomes the id of that window, once, before anything reaches Safari.
        let target = try await self.target.pinWindowAtStart(for: .changes)
        let result = try await SafariBridge.doJavaScript(
            "(function(){ var el = \(selector.resolveRefJS); if (!el) return 'NOT_FOUND'; var prev = el.value; el.value = '\(value.escapedForJS)'; if (el.value !== '\(value.escapedForJS)') return 'INVALID_OPTION'; el.dispatchEvent(new Event('change', {bubbles: true})); return 'OK'; })()",
            target: target.resolve(), firstMatch: target.firstMatch, warnWriter: TargetOptions.stderrWarnWriter, profile: target.resolveProfile()
        )
        if result == "NOT_FOUND" {
            throw SafariBrowserError.elementNotFound(selector)
        }
        if result == "INVALID_OPTION" {
            throw SafariBrowserError.appleScriptFailed("Option value '\(value)' not found in select element")
        }
    }
}
