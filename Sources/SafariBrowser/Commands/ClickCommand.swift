import ArgumentParser

struct ClickCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "click",
        abstract: "Click an element by CSS selector"
    )

    @Argument(help: "CSS selector of the element to click")
    var selector: String

    @OptionGroup var target: TargetOptions

    /// The click itself — the JavaScript and the `NOT_FOUND` handling — shared by this command and
    /// the in-process `exec` dispatcher (#219), so a step cannot click differently from the command.
    /// With `marked` it goes to that tab, whatever `target` names by now (#545).
    static func perform(
        selector: String, target: SafariBridge.TargetDocument, marked: SafariBridge.MarkedTab? = nil, firstMatch: Bool,
        warnWriter: ((String) -> Void)?, profile: String?
    ) async throws {
        let body = "var el = \(selector.resolveRefJS); if (!el) return 'NOT_FOUND'; el.click(); return 'OK';"
        let result: String
        if let marked {
            result = try await SafariBridge.doJavaScript(body, in: marked, profile: profile)
        } else {
            result = try await SafariBridge.doJavaScript(
                "(function(){ \(body) })()", target: target, firstMatch: firstMatch, warnWriter: warnWriter, profile: profile)
        }
        if result == "NOT_FOUND" {
            throw SafariBrowserError.elementNotFound(selector)
        }
    }

    func run() async throws {
        // #354: --window N becomes the id of that window, once, before anything reaches Safari.
        let target = try await self.target.pinWindowAtStart(for: .changes)
        // #51: --profile now honored for click — scope resolution + marker
        // to the named profile and drop the transitional warn helper.
        let resolved = target.resolve()
        let profile = target.resolveProfile()
        let mode = target.markTabResolved()
        try await SafariBridge.withMarkedTab(
            target: resolved,
            mode: mode,
            firstMatch: target.firstMatch,
            warnWriter: TargetOptions.stderrWarnWriter,
            profile: profile
        ) { marked in
            try await Self.perform(
                selector: selector, target: resolved, marked: marked, firstMatch: target.firstMatch,
                warnWriter: TargetOptions.stderrWarnWriter, profile: profile)
        }
    }
}
