import Foundation

/// `open --new-window --profile P --allow-hid` (#321). Safari's `make new document` picks the profile itself; its menu
/// has an item for each profile. The page that is opened must land in the window this command made, so the window is
/// told by its id: one that was not there before and belongs to the profile.
enum ProfileWindow {
    enum Failure: Error, Equatable, LocalizedError, CustomStringConvertible {
        case unread, noMenu, noItem(String), notSeen(String), several(String)

        var errorDescription: String? { description }
        var description: String {
            switch self {
            case .unread:
                return "The id of an open Safari window could not be read, so a new window could not be told from it. No window was opened; run it again."
            case .noMenu:
                return "Safari's File menu has no New Window submenu that is known here. It has one only with two or more profiles, and only the English and Traditional Chinese menus are known. No window was opened."
            case .noItem(let profile):
                return "Safari's New Window menu has no item for the profile \"\(profile)\". `safari-browser documents --json` lists the profiles of the open windows. No window was opened."
            case .notSeen(let profile):
                return "The menu item was pressed, but no new window of the profile \"\(profile)\" was seen twice in a row within 5 seconds. A window may have opened; the page was not opened in it."
            case .several(let profile):
                return "More than one new window of the profile \"\(profile)\" appeared, or one whose id could not be read, so it is not known which one this command opened. The page was not opened."
            }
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
        var now: @Sendable () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
        var sleep: @Sendable (TimeInterval) async throws -> Void = { try await Task.sleep(for: .seconds($0)) }
    }
    @TaskLocal static var surroundings = Surroundings()

    static func open(_ url: String, profile: String, warn: (String) -> Void = TargetOptions.stderrWarnWriter) async throws {
        let (now, sleep) = (surroundings.now, surroundings.sleep)
        try surroundings.session.requireAvailable()
        let listed = try await SafariBridge.listAllWindows()
        let before = Set(listed.compactMap(\.windowID))
        // A window whose id could not be read now would look new later.
        guard before.count == listed.count else { throw Failure.unread }
        warn(warning)
        switch try await SafariBridge.runAppleScript(menuScript(profile: profile), timeout: 15) {
        case "PRESSED": break
        case "NO_ITEM": throw Failure.noItem(profile)
        default: throw Failure.noMenu
        }
        let deadline = now() + 5
        var candidate: Int?, seen: Set<Int> = []
        while true {
            try await sleep(0.25)
            guard now() < deadline else { throw Failure.notSeen(profile) }
            let ids = try await SafariBridge.listAllWindows().filter { $0.profile == profile }.map(\.windowID)
            guard now() < deadline else { throw Failure.notSeen(profile) }
            let new = Set(ids.compactMap { $0 }).subtracting(before)
            seen.formUnion(new) // two that were there one after the other are two as well
            guard seen.count <= 1, !ids.contains(nil) else { throw Failure.several(profile) }
            // Seen twice: the user may open a window of the same profile at the same moment.
            defer { candidate = new.first }
            if let id = new.first, id == candidate {
                try await SafariBridge.openURL(url, target: .windowID(id, tabInWindow: nil))
                return
            }
        }
    }
}
