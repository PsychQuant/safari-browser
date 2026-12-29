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
    @TaskLocal static var isRequired = isRequired(inProcess: ProcessInfo.processInfo.processName)

    static func isRequired(inProcess name: String) -> Bool { name != "xctest" }

    /// What the command would do in the window, which decides what its error can advise.
    enum Use: Sendable { case page, window, newPage, newWindow }

    /// The id of each window, those without a tab among them, as `ids:4711,5822,`.
    static let idsScript = """
        tell application "Safari"
            set out to "ids:"
            repeat with n in (get id of every window)
                set out to out & (n as text) & ","
            end repeat
            return out
        end tell
        """

    /// The ids in the answer of `idsScript`; nil when it is not one, or an id is missing.
    static func ids(in answer: String) -> [Int]? {
        let answer = answer.trimmingCharacters(in: .whitespacesAndNewlines)
        let ids = answer.dropFirst("ids:".count).split(separator: ",").compactMap { Int($0) }
        guard answer.range(of: "^ids:([1-9][0-9]{0,17},)*$", options: .regularExpression) != nil, Set(ids).count == ids.count else { return nil }
        return ids
    }

    /// Only windows with tabs count: the settings of Safari are a window for AppleScript as well. When Safari does not
    /// answer, the error of the question is that of the command: nobody knows then which window is meant.
    ///
    /// Returns the one window: the front one can be another by the time that it is asked for, or one without a tab.
    @discardableResult
    static func check(_ target: TargetOptions, for use: Use = .page) async throws -> Int? {
        guard isRequired, !target.hasExplicitTarget, target.tabInWindow == nil, target.resolveProfile()?.isEmpty != false else { return nil }
        // Of the front window, so that a dialog is named that keeps Safari from answering.
        let answer = try await SafariBridge.runTargetedAppleScript(idsScript, target: .frontWindow, dialogKey: .front)
        guard let before = ids(in: answer) else {
            throw SafariBrowserError.appleScriptFailed("Safari did not say which windows it has, so nothing was done")
        }
        guard before.count > 1 else { return before.first }
        let all = try await SafariBridge.listAllWindows(), windows = all.filter { !$0.tabs.isEmpty }
        // The others are windows without a tab. When one that was there is not any more, the one that is left may not be the
        // one that was in front, also when another window has opened in its place.
        // Each has to have its id: of one without it, it is not known which it is.
        let now = all.compactMap(\.windowID).filter { $0 > 0 }, areThere = now.count == all.count && Set(now).isSuperset(of: before)
        guard windows.count > 1 || !areThere else { return windows.first?.windowID }
        throw WindowNotNamed(use: use, windows: windows.map { .init(id: $0.windowID, index: $0.windowIndex, profile: $0.profile, tabs: $0.tabs.count) })
    }
}

struct WindowNotNamed: LocalizedError, CustomStringConvertible, Equatable {
    /// No title and no address: a command that is to stay in one profile would get those of the others. The profile is what
    /// `documents` shows: when a title changes in each of the three readings, it can be the beginning of one.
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
        case .newWindow: "Safari picks the profile of a new window. To open the page in one of these, give --new-tab in the place of --new-window, and its flag or --profile. For a new window, add --profile and --allow-hid, which brings it to the front, so an agent should ask the person first, or --allow-unscoped-window for whichever profile Safari picks."
        }
    }

    /// So many lines help to choose; `documents` has them all.
    private static let shown = 12

    var message: String {
        let rest = windows.count - Self.shown
        let several = windows.count > 1 ? "Safari has \(windows.count) windows" : "Safari had several windows, and it did not account for all of them when it was asked again"
        return """
            \(several), and this command does not say which one it is for, so nothing was done.
            \(windows.prefix(Self.shown).map(\.line).joined(separator: "\n"))\(rest > 0 ? "\n  and \(rest) more" : "")
            \(advice) `safari-browser documents --profile <name>` lists the tabs of one profile. `safari-browser config` shows the profile that counts for the commands that accept --profile, and where to set it.
            """
    }

    var errorDescription: String? { message }
    /// The daemon and the steps of `exec` put an error into text this way.
    var description: String { message }
}
