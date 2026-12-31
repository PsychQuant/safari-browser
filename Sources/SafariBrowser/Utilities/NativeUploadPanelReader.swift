import AppKit
import ApplicationServices
import Foundation

protocol NativeUploadPanelProvider {
    associatedtype Node
    func isFrontmost() throws -> Bool?
    /// The one in front comes first.
    func windows() throws -> [Node]
    /// The one that gets what is typed.
    func focusedWindow() throws -> Node?
    func windowID(_ node: Node) throws -> Int
    func string(_ node: Node, _ attribute: String) throws -> String?
    func flag(_ node: Node, _ attribute: String) throws -> Bool?
    func elements(_ node: Node, _ attribute: String, limit: Int) throws -> [Node]
    /// Throws when it is too late, or not possible, to press.
    func prepareToPress(_ node: Node) throws
    /// false when it is certain that nothing was pressed.
    func press(_ node: Node) -> Bool
}

/// What the script of the upload asks about Safari's window (#169). It used to ask System Events, which took 70 to 160
/// ms for each question, some fifty times in an upload; the accessibility API answers all of them in less than one.
/// The questions are a closed list: "front", "first", "sheets", "nested" and "button". Whatever cannot be read is
/// "UNKNOWN", on which the script stops.
enum NativeUploadPanelReader {
    static let unknown = "UNKNOWN"
    static let titles: Set = ["Open", "Upload", "打開", "開啟", "上傳"]

    static func answer<P: NativeUploadPanelProvider>(_ question: String, provider: P, windowID: Int) -> String {
        do {
            switch question {
            case "front":
                guard let front = try provider.isFrontmost() else { return unknown }
                return front ? "YES" : "NO"
            case "first":
                // Safari shows a small panel without a title in front of its window now and then. It takes no typing, so
                // it is passed over. A panel that does take it, such as a question to the person, is the first one.
                let focused = try provider.focusedWindow().map(provider.windowID)
                for window in try provider.windows() {
                    let id = try provider.windowID(window)
                    if id != windowID, let focused, id != focused, try provider.string(window, "AXSubrole") != "AXStandardWindow" { continue }
                    return id == windowID ? "YES" : "NO"
                }
                return unknown
            case "sheets": return try sheets(provider, windowID).map { String($0.count) } ?? unknown
            case "nested":
                guard let sheets = try sheets(provider, windowID) else { return unknown }
                return try sheets.contains { try !children($0, provider, role: "AXSheet").isEmpty } ? "YES" : "NO"
            case "button":
                switch try button(provider, windowID) {
                case .one(_, let title): return title
                case .disabled: return "DISABLED"
                case .none: return "NONE"
                case .noDialog: return unknown
                }
            default: return unknown
            }
        } catch { return unknown }
    }

    /// Presses the button with the title that "button" answered, after `isAllowed` said so right before it. A press that
    /// Safari does not confirm may have been taken, so it counts as one and is never repeated: the page says what came of it.
    /// "UNREAD" when the button or the dialog did not answer: nothing was pressed then.
    static func press<P: NativeUploadPanelProvider>(_ title: String, provider: P, windowID: Int, isAllowed: () -> Bool) -> String {
        guard let found = try? button(provider, windowID) else { return "UNREAD" }
        if case .noDialog = found { return "UNREAD" }
        guard case .one(let node, title) = found else { return "REFUSED" }
        guard (try? provider.prepareToPress(node)) != nil else { return "UNREAD" }
        return isAllowed() && provider.press(node) ? "PRESSED" : "REFUSED"
    }

    private enum Button<Node> { case one(Node, String), disabled, none, noDialog }

    /// nil when there is not exactly one window with this id.
    private static func sheets<P: NativeUploadPanelProvider>(_ provider: P, _ windowID: Int) throws -> [P.Node]? {
        let windows = try provider.windows().filter { try provider.windowID($0) == windowID }
        return windows.count == 1 ? try children(windows[0], provider, role: "AXSheet") : nil
    }

    private static func children<P: NativeUploadPanelProvider>(_ node: P.Node, _ provider: P, role: String) throws -> [P.Node] {
        try provider.elements(node, "AXChildren", limit: 64).filter { try provider.string($0, "AXRole") == role }
    }

    /// In the one dialog of the window, or in a split group right in it.
    private static func button<P: NativeUploadPanelProvider>(_ provider: P, _ windowID: Int) throws -> Button<P.Node> {
        guard let sheets = try sheets(provider, windowID), sheets.count == 1,
              try children(sheets[0], provider, role: "AXSheet").isEmpty else { return .noDialog }
        let places = [sheets[0]] + (try children(sheets[0], provider, role: "AXSplitGroup"))
        var found: [(P.Node, String)] = []
        for button in try places.flatMap({ try children($0, provider, role: "AXButton") }) {
            if let title = try provider.string(button, "AXTitle"), titles.contains(where: { $0.utf8.elementsEqual(title.utf8) }) { found.append((button, title)) }
        }
        guard found.count == 1 else { return .none }
        switch try provider.flag(found[0].0, "AXEnabled") {
        case true?: return .one(found[0].0, found[0].1)
        case false?: return .disabled
        case nil: return .noDialog
        }
    }
}

extension NativeUploadPanelReader {
    /// Each question has this long at most, and never longer than the upload.
    static let limit: TimeInterval = 0.8

    /// `cannotComplete` is also said of a press that was taken.
    static func canBeTaken(_ status: AXError) -> Bool { status == .success || status == .cannotComplete }

    /// Read on the thread of the script, and not on the bounded worker: a press that starts there after the wait for it
    /// ended would come after the script was told that nothing was pressed. Each read has the time that is left as its limit.
    static func answer(_ question: String, windowID: Int, deadlineUptime: Double) -> String {
        guard let provider = live(deadlineUptime) else { return unknown }
        return answer(question, provider: provider, windowID: windowID)
    }

    static func press(_ title: String, windowID: Int, deadlineUptime: Double, isAllowed: () -> Bool) -> String {
        guard let provider = live(deadlineUptime) else { return "REFUSED" }
        return press(title, provider: provider, windowID: windowID, isAllowed: isAllowed)
    }

    private static func live(_ deadlineUptime: Double) -> NativeSelectionAXProvider? {
        let left = min(limit, deadlineUptime - ProcessInfo.processInfo.systemUptime)
        return left > 0 ? try? NativeSelectionAXProvider(deadline: .now() + left, mustBeInFront: false) : nil
    }
}

extension NativeSelectionAXProvider: NativeUploadPanelProvider {
    /// Asked of Safari itself: what `NSRunningApplication` says is as old as the last turn of the run loop.
    func isFrontmost() throws -> Bool? { try flag(root, kAXFrontmostAttribute) }
    func focusedWindow() throws -> AXUIElement? {
        guard let value = try value(root, kAXFocusedWindowAttribute) else { return nil }
        return CFGetTypeID(value) == AXUIElementGetTypeID() ? unsafeDowncast(value, to: AXUIElement.self) : nil
    }
    func flag(_ node: AXUIElement, _ attribute: String) throws -> Bool? {
        guard let value = try value(node, attribute) else { return nil }
        return CFGetTypeID(value) == CFBooleanGetTypeID() ? CFEqual(value, kCFBooleanTrue) : nil
    }
    func prepareToPress(_ node: AXUIElement) throws { try prepare(node) }
    func press(_ node: AXUIElement) -> Bool {
        NativeUploadPanelReader.canBeTaken(AXUIElementPerformAction(node, kAXPressAction as CFString))
    }
}
