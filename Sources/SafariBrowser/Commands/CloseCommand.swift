import ArgumentParser

struct CloseCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "close",
        abstract: "Close a tab: the tab a targeting flag names, or the current tab",
        discussion: """
            A dialog in the window can keep the tab open. Safari then takes the
            close and carries it out when the dialog is answered. The command
            fails after about a second and names the window: look at it with
            `dialog list`, and do not repeat the close.
            """
    )

    /// #26: close accepts the full TargetOptions (`--url`, `--tab`, `--document`, `--window`, …).
    ///
    /// #353 / #348: it closes the tab the resolution named, in one Apple event that names the window by its
    /// id, and it never makes a tab current first (#494). `--window N` is resolved to the window's id once, at
    /// command start (#354). With no targeting flag it is the current tab of the front window.
    @OptionGroup var target: TargetOptions

    func run() async throws {
        let target = try await self.target.pinWindowAtStart(for: .changes)
        let profile = target.resolveProfile()
        let named = target.resolve()
        let resolved = try await SafariBridge.resolveWindowLevelTarget(
            named: named, firstMatch: target.firstMatch, warnWriter: TargetOptions.stderrWarnWriter, profile: profile)
        do {
            if let place = try await SafariBridge.closeResolvedTab(
                resolved, named: named, firstMatch: target.firstMatch, profile: profile) {
                BackgroundTabs.closed(place)
            }
        } catch let error as TabStaysOpen {
            BackgroundTabs.unsure(error.positionsMayHaveShifted ? nil : error.place, windowID: error.windowID)
            throw error
        }
    }
}
