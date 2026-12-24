import ArgumentParser

struct CloseCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "close",
        abstract: "Close the current tab"
    )

    /// #26: close now accepts the full TargetOptions (`--url`, `--tab`,
    /// `--document`, `--window`). The native-path resolver maps each
    /// targeting flag to a physical window + tab-in-window, and that tab
    /// is closed where it is: a tab behind the current one does not become
    /// the current one first (#494).
    @OptionGroup var target: TargetOptions

    func run() async throws {
        try await BackgroundTabs.check(target, for: .changes)
        let profile = target.resolveProfile()
        let resolved = try await SafariBridge.resolveNativeTarget(from: target.resolve(), firstMatch: target.firstMatch, warnWriter: TargetOptions.stderrWarnWriter, profile: profile)
        if let place = try await SafariBridge.closeTab(resolved.tabIndexInWindow, window: resolved.windowIndex, profile: profile) {
            BackgroundTabs.closed(place)
        }
    }
}
