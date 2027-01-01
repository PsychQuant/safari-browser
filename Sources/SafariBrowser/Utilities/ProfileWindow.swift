import Foundation

/// `open --new-window --profile P --allow-hid` (#321). Safari's `make new document` picks the profile itself; its menu
/// has an item for each profile. The page that is opened must land in the window this command made, so the window is
/// told by its id: one that was not there before and belongs to the profile.
enum ProfileWindow {
    enum Failure: Error, Equatable, LocalizedError, CustomStringConvertible {
        case unread, noMenu, noItem(String), notSeen(Search), several(Search), unreadNew(Search), notListed(Search, String)
        case notAnswered(Search, String), notOpened(Search, String)

        var errorDescription: String? { description }
        var description: String {
            switch self {
            case .unread:
                return "The id of an open Safari window could not be read, so a new window could not be told from it. No window was opened; run it again."
            case .noMenu:
                return "Safari's File menu has no New Window submenu that is known here. It has one only with two or more profiles, and only the English and Traditional Chinese menus are known. No window was opened."
            case .noItem(let profile):
                return "Safari's New Window menu has no item for the profile \"\(profile)\". `safari-browser documents --json` lists the profiles of the open windows. No window was opened."
            case .notSeen(let search):
                return "The menu item was pressed, but no new window of the profile \"\(search.profile)\" was seen twice in a row within \(Int(ProfileWindow.longestWait)) seconds, so the page was not opened. \(search.advice)"
            case .several(let search):
                return "More than one new window of the profile \"\(search.profile)\" appeared, so it is not known which one this command opened. The page was not opened. \(search.advice)"
            case .unreadNew(let search):
                return "The menu item was pressed, but then the id of a window of the profile \"\(search.profile)\" could not be read, so the new window could not be told. The page was not opened. \(search.advice)"
            case .notAnswered(let search, let reason):
                return "No answer from Safari's menu arrived, so it is not known whether the item was pressed. The page was not opened. \(reason) \(search.advice)"
            case .notOpened(let search, let reason):
                return "The new window of the profile \"\(search.profile)\" was seen, but it is not known whether the page was opened in it. \(reason) \(search.advice)"
            case .notListed(let search, let reason):
                return "The menu item was pressed, but Safari's windows could not be listed after that, so the page was not opened. \(reason) \(search.advice)"
            }
        }
    }

    /// What is known when the command gives up after the press: the windows of the profile that were there before, with
    /// those that opened while the windows were listed, and the new ones that were seen.
    struct Search: Equatable, Sendable {
        let profile: String
        let before: [Int]
        var seen: Set<Int> = []

        var advice: String {
            // A window navigates with the page it shows, where an address without a scheme is a path on that page's site.
            let whole = "Write the address with its https:// there."
            if seen.count == 1, let id = seen.first {
                return "Window \(id) was seen and may be the one: `safari-browser open <url> --window-id \(id)` opens the page in it. \(whole)"
            }
            let old = before.isEmpty ? "None was open before the press." : "The new one is not among those that were open before the press: \(before.map(String.init).joined(separator: ", "))."
            return "A window may have opened, or still open. `safari-browser documents --profile '\(profile.replacingOccurrences(of: "'", with: "'\\''", options: .literal))' --json` lists the window_id of each window of the profile. \(old) `safari-browser open <url> --window-id <id>` opens the page in it. \(whole)"
        }
    }

    static let warning = "⚠️  Pressing Safari's menu to open a window; it comes to the front. Do not use the menu bar until this completes.\n"

    /// Finds the item before anything is pressed. `click` on an element is an Accessibility press, not a mouse event.
    static func menuScript(profile: String) -> String {
        let name = profile.escapedForAppleScript
        return """
            tell application "System Events" to tell process "Safari"
                set _file to (menu bar items of menu bar 1 whose name is "File" or name is "檔案")
                if (count of _file) is not 1 then return "NO_MENU"
                set _new to (menu items of menu 1 of item 1 of _file whose name is "New Window" or name is "新增視窗")
                if (count of _new) is not 1 then return "NO_MENU"
                if not (exists menu 1 of item 1 of _new) then return "NO_MENU"
                considering case
                    set _item to (menu items of menu 1 of item 1 of _new whose name is "New \(name) Window" or name is "新增\(name)視窗")
                end considering
                if (count of _item) is not 1 then return "NO_ITEM"
                click item 1 of _item
                return "PRESSED"
            end tell
            """
    }

    /// Test seam: the GUI session and the clock.
    struct Surroundings: Sendable {
        var session = GUISession.live
        /// The menu is pressed through System Events (#400).
        var allowed: @Sendable () throws -> Void = { try OwnGrant.checkSystemEvents() }
        var now: @Sendable () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
        var sleep: @Sendable (TimeInterval) async throws -> Void = { try await Task.sleep(for: .seconds($0)) }
    }
    /// How long the new window is waited for. It ends as soon as the window was seen twice, so only a busy machine, on
    /// which 5 seconds were not enough (#490), and a window that never comes take longer.
    static let longestWait: TimeInterval = 30
    @TaskLocal static var surroundings = Surroundings()

    /// Answers the id of the window.
    @discardableResult
    static func open(_ url: String, profile: String, warn: (String) -> Void = TargetOptions.stderrWarnWriter) async throws -> Int {
        let (now, sleep) = (surroundings.now, surroundings.sleep)
        try surroundings.session.requireAvailable()
        try surroundings.allowed()
        let listed = try await SafariBridge.listAllWindowsRereadingOnChange()
        // A window whose id could not be read now would look new later, as would one that opened while they were listed:
        // the ids are asked for once more, in one Apple event, and nothing but the press comes after it.
        guard Set(listed.compactMap(\.windowID)).count == listed.count,
              let asked = WindowChoice.ids(in: try await SafariBridge.runAppleScript(WindowChoice.idsScript)) else { throw Failure.unread }
        let ids = Set(listed.compactMap(\.windowID)), before = ids.union(asked)
        try surroundings.session.requireAvailable() // listing takes time
        warn(warning)
        // The profile of a window that opened while they were listed is not known, so it is named as well.
        let old = listed.filter { $0.profile == profile }.compactMap(\.windowID) + before.subtracting(ids).sorted()
        var candidate: Int?, search = Search(profile: profile, before: old)
        let answer: String
        do { answer = try await SafariBridge.runAppleScript(menuScript(profile: profile), timeout: 15) }
        catch SafariBrowserError.processTimedOut(let command, let seconds) {
            throw Failure.notAnswered(search, reason(SafariBrowserError.processTimedOut(command: command, seconds: seconds)))
        } catch let error as DaemonClient.Error { throw Failure.notAnswered(search, reason(error)) }
        switch answer {
        case "PRESSED": break
        case "NO_ITEM": throw Failure.noItem(profile)
        default: throw Failure.noMenu
        }
        let deadline = now() + longestWait
        while true {
            try await sleep(0.25)
            guard now() < deadline else { throw Failure.notSeen(search) }
            guard let windows = try await listing(search) else { candidate = nil; continue }
            let ids = windows.filter { $0.profile == profile }.map(\.windowID)
            let new = Set(ids.compactMap { $0 }).subtracting(before)
            search.seen.formUnion(new) // two that were there one after the other are two as well
            if ids.contains(nil) { search.seen = [] } // the one without an id can be the new one as well: no other is named
            // A listing that took until after the end names the window in the error, and no page is opened in it.
            guard now() < deadline else { throw Failure.notSeen(search) }
            guard !ids.contains(nil) else { throw Failure.unreadNew(search) }
            guard search.seen.count <= 1 else { throw Failure.several(search) }
            // Seen twice: the user may open a window of the same profile at the same moment.
            defer { candidate = new.first }
            if let id = new.first, id == candidate {
                // The address is set as `make new document` sets it. Assigned to the location of the page the window
                // starts with, one without a scheme would be taken as a path on that page's site. `activate`, because
                // a window that another app covers is hidden; last, so that a window that is gone moves nothing.
                do {
                    _ = try await SafariBridge.runAppleScript("""
                        tell application "Safari"
                            set URL of current tab of window id \(id) to "\(url.escapedForAppleScript)"
                            activate
                        end tell
                        """)
                } catch let error as CancellationError { throw error }
                catch { throw Failure.notOpened(search, reason(error)) }
                return id
            }
        }
    }

    /// The windows, after the press; nil when they changed while they were listed, which the new window does itself.
    private static func listing(_ search: Search) async throws -> [SafariBridge.WindowInfo]? {
        do { return try await SafariBridge.listAllWindows() }
        catch SafariBrowserError.windowEnumerationCorrupt(_, .windowsChanged) { return nil }
        catch SafariBrowserError.appleScriptFailed(let message) where SafariBridge.isObjectNotFound(message) { return nil }
        catch let error as CancellationError { throw error }
        // The daemon client has errors of its own.
        catch { throw Failure.notListed(search, reason(error)) }
    }

    private static func reason(_ error: Error) -> String { (error as? LocalizedError)?.errorDescription ?? "\(error)" }
}
