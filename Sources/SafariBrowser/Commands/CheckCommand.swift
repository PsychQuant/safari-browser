import ArgumentParser

struct CheckCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "check",
        abstract: "Check a checkbox"
    )

    @Argument(help: "CSS selector of the checkbox")
    var selector: String

    @OptionGroup var target: TargetOptions

    func run() async throws {
        // #354: --window N becomes the id of that window, once, before anything reaches Safari.
        let target = try await self.target.pinWindowAtStart(for: .changes)
        let result = try await SafariBridge.doJavaScript(
            "(function(){ var el = \(selector.resolveRefJS); if (!el) return 'NOT_FOUND'; if (!el.checked) { el.click(); if (!el.checked) { el.checked = true; } el.dispatchEvent(new Event('input', {bubbles: true})); el.dispatchEvent(new Event('change', {bubbles: true})); } return 'OK'; })()",
            target: target.resolve(), firstMatch: target.firstMatch, warnWriter: TargetOptions.stderrWarnWriter, profile: target.resolveProfile()
        )
        if result == "NOT_FOUND" {
            throw SafariBrowserError.elementNotFound(selector)
        }
    }
}

struct UncheckCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "uncheck",
        abstract: "Uncheck a checkbox"
    )

    @Argument(help: "CSS selector of the checkbox")
    var selector: String

    @OptionGroup var target: TargetOptions

    func run() async throws {
        // #354: --window N becomes the id of that window, once, before anything reaches Safari.
        let target = try await self.target.pinWindowAtStart(for: .changes)
        let result = try await SafariBridge.doJavaScript(
            "(function(){ var el = \(selector.resolveRefJS); if (!el) return 'NOT_FOUND'; if (el.checked) { el.click(); if (el.checked) { el.checked = false; } el.dispatchEvent(new Event('input', {bubbles: true})); el.dispatchEvent(new Event('change', {bubbles: true})); } return 'OK'; })()",
            target: target.resolve(), firstMatch: target.firstMatch, warnWriter: TargetOptions.stderrWarnWriter, profile: target.resolveProfile()
        )
        if result == "NOT_FOUND" {
            throw SafariBrowserError.elementNotFound(selector)
        }
    }
}
