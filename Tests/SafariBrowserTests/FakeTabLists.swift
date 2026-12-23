import Foundation
@testable import SafariBrowser

/// #265: `readTabs` reads a window's tabs with one script, `SafariBridge.tabListsScript(windowRef:)`, which
/// answers `{urls, names}` in AppleScript source form. Before, it ran `count of tabs of <ref>`, then
/// `get name of tab i of <ref>` and `get URL of tab i of <ref>` for every tab, and many fakes model Safari by
/// answering those reads. `perTab(_:)` wraps such a fake: it answers the one script from what the fake answers
/// to those reads, so the fake's model (which windows are open, which read fails, when a window closes) stays
/// the one place that answers. The fake then records those reads rather than the script: they are the reads
/// the script makes one tab at a time in its fallback, asked of the same Safari state.
enum FakeTabLists {

    /// The window reference a `tabListsScript` reads, or `nil` for any other script.
    static func windowRef(in script: String) -> String? {
        guard script.contains("return {urls, names}"),
              let range = script.range(of: "set tabCount to count of tabs of ") else { return nil }
        return String(script[range.upperBound...].prefix { $0 != "\n" })
    }

    /// What `tabListsScript` answers for a window whose tabs have these URLs and titles.
    static func sourceForm(urls: [String], titles: [String]) -> String {
        "{{" + urls.map(FakeEnumeration.quote).joined(separator: ", ") + "}, {"
            + titles.map(FakeEnumeration.quote).joined(separator: ", ") + "}}"
    }

    /// The scripts `readTabs` ran before #265, byte for byte.
    static func countScript(_ windowRef: String) -> String {
        """
        tell application "Safari"
            if (count of windows) = 0 then
                return "0"
            end if
            count of tabs of \(windowRef)
        end tell
        """
    }

    static func nameScript(tab: Int, _ windowRef: String) -> String {
        """
        tell application "Safari"
            get name of tab \(tab) of \(windowRef)
        end tell
        """
    }

    static func urlScript(tab: Int, _ windowRef: String) -> String {
        """
        tell application "Safari"
            get URL of tab \(tab) of \(windowRef)
        end tell
        """
    }

    /// A runner that answers `tabListsScript` from `inner`'s answers to the per-tab reads, in the order
    /// `readTabs` made them before #265, and passes every other script to `inner`.
    static func perTab(_ inner: @escaping DaemonRequestContext.AppleScriptRunner) -> DaemonRequestContext.AppleScriptRunner {
        return { script in
            guard let ref = windowRef(in: script) else { return try await inner(script) }
            let countText = try await inner(countScript(ref))
            let count = Int(countText.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
            var urls: [String] = [], titles: [String] = []
            if count > 0 {
                for tab in 1...count {
                    titles.append(try await inner(nameScript(tab: tab, ref)))
                    urls.append(try await inner(urlScript(tab: tab, ref)))
                }
            }
            return sourceForm(urls: urls, titles: titles)
        }
    }
}
