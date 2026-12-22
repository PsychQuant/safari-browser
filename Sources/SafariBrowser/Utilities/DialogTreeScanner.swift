import Foundation

struct CapturedDialog<Node> {
    let windowID: Int
    let element: Node
    let dialog: SafariBridge.BlockingDialog
    let buttons: [(element: Node, title: String)]
}
struct DialogTreeSnapshot<Node> {
    var candidates: [CapturedDialog<Node>] = []
    var observedWindowIDs: Set<Int> = []
    var isComplete = true
    var accessibilityDenied = false
}
struct DialogTreeScanner<P: DialogProbeProvider> {
    var maxWindows = 64
    var maxNodes = 512
    var maxDepth = 8
    var maxDetailNodes = 256
    var maxDetailDepth = 6
    func scan(provider: P, deadline: DispatchTime, roots: [P.Node]? = nil) -> DialogTreeSnapshot<P.Node> {
        var snapshot = DialogTreeSnapshot<P.Node>()
        do {
            let windows = try roots ?? provider.windows(timeout: remaining(deadline))
            let limit = max(0, maxWindows)
            if windows.count > limit { snapshot.isComplete = false }
            var identifiers = Set<Int>()
            var visited = Set<P.Node>()
            for window in windows.prefix(limit) {
                do {
                    let id = try provider.windowID(window, timeout: remaining(deadline))
                    guard id > 0, identifiers.insert(id).inserted else {
                        snapshot.isComplete = false
                        continue
                    }
                    snapshot.observedWindowIDs.insert(id)
                    inspectWindow(
                        window, id: id, provider: provider, deadline: deadline,
                        snapshot: &snapshot, visited: &visited)
                } catch { snapshot.isComplete = false }
            }
            if DispatchTime.now().uptimeNanoseconds >= deadline.uptimeNanoseconds { snapshot.isComplete = false }
        } catch DialogProbeReadError.accessibilityDenied {
            snapshot.accessibilityDenied = true
            snapshot.isComplete = false
        } catch { snapshot.isComplete = false }
        return snapshot
    }

    private func remaining(_ deadline: DispatchTime) throws -> Float {
        let now = DispatchTime.now().uptimeNanoseconds
        guard now < deadline.uptimeNanoseconds else { throw DialogProbeReadError.unavailable }
        // Share the overall deadline. A separate 40ms cap made readable
        // Safari windows fail while hundreds of milliseconds remained.
        return Float(Double(deadline.uptimeNanoseconds - now) / 1_000_000_000)
    }

    private func isDialog(role: String, subrole: String?) -> Bool {
        role == "AXSheet" || role == "AXDialog" || subrole == "AXDialog" || subrole == "AXSystemDialog"
    }

    /// What `judge` read of a window that reports a dialog subrole.
    private struct JudgedWindow {
        var children: [P.Node] = []
        var roles: [P.Node: String] = [:]
        var isBrowser = false
        var isComplete = true
    }

    /// #333: whether a window that reports a dialog subrole is a browser window: one of its own children is a toolbar
    /// or a tab bar. A child that cannot be read leaves this open: the window then stays a candidate and the answer is
    /// incomplete, so that no dialog is missed and nothing is pressed on a guess. The roles that were read are the
    /// ones the walk goes by: they are not read twice, and a child cannot be a toolbar now and something else later.
    private func judge(_ window: P.Node, provider: P, deadline: DispatchTime) -> JudgedWindow {
        var judged = JudgedWindow()
        do { judged.children = try provider.children(window, timeout: remaining(deadline)) } catch {
            judged.isComplete = false
            return judged
        }
        for child in judged.children.prefix(max(0, maxNodes)) {
            do {
                let role = try provider.role(child, timeout: remaining(deadline))
                judged.roles[child] = role
                if DialogCandidate.isChromeRole(role) { judged.isBrowser = true; return judged }
                guard role == DialogCandidate.tabBar.role else { continue }
                if try provider.subrole(child, timeout: remaining(deadline)) == DialogCandidate.tabBar.subrole {
                    judged.isBrowser = true
                    return judged
                }
            } catch { judged.isComplete = false }
        }
        if judged.children.count > max(0, maxNodes) { judged.isComplete = false }
        return judged
    }

    private func inspectWindow(
        _ window: P.Node, id: Int, provider: P, deadline: DispatchTime,
        snapshot: inout DialogTreeSnapshot<P.Node>, visited: inout Set<P.Node>
    ) {
        var pending: [(P.Node, Int)] = [(window, 0)]
        var inspected = 0
        var judged: JudgedWindow?
        while !pending.isEmpty && inspected < max(0, maxNodes) {
            let (node, depth) = pending.removeLast()
            inspected += 1
            guard visited.insert(node).inserted else {
                snapshot.isComplete = false
                continue
            }
            do {
                let role = try judged?.roles[node] ?? provider.role(node, timeout: remaining(deadline))
                if depth == 0 && role != "AXWindow" {
                    snapshot.isComplete = false
                    continue
                }
                if role == "AXWebArea" { continue }
                let subrole = try provider.subrole(node, timeout: remaining(deadline))
                var dialog = isDialog(role: role, subrole: subrole)
                if dialog, depth == 0 {
                    let window = judge(node, provider: provider, deadline: deadline)
                    judged = window
                    dialog = !window.isBrowser
                    if !window.isComplete { snapshot.isComplete = false }
                } else if dialog, let known = judged?.roles[node], DialogCandidate.isChromeRole(known) {
                    dialog = false // the toolbar that made this a browser window, whatever subrole it has
                }
                if dialog {
                    let detail = details(node, judged: depth == 0 ? judged : nil, id: id, provider: provider, deadline: deadline, visited: &visited)
                    for candidate in [detail.candidate] + detail.nested {
                        if snapshot.candidates.contains(where: { $0.element == candidate.element }) {
                            snapshot.isComplete = false
                        } else {
                            snapshot.candidates.append(candidate)
                        }
                    }
                    snapshot.isComplete = snapshot.isComplete && detail.complete
                    continue
                }
                let children = try (depth == 0 ? judged?.children : nil) ?? provider.children(node, timeout: remaining(deadline))
                if depth >= max(0, maxDepth) {
                    if !children.isEmpty { snapshot.isComplete = false }
                } else {
                    let room = max(0, maxNodes - inspected - pending.count)
                    if children.count > room { snapshot.isComplete = false }
                    pending.append(contentsOf: children.prefix(room).reversed().map { ($0, depth + 1) })
                }
            } catch { snapshot.isComplete = false }
        }
        if !pending.isEmpty { snapshot.isComplete = false }
    }

    private func details(
        _ element: P.Node, judged: JudgedWindow?, id: Int, provider: P, deadline: DispatchTime, visited: inout Set<P.Node>
    ) -> (candidate: CapturedDialog<P.Node>, nested: [CapturedDialog<P.Node>], complete: Bool) {
        var pending: [(P.Node, Int)] = [(element, 0)]
        var inspected = 0
        var complete = true
        var nested: [CapturedDialog<P.Node>] = []
        var messages: [String] = []
        var buttons: [(element: P.Node, title: String)] = []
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
            // A child of the window whose role could not be read when the window was judged may be its toolbar:
            // nothing of it goes into the candidate.
            if depth == 1, let judged, judged.roles[node] == nil {
                complete = false
                continue
            }
            do {
                let role = try judged?.roles[node] ?? provider.role(node, timeout: remaining(deadline))
                if role == "AXWebArea" { continue }
                let subrole = try provider.subrole(node, timeout: remaining(deadline))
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
                if let message = try DialogMessageText.read(
                    node, role: role, provider: provider, remainingTimeout: { try remaining(deadline) }),
                    !message.isEmpty
                {
                    messages.append(message)
                }
                if role == "AXButton",
                    let title = try provider.buttonTitle(node, timeout: remaining(deadline)), !title.isEmpty
                {
                    buttons.append((node, title))
                }
                let children = try (depth == 0 ? judged?.children : nil) ?? provider.children(node, timeout: remaining(deadline))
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
        let dialog = SafariBridge.BlockingDialog(
            message: messages.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines),
            buttons: buttons.map(\.title))
        return (CapturedDialog(windowID: id, element: element, dialog: dialog, buttons: buttons), nested, complete)
    }
}
