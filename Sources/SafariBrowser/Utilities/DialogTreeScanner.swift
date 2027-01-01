import Foundation

struct CapturedDialog<Node> {
    let windowID: Int
    let element: Node
    let dialog: SafariBridge.BlockingDialog
    let buttons: [(element: Node, title: String)]
    /// The button that the dialog names as the one that cancels it (#339).
    var cancel: Node?
    /// Whether it is a listed window itself. After an incomplete look that can be a page window (#333).
    var isWindow = false
}
struct DialogTreeSnapshot<Node> {
    var candidates: [CapturedDialog<Node>] = []
    var observedWindowIDs: Set<Int> = []
    var isComplete = true
    var accessibilityDenied = false
    /// The windows that report a dialog subrole and were seen to be browser windows.
    var browserWindowIDs: Set<Int> = []
    /// The windows of which something could not be read (#386). A window whose id could not be read is not here.
    var unreadWindowIDs: Set<Int> = []
}
/// What a scan goes by to tell nodes apart, asked once for each node: a window is judged first and walked after it, and
/// a second answer could differ from the one it was judged by (#333). A failure is kept as well.
private final class ReadOnce<P: DialogProbeProvider> {
    let provider: P
    private var roles: [P.Node: Result<String, any Error>] = [:]
    private var subroles: [P.Node: Result<String?, any Error>] = [:]
    private var lists: [P.Node: Result<[P.Node], any Error>] = [:]

    init(_ provider: P) { self.provider = provider }

    // Without time nothing was asked, so nothing is kept: `timeout` throws before the read.
    func role(_ node: P.Node, timeout: @autoclosure () throws -> Float) throws -> String {
        try once(node, in: &roles, timeout: timeout) { try provider.role(node, timeout: $0) }
    }
    /// The role, when it is known or comes within this short time. That it did not is no answer, so it is not kept.
    func quickRole(_ node: P.Node, timeout: Float) -> String? {
        if let answer = roles[node] { return try? answer.get() }
        guard let role = try? provider.role(node, timeout: timeout) else { return nil }
        roles[node] = .success(role)
        return role
    }
    func subrole(_ node: P.Node, timeout: @autoclosure () throws -> Float) throws -> String? {
        try once(node, in: &subroles, timeout: timeout) { try provider.subrole(node, timeout: $0) }
    }
    func children(_ node: P.Node, timeout: @autoclosure () throws -> Float) throws -> [P.Node] {
        try once(node, in: &lists, timeout: timeout) { try provider.children(node, timeout: $0) }
    }
    private func once<V>(
        _ node: P.Node, in known: inout [P.Node: Result<V, any Error>], timeout: () throws -> Float, read: (Float) throws -> V
    ) throws -> V {
        if let answer = known[node] { return try answer.get() }
        let seconds = try timeout()
        let answer = Result { try read(seconds) }
        known[node] = answer
        return try answer.get()
    }
}

struct DialogTreeScanner<P: DialogProbeProvider> {
    /// A test provider can charge a read its exact allowance without sleeping on the host.
    var scanNow: @Sendable () -> DispatchTime = { .now() }
    var maxWindows = 64
    var maxNodes = 512
    var maxDepth = 8
    var maxDetailNodes = 256
    var maxDetailDepth = 6
    /// Whether a window that does not answer leaves time for the ones behind it. Then no read can use all that is left,
    /// and the windows that were not read whole in their share are looked at once more with the time that is left.
    var sharesTimeBetweenWindows = false
    /// A look that shares the time says what was seen, and no press goes by it: it leaves out a window that is not in
    /// `targetWindowIDs`, and a scan that does not share it validates the ids of all of them first.
    func scan(provider: P, deadline: DispatchTime, roots: [P.Node]? = nil, targetWindowIDs: Set<Int>? = nil) -> DialogTreeSnapshot<P.Node> {
        var snapshot = DialogTreeSnapshot<P.Node>()
        do {
            let windows = try roots ?? provider.windows(timeout: remaining(deadline))
            let limit = max(0, maxWindows)
            // A scope narrows tree traversal, never identity validation. Do not
            // silently select the first matching ID from a truncated inventory.
            if let targetWindowIDs, !sharesTimeBetweenWindows {
                guard !targetWindowIDs.isEmpty, targetWindowIDs.allSatisfy({ $0 > 0 }), windows.count <= limit else {
                    snapshot.isComplete = false
                    return snapshot
                }
                var identifiers = Set<Int>()
                var targets: [(window: P.Node, id: Int)] = []
                for window in windows {
                    let id = try provider.windowID(window, timeout: remaining(deadline))
                    guard id > 0, identifiers.insert(id).inserted else {
                        snapshot.isComplete = false
                        return snapshot
                    }
                    if targetWindowIDs.contains(id) { targets.append((window, id)) }
                }
                guard targets.count == targetWindowIDs.count else {
                    snapshot.isComplete = false
                    return snapshot
                }
                var visited = Set<P.Node>()
                let reads = ReadOnce(provider)
                for (window, id) in targets {
                    snapshot.observedWindowIDs.insert(id)
                    inspectWindow(window, id: id, reads: reads, deadline: deadline, snapshot: &snapshot, visited: &visited)
                    guard try provider.windowID(window, timeout: remaining(deadline)) == id else {
                        snapshot.isComplete = false
                        return snapshot
                    }
                }
                if scanNow().uptimeNanoseconds >= deadline.uptimeNanoseconds {
                    snapshot.isComplete = false
                }
                return snapshot
            }
            if windows.count > limit { snapshot.isComplete = false }
            if sharesTimeBetweenWindows {
                scanInShares(Array(windows.prefix(limit)), only: targetWindowIDs, provider: provider, deadline: deadline, snapshot: &snapshot)
                return snapshot
            }
            var identifiers = Set<Int>()
            var visited = Set<P.Node>()
            let reads = ReadOnce(provider)
            for window in windows.prefix(limit) {
                do {
                    let id = try provider.windowID(window, timeout: remaining(deadline))
                    guard id > 0, identifiers.insert(id).inserted else {
                        snapshot.isComplete = false
                        continue
                    }
                    snapshot.observedWindowIDs.insert(id)
                    inspectWindow(
                        window, id: id, reads: reads, deadline: deadline,
                        snapshot: &snapshot, visited: &visited)
                } catch { snapshot.isComplete = false }
            }
            if scanNow().uptimeNanoseconds >= deadline.uptimeNanoseconds { snapshot.isComplete = false }
        } catch DialogProbeReadError.accessibilityDenied {
            snapshot.accessibilityDenied = true
            snapshot.isComplete = false
        } catch { snapshot.isComplete = false }
        return snapshot
    }

    /// #489: twenty windows leave 36 ms for each, and a window can need more. So this goes over them twice. The first
    /// time each has the same share, also the last one, and what the others left is for the second time.
    private func scanInShares(
        _ windows: [P.Node], only: Set<Int>?, provider: P, deadline: DispatchTime, snapshot: inout DialogTreeSnapshot<P.Node>
    ) {
        var found: [P.Node: DialogTreeSnapshot<P.Node>] = [:]
        var browsers = Set<P.Node>()
        var todo = windows
        let share = Double((try? remaining(deadline)) ?? 0) / Double(max(windows.count, 1))
        for second in [false, true] {
            for (index, window) in todo.enumerated() {
                var seen = DialogTreeSnapshot<P.Node>()
                do {
                    let left = Double(try remaining(deadline))
                    let end = scanNow() + (second ? left / Double(todo.count - index) : min(share, left))
                    let id = try provider.windowID(window, timeout: remaining(end))
                    guard id > 0 else { throw DialogProbeReadError.unavailable }
                    if let only, !only.contains(id) {
                        found[window] = seen
                        continue
                    }
                    seen.observedWindowIDs.insert(id)
                    // A failed read is kept, so each time over has reads of its own.
                    var visited = Set<P.Node>()
                    inspectWindow(window, id: id, reads: ReadOnce(provider), deadline: end, snapshot: &seen, visited: &visited)
                } catch { seen.isComplete = false }
                // Its toolbar could be read only one of the two times. A browser window is no dialog, whatever the other
                // time made of it; a sheet that was seen in it stays (#553).
                if !seen.browserWindowIDs.isEmpty { browsers.insert(window) }
                if browsers.contains(window) {
                    seen.candidates.removeAll { $0.element == window }
                    found[window]?.candidates.removeAll { $0.element == window }
                }
                // What was seen the first time stays when the second one sees less.
                if seen.isComplete || (found[window]?.candidates.count ?? 0) <= seen.candidates.count { found[window] = seen }
            }
            todo = windows.filter { found[$0]?.isComplete != true }
        }
        var elements = Set<P.Node>()
        for window in windows {
            guard let seen = found[window] else { continue }
            if !seen.isComplete || !snapshot.observedWindowIDs.isDisjoint(with: seen.observedWindowIDs) { snapshot.isComplete = false }
            snapshot.observedWindowIDs.formUnion(seen.observedWindowIDs)
            snapshot.unreadWindowIDs.formUnion(seen.unreadWindowIDs)
            // One that two windows list counts once, and then it is not known which of them has it.
            for candidate in seen.candidates {
                if elements.insert(candidate.element).inserted { snapshot.candidates.append(candidate) } else { snapshot.isComplete = false }
            }
        }
        if let only, !only.isSubset(of: snapshot.observedWindowIDs) { snapshot.isComplete = false }
        if scanNow().uptimeNanoseconds >= deadline.uptimeNanoseconds { snapshot.isComplete = false }
    }

    private func remaining(_ deadline: DispatchTime) throws -> Float {
        let now = scanNow().uptimeNanoseconds
        guard now < deadline.uptimeNanoseconds else { throw DialogProbeReadError.unavailable }
        // Share the overall deadline. A separate 40ms cap made readable
        // Safari windows fail while hundreds of milliseconds remained.
        return Float(Double(deadline.uptimeNanoseconds - now) / 1_000_000_000)
    }

    private func isDialog(role: String, subrole: String?) -> Bool {
        role == "AXSheet" || role == "AXDialog" || subrole == "AXDialog" || subrole == "AXSystemDialog"
    }

    /// #333: whether a window that reports a dialog subrole is a browser window: one of its own children is a toolbar
    /// or a tab bar. A child that cannot be read leaves this open: the window then stays a candidate and the answer is
    /// incomplete, so that no dialog is missed and nothing is pressed on a guess. Half of the time that is left goes
    /// to this at most, so that a slow child leaves time for the sheet next to it.
    private func isBrowserWindow(_ window: P.Node, reads: ReadOnce<P>, half: DispatchTime) -> (browser: Bool, complete: Bool) {
        var complete = true
        do {
            let children = try reads.children(window, timeout: remaining(half))
            if children.count > max(0, maxNodes) { complete = false }
            for child in children.prefix(max(0, maxNodes)) {
                do {
                    let role = try reads.role(child, timeout: remaining(half))
                    if DialogCandidate.isChromeRole(role) { return (true, complete) }
                    guard role == DialogCandidate.tabBar.role else { continue }
                    if try reads.subrole(child, timeout: remaining(half)) == DialogCandidate.tabBar.subrole { return (true, complete) }
                } catch { complete = false }
            }
        } catch { complete = false }
        return (false, complete)
    }

    /// While Caps Lock is on and the address field has the cursor, macOS shows its indicator there, in a window that belongs
    /// to Safari and has the subrole of a dialog (#604). It is known by its one child. When that cannot be read, it is
    /// judged like any other window.
    private func isCapsLockIndicator(_ window: P.Node, reads: ReadOnce<P>, half: DispatchTime) -> Bool {
        guard let children = try? reads.children(window, timeout: remaining(half)), children.count == 1,
              (try? reads.role(children[0], timeout: remaining(half))) == "AXButton" else { return false }
        return (try? reads.provider.identifier(children[0], timeout: min(remaining(half) / 4, 0.1))) == "Capslock"
    }

    private func inspectWindow(
        _ window: P.Node, id: Int, reads: ReadOnce<P>, deadline: DispatchTime,
        snapshot: inout DialogTreeSnapshot<P.Node>, visited: inout Set<P.Node>
    ) {
        let before = snapshot.isComplete
        snapshot.isComplete = true
        defer {
            if !snapshot.isComplete { snapshot.unreadWindowIDs.insert(id) }
            snapshot.isComplete = snapshot.isComplete && before
        }
        var pending: [(P.Node, Int)] = [(window, 0)]
        var inspected = 0
        // A panel over the window, read whole, has to be answered before anything behind it. So the page is not asked then:
        // while Safari prints, it does not answer (#386). The children of the window still are, for a second sheet.
        var isBehindPanel = false
        while !pending.isEmpty && inspected < max(0, maxNodes) {
            let (node, depth) = pending.removeLast()
            inspected += 1
            if isBehindPanel && depth > 1 { continue }
            guard visited.insert(node).inserted else {
                snapshot.isComplete = false
                continue
            }
            do {
                let role = try reads.role(node, timeout: remaining(deadline))
                if depth == 0 && role != "AXWindow" {
                    snapshot.isComplete = false
                    continue
                }
                if role == "AXWebArea" { continue }
                // The toolbar of a listed window is no dialog, whatever subrole either of them has: it is not asked.
                let toolbar = depth == 1 && DialogCandidate.isChromeRole(role)
                let subrole = toolbar ? nil : try reads.subrole(node, timeout: remaining(deadline))
                if DialogCandidate.isDocument(role: role, subrole: subrole) { continue }
                var dialog = !toolbar && isDialog(role: role, subrole: subrole)
                if dialog, depth == 0 {
                    let half = scanNow() + Double(try remaining(deadline)) / 2
                    if isCapsLockIndicator(node, reads: reads, half: half) { continue }
                    let window = isBrowserWindow(node, reads: reads, half: half)
                    dialog = !window.browser
                    if window.browser { snapshot.browserWindowIDs.insert(id) }
                    if !window.complete { snapshot.isComplete = false }
                }
                if dialog {
                    let detail = details(node, isWindow: depth == 0, id: id, reads: reads, deadline: deadline, visited: &visited)
                    if detail.browser { snapshot.browserWindowIDs.insert(id) }
                    for candidate in [detail.candidate] + detail.nested {
                        if snapshot.candidates.contains(where: { $0.element == candidate.element }) {
                            snapshot.isComplete = false
                        } else {
                            snapshot.candidates.append(candidate)
                        }
                    }
                    snapshot.isComplete = snapshot.isComplete && detail.complete
                    if depth == 1, role == "AXSheet", detail.complete, detail.candidate.dialog.isPanel { isBehindPanel = true }
                    continue
                }
                if isBehindPanel { continue }
                let children = try reads.children(node, timeout: remaining(deadline))
                if depth >= max(0, maxDepth) {
                    if !children.isEmpty { snapshot.isComplete = false }
                } else {
                    let room = max(0, maxNodes - inspected - pending.count)
                    if children.count > room { snapshot.isComplete = false }
                    var next = Array(children.prefix(room))
                    if depth == 0 { next = NativePanel.sheetsFirst(next, scanNow: scanNow, remaining: { try remaining(deadline) }, role: reads.quickRole) }
                    pending.append(contentsOf: next.reversed().map { ($0, depth + 1) })
                }
            } catch { snapshot.isComplete = false }
        }
        if !pending.isEmpty { snapshot.isComplete = false }
    }

    private func details(
        _ element: P.Node, isWindow: Bool, id: Int, reads: ReadOnce<P>, deadline: DispatchTime, visited: inout Set<P.Node>
    ) -> (candidate: CapturedDialog<P.Node>, nested: [CapturedDialog<P.Node>], complete: Bool, browser: Bool) {
        var pending: [(P.Node, Int)] = [(element, 0)]
        var inspected = 0
        var complete = true, browser = false
        var nested: [CapturedDialog<P.Node>] = []
        var messages: [String] = [], hasField = false
        var buttons: [(element: P.Node, title: String)] = []
        // A read that does not answer may not use up the time of the rest.
        func brief() throws -> Float { min(try remaining(deadline) / 4, 0.1) }
        // When this is not known, the dialog can be a panel whose button nobody may press, so the look is not complete.
        // Until it is known, it is read as one that has the person's files in it: what is seen is shown all the same.
        var panel: NativePanel?, hasLists = true
        do {
            panel = try reads.provider.identifier(element, timeout: brief()).flatMap(NativePanel.init(rawValue:))
            hasLists = panel?.hasLists == true
        } catch { complete = false }
        // The panel that saves a PDF is a sheet of the one that prints, which takes no answer until it is gone (#302). Any other
        // sheet of it, one that cannot be read, or two, are left to what is said of a dialog in another.
        if panel == .print, let over = try? reads.children(element, timeout: remaining(deadline)).filter({ try reads.role($0, timeout: remaining(deadline)) == "AXSheet" }),
           over.count == 1, (try? reads.provider.identifier(over[0], timeout: brief())) == NativePanel.save.rawValue, !visited.contains(over[0]) {
            visited.insert(over[0])
            return details(over[0], isWindow: false, id: id, reads: reads, deadline: deadline, visited: &visited)
        }
        while !pending.isEmpty && inspected < max(0, maxDetailNodes) {
            let (node, depth) = pending.removeLast()
            inspected += 1
            // The depth-zero root was just entered by discovery. All other
            // nodes share the same identity history across both traversals and
            // every window, so a reused noncandidate cannot authorize a press.
            if depth > 0 && !visited.insert(node).inserted {
                complete = false
                continue
            }
            do {
                // A child that could not be read when the window was judged fails here again (`ReadOnce`), so nothing
                // of what may be its toolbar goes into the candidate. A toolbar or a tab bar can still turn up among the
                // children that were not judged: beyond `maxNodes`, or after the time for judging had ended.
                let role = try reads.role(node, timeout: remaining(deadline))
                if role == "AXWebArea" || (hasLists && NativePanel.lists.contains(role)) { continue }
                if isWindow, depth == 1, DialogCandidate.isChromeRole(role) {
                    (complete, browser) = (false, true)
                    continue
                }
                let subrole = try reads.subrole(node, timeout: remaining(deadline))
                if DialogCandidate.isDocument(role: role, subrole: subrole) { continue }
                if isWindow, depth == 1, role == DialogCandidate.tabBar.role, subrole == DialogCandidate.tabBar.subrole {
                    (complete, browser) = (false, true)
                    continue
                }
                // A second native dialog inside the candidate is a separate
                // decision. Do not mix its controls into an outer sheet.
                if depth > 0 && isDialog(role: role, subrole: subrole) {
                    complete = false
                    // Preserve the positively identified candidate. Its details
                    // are intentionally unread: ambiguity already forbids any
                    // press, and its controls must not enter the outer snapshot.
                    nested.append(
                        CapturedDialog(
                            windowID: id, element: node,
                            dialog: .init(message: "", buttons: []), buttons: []))
                    continue
                }
                let isDeep = hasLists && depth > NativePanel.textDepth
                let message = isDeep ? nil : try DialogMessageText.read(
                    node, role: role, provider: reads.provider, remainingTimeout: { try remaining(deadline) })
                if let message, !message.isEmpty { messages.append(message) }
                // A text area without a text of its own is one to write in (`DialogMessageText`).
                if message == nil, ["AXTextField", "AXTextArea", "AXComboBox"].contains(role) { hasField = true }
                if role == "AXButton", !isDeep,
                    let title = try reads.provider.buttonTitle(node, timeout: remaining(deadline)), !title.isEmpty
                {
                    buttons.append((node, title))
                }
                let children = try reads.children(node, timeout: remaining(deadline))
                if depth >= max(0, maxDetailDepth) {
                    if !children.isEmpty { complete = false }
                } else {
                    let room = max(0, maxDetailNodes - inspected - pending.count)
                    if children.count > room { complete = false }
                    pending.append(contentsOf: children.prefix(room).reversed().map { ($0, depth + 1) })
                }
            } catch { complete = false }
        }
        if !pending.isEmpty { complete = false }
        // One that cannot be read is as good as none: `--cancel` then has nothing to press, and `--button` does not need it.
        // That it could not be read is not the same as that there is none, for what is said of an empty sheet.
        var cancel: P.Node?, cancelIsKnown = true
        if !browser {
            do {
                if let button = try reads.provider.cancelButton(element, timeout: brief()),
                    try reads.provider.role(button, timeout: brief()) == "AXButton" { cancel = button }
                if cancel == nil, panel?.hasLists == true {
                    let marked = try buttons.filter { try reads.provider.identifier($0.element, timeout: brief()) == NativePanel.cancelButton }
                    if marked.count == 1 { cancel = marked[0].element }
                }
            } catch { cancelIsKnown = false }
        }
        let cancelTitle = cancel.flatMap { try? reads.provider.buttonTitle($0, timeout: brief()) } ?? ""
        // #358: a sheet of which Safari has only the frame. When the time ran out it is not known whether it can be cancelled.
        let isEmpty = inspected == 1 && messages.isEmpty && buttons.isEmpty && cancel == nil && cancelIsKnown
        let dialog = SafariBridge.BlockingDialog(
            message: messages.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines),
            buttons: buttons.map(\.title), parts: messages, hasField: hasField,
            cancel: cancel.map { node in .init(title: cancelTitle, isListed: buttons.contains { $0.element == node }) },
            isEmptySheet: isEmpty && (try? reads.role(element, timeout: remaining(deadline))) == "AXSheet",
            identity: .init(element), panel: panel)
        return (CapturedDialog(windowID: id, element: element, dialog: dialog, buttons: buttons, cancel: cancel, isWindow: isWindow), nested, complete, browser)
    }
}
