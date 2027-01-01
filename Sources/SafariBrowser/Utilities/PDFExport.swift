import AppKit
import ApplicationServices

/// "Export as PDF…" in the menu of Safari, which is in the panel of no page (#102). Everything has an identifier that is the
/// same in every language (measured on macOS 27.4), and is done by an action of Accessibility: no key is pressed, and the
/// clipboard is not used. Safari takes that item only while it is in front. So it comes to the front for the press, and the
/// panel is answered behind whatever is in front then.
protocol ExportMenuControls: PrintPanelControls {
    /// nil when the menu has none.
    func exportItem() throws -> Node?
    func isEnabled(_ node: Node) throws -> Bool
    /// The window of Safari that an item of its menu acts on.
    func focusedWindowID() throws -> Int?
}

/// The page that is exported.
struct ExportedPage: Equatable {
    let windowID: Int, address: String

    /// The two lines that the script of `pdf` answers.
    init?(_ answer: String) {
        let lines = answer.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        guard lines.count == 2, let id = Int(lines[0]) else { return nil }
        (windowID, address) = (id, lines[1])
    }
}

extension PrintPanelPDF where P: ExportMenuControls {
    /// Asks for the panel that saves. This is the one step that needs Safari in front.
    func openExport() async throws {
        guard let item = try await shown(3, every: 0.02, { (p) -> P.Node? in
            guard try sheets(p, window(p)).isEmpty else { throw PrintPanelFailure.inTheWay }
            guard let item = try p.exportItem(), try p.isEnabled(item), try p.focusedWindowID() == windowID else { return nil }
            return item
        }), act(.press, item) else { throw PrintPanelFailure.noExport }
    }

    /// Answers the panel. Unlike the one over the panel that prints, it adds no extension to the name (measured).
    func confirmExport(check: () async throws -> Void) async throws {
        var wasSeen = false
        do {
            guard let save = try await shown(Self.step * 2, { p in try saving(p, over: window(p)) }) else { throw PrintPanelFailure.noSavePanel }
            wasSeen = true
            try await fill(save, with: name + ".pdf", check: check)
        } catch {
            // One that was not seen can still open, here or over a window that came between. So it is waited for, and named.
            if await stays(for: wasSeen ? 0 : 2, isExportClosed), wasSeen { throw error }
            throw PrintPanelFailure.exportLeftOpen((error as? PrintPanelFailure) ?? .unread)
        }
    }

    /// Looks once, and cancels the panel that saves when it is there.
    private func isExportClosed() -> Bool {
        guard let p = try? controls(1), let window = try? window(p), let open = try? sheets(p, window) else { return false }
        if let save = try? saving(p, over: window), let cancel = try? one(p, in: save, "AXButton", "AXIdentifier", NativePanel.cancelButton) {
            _ = p.perform(.press, cancel)
        }
        return open.isEmpty
    }
}

/// What was in front before Safari came there.
enum FrontApplication {
    static let script = "POSIX path of (path to frontmost application)"

    /// Gives the front back, unless Safari was there before, or somebody has taken it from Safari since. false: Safari stays.
    static func giveBack(_ path: String) async -> Bool {
        let url = URL(fileURLWithPath: path).standardizedFileURL, id = Bundle(url: url)?.bundleIdentifier
        return await giveBack(toSafari: id == safari, isSafariInFront: { isSafariInFront }) {
            let apps = id.map(NSRunningApplication.runningApplications(withBundleIdentifier:)) ?? []
            (apps.first { $0.bundleURL?.standardizedFileURL == url } ?? apps.first)?.activate()
        }
    }
    static func giveBack(toSafari: Bool, isSafariInFront: () -> Bool, activate: () -> Void) async -> Bool {
        if toSafari { return true }
        for _ in 0..<2 where isSafariInFront() {
            activate()
            for _ in 0..<20 where isSafariInFront() {
                // Also when the command was stopped.
                do { try await Task.sleep(nanoseconds: 25_000_000) } catch { usleep(25_000) }
            }
        }
        return !isSafariInFront()
    }
    private static let safari = "com.apple.Safari"
    /// Asked anew each time: what one object says is not kept up to date without a run loop.
    private static var isSafariInFront: Bool { NSRunningApplication.runningApplications(withBundleIdentifier: safari).contains(where: \.isActive) }
}

extension PrintPanelAXControls: ExportMenuControls {
    func exportItem() throws -> AXUIElement? {
        guard let bar = try element(ax.root, kAXMenuBarAttribute) else { return nil }
        for title in try children(bar) {
            for menu in try children(title) {
                if let item = try children(menu).first(where: { try string($0, kAXIdentifierAttribute) == "ExportAsPDF" }) { return item }
            }
        }
        return nil
    }
    func isEnabled(_ node: AXUIElement) throws -> Bool { try ax.value(node, kAXEnabledAttribute) as? Bool == true }
    func focusedWindowID() throws -> Int? { try element(ax.root, kAXFocusedWindowAttribute).map(windowID) }
    private func element(_ node: AXUIElement, _ attribute: String) throws -> AXUIElement? {
        guard let value = try ax.value(node, attribute), CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }
}
