import AppKit
import ApplicationServices
import Foundation

@_silgen_name("_AXUIElementGetWindow")
private func dialogProbeWindowID(_ element: AXUIElement, _ id: UnsafeMutablePointer<CGWindowID>) -> AXError

/// A provider is constructed and used on one probe worker. Its nodes never
/// leave that worker; only the Sendable verdict crosses back to the caller. What
/// `BlockingDialog.Identity` holds can be compared there, and not taken out.
protocol DialogProbeProvider: Sendable {
    associatedtype Node: Hashable
    func windows(timeout: Float) throws -> [Node]
    func windowID(_ node: Node, timeout: Float) throws -> Int
    func role(_ node: Node, timeout: Float) throws -> String
    func subrole(_ node: Node, timeout: Float) throws -> String?
    func children(_ node: Node, timeout: Float) throws -> [Node]
    func valueIsSettable(_ node: Node, timeout: Float) throws -> Bool?
    func text(_ node: Node, timeout: Float) throws -> String?
    func buttonTitle(_ node: Node, timeout: Float) throws -> String?
    /// The button that a dialog itself names as the one that cancels it, nil when it names none. The print panel gives
    /// it while its own buttons cannot be read (#339).
    func cancelButton(_ node: Node, timeout: Float) throws -> Node?
    /// `AXIdentifier`, which is the same in every language.
    func identifier(_ node: Node, timeout: Float) throws -> String?
}

enum DialogProbeReadError: Error { case unavailable, accessibilityDenied }

final class BoundedDialogProbe: @unchecked Sendable {
    static let shared = BoundedDialogProbe(worker: .shared) { AXDialogProbeProvider() }

    /// How many levels below the window are looked at. The page and its scroll bars are at level 6 of a plain window (Safari
    /// 27.4: window, split group, tab group, group, group, scroll area, web area), so with a limit of 5 no window was ever
    /// read whole (#187). The page is not entered. The same limit as `DialogTreeScanner` has.
    static let maxDepth = 8
    /// These levels are looked at before anything below them, wherever it is. A side bar with many rows is before the page
    /// in the tree: read to its last level first, it would use up the nodes or the time, and a dialog at level 3 that a look
    /// at five levels finds would be missed.
    private static let firstLevels = 5
    /// How many levels below a dialog its text and buttons are read from. Further down a save panel has the names of files.
    private static let maxDetailDepth = 5

    private struct Budget: Sendable {
        let deadline: DispatchTime

        func remaining() throws -> Float {
            let now = DispatchTime.now().uptimeNanoseconds
            guard now < deadline.uptimeNanoseconds else { throw DialogProbeReadError.unavailable }
            return Float(Double(deadline.uptimeNanoseconds - now) / 1_000_000_000)
        }
    }

    private let worker: BoundedAXWorker
    private let waitBudget: TimeInterval
    private let inspect: @Sendable (Int, Budget) -> BlockingDialogState

    init<P: DialogProbeProvider>(
        waitBudget: TimeInterval = 0.095,
        maxDepth: Int = BoundedDialogProbe.maxDepth,
        maxNodes: Int = 128,
        worker: BoundedAXWorker = BoundedAXWorker(),
        provider: @escaping @Sendable () -> P
    ) {
        // Keep the production ceiling even when a caller supplies a larger
        // test budget. Invalid inputs use the regular finite budget.
        self.worker = worker
        self.waitBudget = waitBudget.isFinite && waitBudget > 0 ? min(waitBudget, 0.095) : 0.095
        self.inspect = { windowID, budget in
            Self.inspect(provider: provider(), windowID: windowID, budget: budget,
                         maxDepth: max(0, maxDepth), maxNodes: max(1, maxNodes))
        }
    }

    func check(windowKey: BlockingDialogGate.WindowKey, budget: TimeInterval = 0.1) -> BlockingDialogState {
        guard budget.isFinite, budget > 0 else { return .unprobed }
        let windowID: Int
        if case .id(let id) = windowKey, id > 0 { windowID = id }
        else { windowID = 0 }
        return worker.run(budget: min(waitBudget, budget), fallback: .unprobed) { [self] deadline in
            inspect(windowID, Budget(deadline: deadline))
        }
    }

    private static func inspect<P: DialogProbeProvider>(
        provider: P, windowID: Int, budget: Budget, maxDepth: Int, maxNodes: Int
    ) -> BlockingDialogState {
        do {
            let windows = try provider.windows(timeout: budget.remaining())
            if windows.isEmpty {
                // No positional target could be resolved: Safari has no visible
                // window evidence. A known ID missing from AX is still unknown.
                return windowID > 0 ? .unprobed : .clear
            }
            guard windowID > 0 else { return .unprobed }
            var target: P.Node?
            // A failed ID read cannot identify a window, but does not prevent
            // an exact positive ID later in the list from being identified.
            for window in windows.prefix(maxNodes) {
                if let id = try? provider.windowID(window, timeout: budget.remaining()),
                   id == windowID {
                    target = window
                    break
                }
            }
            guard let target else { return .unprobed }

            // Each entry carries the role path above it, for the debug line only.
            var pending: [(P.Node, Int, [String])] = [(target, 0, [])]
            // What is below the first levels, for when `pending` is done.
            var deeper: [(P.Node, Int, [String])] = []
            var inspected = 0
            var incomplete = false
            // Follow the first window-content path before sibling tab strips.
            // Breadth first visits every tab button before a depth-3 dialog in
            // Safari's content group, exhausting the budget on busy windows.
            while inspected < maxNodes, let (node, depth, ancestors) = pending.popLast() ?? deeper.popLast() {
                inspected += 1
                do {
                    let role = try provider.role(node, timeout: budget.remaining())
                    // Page ARIA dialogs are web content, not native UI that
                    // suspends JavaScript. Do not traverse into the WebArea.
                    if role == "AXWebArea" { continue }
                    // Checked before the dialog test: chrome is never a dialog (#328).
                    if DialogCandidate.isChromeRole(role) { continue }
                    let subrole = try provider.subrole(node, timeout: budget.remaining())
                    if DialogCandidate.isWindowChrome(role: role, subrole: subrole) || DialogCandidate.isDocument(role: role, subrole: subrole) { continue }
                    let path = ancestors + [DialogCandidate.pathLabel(role: role, subrole: subrole)]
                    // The target is a browser window; on Safari 27.2 a JavaScript
                    // dialog appears below it, never as the window itself. #326 saw
                    // an unrelated web page window report subrole AXDialog; reading
                    // a whole window as a dialog collects chrome text and buttons —
                    // one possible shape of #328, not a confirmed cause.
                    if depth > 0 && DialogCandidate.isDialog(role: role, subrole: subrole) {
                        let found = details(of: node, provider: provider, budget: budget, maxNodes: maxNodes)
                        return .present(.init(message: found.message, buttons: found.buttons, path: path))
                    }
                    let children = try provider.children(node, timeout: budget.remaining())
                    if depth >= maxDepth {
                        incomplete = incomplete || !children.isEmpty
                    } else {
                        let isDeeper = depth >= firstLevels
                        // What is deeper takes no room from the first levels.
                        let room = max(0, maxNodes - inspected - pending.count - (isDeeper ? deeper.count : 0))
                        if children.count > room { incomplete = true }
                        let kept = Array(children.prefix(room))
                        let ordered = depth == 0 ? NativePanel.sheetsFirst(kept, remaining: budget.remaining) { try? provider.role($0, timeout: $1) } : kept
                        let next = ordered.reversed().map { ($0, depth + 1, path) }
                        if isDeeper { deeper += next } else { pending += next }
                    }
                } catch {
                    incomplete = true
                }
            }
            return incomplete || !pending.isEmpty || !deeper.isEmpty ? .unprobed : .clear
        } catch DialogProbeReadError.accessibilityDenied {
            return .accessibilityDenied
        } catch {
            return .unprobed
        }
    }

    private static func details<P: DialogProbeProvider>(
        of dialog: P.Node, provider: P, budget: Budget, maxNodes: Int
    ) -> SafariBridge.BlockingDialog {
        // One whose identifier cannot be read may have the person's files in it.
        var hasLists = true
        do {
            let identifier = try provider.identifier(dialog, timeout: budget.remaining() / 4)
            let panel = identifier.flatMap(NativePanel.init(rawValue:))
            hasLists = panel?.hasLists == true
            // The panel that saves a PDF is a sheet of the one that prints, and has the person's files in it (#302).
            if panel == .print {
                let over = try provider.children(dialog, timeout: budget.remaining() / 4).filter { try provider.role($0, timeout: budget.remaining() / 4) == "AXSheet" }
                if over.count == 1, try provider.identifier(over[0], timeout: budget.remaining() / 4) == NativePanel.save.rawValue {
                    return details(of: over[0], provider: provider, budget: budget, maxNodes: maxNodes)
                }
                // Something else is over it, and may have names of the person in it.
                if !over.isEmpty { hasLists = true }
            }
        } catch { hasLists = true }
        var pending: [(P.Node, Int)] = [(dialog, 0)]
        var next = 0
        var messages: [String] = []
        var buttons: [String] = []
        while next < pending.count && next < maxNodes {
            let (node, depth) = pending[next]
            next += 1
            // A confirmed dialog remains present if optional details fail.
            let isDeep = hasLists && depth > NativePanel.textDepth
            if let role = try? provider.role(node, timeout: budget.remaining()) {
                if role == "AXWebArea" || (hasLists && NativePanel.lists.contains(role)) { continue }
                // Chrome below the match is not part of the dialog (#328). A tab
                // bar or tab whose subrole cannot be read is left out too: its
                // titles would otherwise be reported as the dialog's text. One
                // with no subrole at all is not chrome and is read as usual.
                if depth > 0 && DialogCandidate.isChromeRole(role) { continue }
                if depth > 0 && DialogCandidate.needsSubroleForChrome(role) {
                    let subrole: String?
                    do { subrole = try provider.subrole(node, timeout: budget.remaining()) } catch { continue }
                    if DialogCandidate.isWindowChrome(role: role, subrole: subrole) { continue }
                }
                if !isDeep, let text = try? DialogMessageText.read(
                    node, role: role, provider: provider, remainingTimeout: budget.remaining), !text.isEmpty {
                    messages.append(text)
                }
                if role == "AXButton", !isDeep,
                   let title = try? provider.buttonTitle(node, timeout: budget.remaining()), !title.isEmpty {
                    buttons.append(title)
                }
            } else if hasLists {
                continue // it may be a list of the person's files
            }
            if depth < maxDetailDepth,
               let children = try? provider.children(node, timeout: budget.remaining()) {
                pending.append(contentsOf: children.prefix(max(0, maxNodes - pending.count))
                    .map { ($0, depth + 1) })
            }
        }
        return SafariBridge.BlockingDialog(
            message: messages.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines),
            buttons: buttons)
    }
}

/// Real AX elements are born on and stay on the worker. Every attribute read
/// and window-ID SPI call first applies that operation's remaining budget.
struct AXDialogProbeProvider: CurrentWindowDialogProvider {
    var session: GUISession = .live
    func currentWindow(deadline: DispatchTime) throws -> CurrentDialogWindow<AXUIElement> {
        guard session.state == .available else { throw DialogProbeReadError.unavailable }
        guard AccessibilityTrust.coversSafari() else { throw DialogProbeReadError.accessibilityDenied }
        let applications = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Safari")
        guard applications.count == 1, let safari = applications.first else {
            throw DialogProbeReadError.unavailable
        }
        let app = AXUIElementCreateApplication(safari.processIdentifier)
        try prepare(app, timeout: CurrentWindowDialogProbe.remaining(deadline))
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXMainWindowAttribute as CFString, &value) == .success,
              let value, CFGetTypeID(value) == AXUIElementGetTypeID() else {
            throw DialogProbeReadError.unavailable
        }
        let window = value as! AXUIElement // type ID validated above
        let id = try windowID(window, timeout: CurrentWindowDialogProbe.remaining(deadline))
        try prepare(window, timeout: CurrentWindowDialogProbe.remaining(deadline))
        var minimized: CFTypeRef?
        let minimizedStatus = AXUIElementCopyAttributeValue(window, kAXMinimizedAttribute as CFString, &minimized)
        let isMinimized: Bool? = minimizedStatus == .success ? minimized.flatMap {
            guard CFGetTypeID($0) == CFBooleanGetTypeID() else { return nil }
            return CFEqual($0, kCFBooleanTrue)
        } : nil
        _ = try CurrentWindowDialogProbe.remaining(deadline)
        let visible = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]]
        let onScreen = visible?.contains { ($0[kCGWindowNumber as String] as? Int) == id } == true
        _ = try CurrentWindowDialogProbe.remaining(deadline)
        return .init(element: window, isOnScreen: onScreen, isMinimized: isMinimized)
    }

    func windows(timeout: Float) throws -> [AXUIElement] {
        guard session.state == .available else { throw DialogProbeReadError.unavailable }
        guard AccessibilityTrust.coversSafari() else { throw DialogProbeReadError.accessibilityDenied }
        guard let safari = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Safari").first
        else { return [] }
        let app = AXUIElementCreateApplication(safari.processIdentifier)
        return try elements(app, attribute: kAXWindowsAttribute as CFString, timeout: timeout)
    }

    func windowID(_ node: AXUIElement, timeout: Float) throws -> Int {
        try prepare(node, timeout: timeout)
        var id: CGWindowID = 0
        guard dialogProbeWindowID(node, &id) == .success, id > 0 else {
            throw DialogProbeReadError.unavailable
        }
        return Int(id)
    }

    func role(_ node: AXUIElement, timeout: Float) throws -> String {
        guard let role = try string(node, attribute: kAXRoleAttribute as CFString, timeout: timeout) else {
            throw DialogProbeReadError.unavailable
        }
        return role
    }

    func subrole(_ node: AXUIElement, timeout: Float) throws -> String? {
        try string(node, attribute: kAXSubroleAttribute as CFString, timeout: timeout)
    }

    func children(_ node: AXUIElement, timeout: Float) throws -> [AXUIElement] {
        try elements(node, attribute: kAXChildrenAttribute as CFString, timeout: timeout, absentIsEmpty: true)
    }

    func valueIsSettable(_ node: AXUIElement, timeout: Float) throws -> Bool? {
        try prepare(node, timeout: timeout)
        var settable: DarwinBoolean = false
        let status = AXUIElementIsAttributeSettable(node, kAXValueAttribute as CFString, &settable)
        if status == .attributeUnsupported || status == .noValue { return nil }
        guard status == .success else { throw DialogProbeReadError.unavailable }
        return settable.boolValue
    }

    func text(_ node: AXUIElement, timeout: Float) throws -> String? {
        try string(node, attribute: kAXValueAttribute as CFString, timeout: timeout)
    }

    func buttonTitle(_ node: AXUIElement, timeout: Float) throws -> String? {
        try string(node, attribute: kAXTitleAttribute as CFString, timeout: timeout)
    }

    func identifier(_ node: AXUIElement, timeout: Float) throws -> String? {
        try string(node, attribute: kAXIdentifierAttribute as CFString, timeout: timeout)
    }

    func cancelButton(_ node: AXUIElement, timeout: Float) throws -> AXUIElement? {
        try prepare(node, timeout: timeout)
        var value: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(node, kAXCancelButtonAttribute as CFString, &value)
        if status == .attributeUnsupported || status == .noValue { return nil }
        guard status == .success, let value, CFGetTypeID(value) == AXUIElementGetTypeID() else {
            throw DialogProbeReadError.unavailable
        }
        return (value as! AXUIElement) // type ID validated above
    }

    private func prepare(_ node: AXUIElement, timeout: Float) throws {
        guard AXUIElementSetMessagingTimeout(node, timeout) == .success else {
            throw DialogProbeReadError.unavailable
        }
    }

    private func string(_ node: AXUIElement, attribute: CFString, timeout: Float) throws -> String? {
        try prepare(node, timeout: timeout)
        var value: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(node, attribute, &value)
        if status == .attributeUnsupported || status == .noValue { return nil }
        guard status == .success, let string = value as? String else { throw DialogProbeReadError.unavailable }
        return string
    }

    private func elements(
        _ node: AXUIElement, attribute: CFString, timeout: Float, absentIsEmpty: Bool = false
    ) throws -> [AXUIElement] {
        try prepare(node, timeout: timeout)
        var value: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(node, attribute, &value)
        if absentIsEmpty && (status == .attributeUnsupported || status == .noValue) { return [] }
        guard status == .success, let items = value as? [AnyObject],
              items.allSatisfy({ CFGetTypeID($0) == AXUIElementGetTypeID() }) else {
            throw DialogProbeReadError.unavailable
        }
        return items.map { $0 as! AXUIElement } // type IDs validated above
    }
}
