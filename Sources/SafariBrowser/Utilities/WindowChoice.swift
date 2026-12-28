import Foundation

/// With several windows open, a command that names none of them acts on nothing (#287).
///
/// Which window is in front changes when the person clicks, also between `documents` and the next command, and the
/// windows can belong to several people. So the caller says which one. With one window there is nothing to say, and any
/// target flag is an answer, `--profile` and the preferred profile (#554) as well as `--window 1`.
///
/// `BackgroundTabs.check` asks here for every command that works on a page; `open`, `tab`, `tab focus` and `tabs`, which
/// work on a window, ask themselves.
enum WindowChoice {
    /// Off under XCTest: most tests are about what a command does in the window in front.
    @TaskLocal static var isRequired = ProcessInfo.processInfo.processName != "xctest"

    /// What the command would do in the window, which decides what its error can advise.
    enum Use: Sendable { case page, window, newPage, newWindow }

    static let countScript = "tell application \"Safari\" to return (count of windows) as text"

    /// Only windows with tabs count: the settings of Safari are a window for AppleScript as well. When Safari does not
    /// answer, the error of the question is that of the command: nobody knows then which window is meant.
    static func check(_ target: TargetOptions, for use: Use = .page) async throws {
        guard isRequired, !target.hasExplicitTarget, target.tabInWindow == nil, target.resolveProfile()?.isEmpty != false else { return }
        let count = try await SafariBridge.runAppleScript(countScript)
        if let count = Int(count.trimmingCharacters(in: .whitespacesAndNewlines)), count < 2 { return }
        let windows = try await SafariBridge.listAllWindows().filter { !$0.tabs.isEmpty }
        guard windows.count > 1 else { return }
        throw WindowNotNamed(use: use, windows: windows.map { .init(id: $0.windowID, index: $0.windowIndex, profile: $0.profile, tabs: $0.tabs.count) })
    }
}

struct WindowNotNamed: LocalizedError, CustomStringConvertible, Equatable {
    /// No title and no address: a command that is to stay in one profile would get those of the others.
    struct Window: Equatable, Sendable {
        let id: Int?, index: Int, profile: String?, tabs: Int

        var line: String {
            // The position is no name: it is another window's after the next click.
            let place = id.map { "--window-id \($0)" } ?? "window \(index), without an id"
            let facts = [index == 1 ? "in front" : nil, profile.map { "profile \"\(TerminalText.escaped($0, limit: 254))\"" }, "\(tabs) \(tabs == 1 ? "tab" : "tabs")"]
            return "  \(place)  (\(facts.compactMap { $0 }.joined(separator: ", ")))"
        }
    }
    var use = WindowChoice.Use.page
    let windows: [Window]

    private var advice: String {
        switch use {
        case .page: "Name one of them, or a tab with --url and a part of its address, or a profile with --profile."
        case .window: "Name one of them, or a profile with --profile."
        // A flag that names a window, by itself, puts the page in the place of the one it shows.
        case .newPage: "Add --new-tab and the flag of one of them, or a profile with --profile."
        case .newWindow: "Safari picks the profile of a new window. To open the page in one of these, use --new-tab and its flag, or --new-tab --profile; to open a window in whichever profile Safari picks, add --allow-unscoped-window."
        }
    }

    /// So many lines help to choose; `documents` has them all.
    private static let shown = 12

    var message: String {
        let rest = windows.count - Self.shown
        return """
            Safari has \(windows.count) windows, and this command does not say which one it is for, so nothing was done.
            \(windows.prefix(Self.shown).map(\.line).joined(separator: "\n"))\(rest > 0 ? "\n  and \(rest) more" : "")
            \(advice) `safari-browser documents --profile <name>` lists the tabs of one profile. `safari-browser config` shows the profile that counts for every command, and where to set it.
            """
    }

    var errorDescription: String? { message }
    /// The daemon and the steps of `exec` put an error into text this way.
    var description: String { message }
}
