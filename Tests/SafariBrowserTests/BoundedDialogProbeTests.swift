import Foundation
import XCTest
@testable import SafariBrowser

final class BoundedDialogProbeTests: XCTestCase {
    private struct Node: Sendable {
        var role = "AXGroup"
        var subrole: String?
        var children: [Int] = []
        var windowID = 0
        var text: String?
        var title: String?
        var roleDelay: TimeInterval = 0
        var valueSettable: Bool? = false
        var subroleFails = false
    }

    private enum Operation: String, CaseIterable, Sendable {
        case windows, windowID, role, subrole, children, text, buttonTitle, valueSettable
    }

    private final class Calls: @unchecked Sendable {
        let entered = DispatchSemaphore(value: 0)
        let release = DispatchSemaphore(value: 0)
        private let lock = NSLock()
        private var recorded: [(Operation, Float)] = []
        private var factories = 0
        private var valueReads: [Int] = []
        let blocked: Operation?
        let failed: Operation?

        init(blocked: Operation? = nil, failed: Operation? = nil) {
            self.blocked = blocked
            self.failed = failed
        }
        func factory() -> Int {
            lock.lock(); defer { lock.unlock() }
            factories += 1
            return factories
        }
        var count: Int { lock.lock(); defer { lock.unlock() }; return factories }
        func recordValueRead(_ node: Int) { lock.lock(); valueReads.append(node); lock.unlock() }
        var nodesRead: [Int] { lock.lock(); defer { lock.unlock() }; return valueReads }
        var operations: [Operation] { lock.lock(); defer { lock.unlock() }; return recorded.map(\.0) }
        var timeouts: [Float] { lock.lock(); defer { lock.unlock() }; return recorded.map(\.1) }
        func touch(_ operation: Operation, timeout: Float) throws {
            lock.lock(); recorded.append((operation, timeout)); lock.unlock()
            if blocked == operation {
                entered.signal()
                _ = release.wait(timeout: .now() + 60)   // each test that blocks lets it go itself
            }
            if failed == operation { throw DialogProbeReadError.unavailable }
        }
    }

    private struct Provider: DialogProbeProvider {
        let nodes: [Int: Node]
        let roots: [Int]
        let calls: Calls
        var denied = false
        func windows(timeout: Float) throws -> [Int] {
            try calls.touch(.windows, timeout: timeout)
            if denied { throw DialogProbeReadError.accessibilityDenied }
            return roots
        }
        func windowID(_ node: Int, timeout: Float) throws -> Int {
            try calls.touch(.windowID, timeout: timeout); return nodes[node]!.windowID
        }
        func role(_ node: Int, timeout: Float) throws -> String {
            try calls.touch(.role, timeout: timeout)
            if nodes[node]!.roleDelay > 0 { Thread.sleep(forTimeInterval: nodes[node]!.roleDelay) }
            return nodes[node]!.role
        }
        func subrole(_ node: Int, timeout: Float) throws -> String? {
            try calls.touch(.subrole, timeout: timeout)
            if nodes[node]!.subroleFails { throw DialogProbeReadError.unavailable }
            return nodes[node]!.subrole
        }
        func children(_ node: Int, timeout: Float) throws -> [Int] {
            try calls.touch(.children, timeout: timeout); return nodes[node]!.children
        }
        func text(_ node: Int, timeout: Float) throws -> String? {
            calls.recordValueRead(node)
            try calls.touch(.text, timeout: timeout); return nodes[node]!.text
        }
        func valueIsSettable(_ node: Int, timeout: Float) throws -> Bool? {
            try calls.touch(.valueSettable, timeout: timeout); return nodes[node]!.valueSettable
        }
        func buttonTitle(_ node: Int, timeout: Float) throws -> String? {
            try calls.touch(.buttonTitle, timeout: timeout); return nodes[node]!.title
        }
        func cancelButton(_ node: Int, timeout: Float) throws -> Int? { nil }
    }

    private static let dialogTree: [Int: Node] = [
        1: Node(role: "AXWindow", children: [2], windowID: 42),
        2: Node(children: [3]),
        3: Node(children: [4]),
        4: Node(subrole: "AXDialog", children: [5, 6]),
        5: Node(role: "AXStaticText", text: "這是訊息"),
        6: Node(role: "AXButton", title: "確定"),
        7: Node(role: "AXWindow", windowID: 99),
    ]

    private func makeProbe(
        calls: Calls = Calls(), roots: [Int] = [1],
        nodes: [Int: Node] = dialogTree, maxDepth: Int? = nil, maxNodes: Int? = nil, denied: Bool = false
    ) -> BoundedDialogProbe {
        let provider: @Sendable () -> Provider = {
            _ = calls.factory()
            return Provider(nodes: nodes, roots: roots, calls: calls, denied: denied)
        }
        // Without limits of its own a test has those of the product: the same `init` that `shared` calls.
        guard maxDepth != nil || maxNodes != nil else { return BoundedDialogProbe(provider: provider) }
        return BoundedDialogProbe(maxDepth: maxDepth ?? BoundedDialogProbe.maxDepth, maxNodes: maxNodes ?? 128, provider: provider)
    }

    /// What the probe says when it had its time. That is 95 ms, a limit of the product: a busy machine can run the worker
    /// later, and the answer is `.unprobed` then, as it has to be (#478). Such a try is made again, with calls of its own.
    /// An `.unprobed` that came sooner has another reason and is the answer.
    private func verdict(
        roots: [Int] = [1], nodes: [Int: Node] = dialogTree, maxDepth: Int? = nil, maxNodes: Int? = nil,
        failed: Operation? = nil, denied: Bool = false, for key: BlockingDialogGate.WindowKey = .id(42)
    ) -> (state: BlockingDialogState, calls: Calls) {
        for attempt in 1... {
            let calls = Calls(failed: failed)
            let probe = makeProbe(calls: calls, roots: roots, nodes: nodes, maxDepth: maxDepth, maxNodes: maxNodes, denied: denied)
            let started = DispatchTime.now().uptimeNanoseconds
            let state = probe.check(windowKey: key)
            let late = state == .unprobed && DispatchTime.now().uptimeNanoseconds - started >= 95_000_000
            if !late || attempt == 200 { return (state, calls) }
            Thread.sleep(forTimeInterval: min(0.002 * Double(attempt), 0.05))
        }
        fatalError("the loop returns")
    }

    func testRecognizesDepthThreeDialogAndCollectsTextAndButtons() {
        XCTAssertEqual(verdict().state, .present(.init(message: "這是訊息", buttons: ["確定"])))
    }

    func testReadsSafariAlertBodyInsideScrollAreaWithoutPromptInputOrDuplicateGroupValue() {
        var nodes = Self.dialogTree
        nodes[4] = Node(subrole: "AXDialog", children: [5, 8, 6, 10], text: "actual body")
        nodes[5] = Node(role: "AXStaticText", text: "JavaScript")
        nodes[8] = Node(role: "AXScrollArea", children: [9])
        nodes[9] = Node(role: "AXTextArea", text: "actual body")
        nodes[10] = Node(role: "AXTextField", text: "private prompt answer")
        let (state, calls) = verdict(nodes: nodes)
        XCTAssertEqual(state,
                       .present(.init(message: "JavaScript actual body", buttons: ["確定"])))
        XCTAssertEqual(calls.nodesRead, [5, 9], "prompt and mirrored group values must not be read")
    }

    func testTextAreaMustBeConfirmedReadOnlyBeforeItsValueIsCollected() {
        for editable: Bool? in [true, nil] {
            var nodes = Self.dialogTree
            nodes[4] = Node(subrole: "AXDialog", children: [5, 6, 8])
            nodes[8] = Node(role: "AXTextArea", text: "private multiline answer", valueSettable: editable)
            let (state, calls) = verdict(nodes: nodes)
            XCTAssertEqual(state,
                           .present(.init(message: "這是訊息", buttons: ["確定"])))
            XCTAssertEqual(calls.nodesRead, [5], "excluded input must not receive a value read")
        }
    }

    func testFailedEditableAttributeSkipsValueWithoutHidingDialog() {
        var nodes = Self.dialogTree
        nodes[4] = Node(subrole: "AXDialog", children: [5, 6, 8])
        nodes[8] = Node(role: "AXTextArea", text: "unverified value")
        let (state, calls) = verdict(nodes: nodes, failed: .valueSettable)
        XCTAssertEqual(state,
                       .present(.init(message: "這是訊息", buttons: ["確定"])))
        XCTAssertEqual(calls.nodesRead, [5])
    }

    func testWebAreaInsideDialogDoesNotContributeMessageValues() {
        var nodes = Self.dialogTree
        nodes[4] = Node(subrole: "AXDialog", children: [5, 6, 8])
        nodes[8] = Node(role: "AXWebArea", children: [9])
        nodes[9] = Node(role: "AXTextArea", text: "page content")
        let (state, calls) = verdict(nodes: nodes)
        XCTAssertEqual(state,
                       .present(.init(message: "這是訊息", buttons: ["確定"])))
        XCTAssertEqual(calls.nodesRead, [5])
    }

    func testDialogPathIsNotStarvedByLargeSiblingTabStrip() {
        var nodes = Self.dialogTree
        nodes[1] = Node(role: "AXWindow", children: [2, 8], windowID: 42)
        nodes[8] = Node(role: "AXOpaqueProviderGroup", children: Array(100..<150))
        for id in 100..<150 { nodes[id] = Node(role: "AXRadioButton", roleDelay: 0.01) }
        guard case .present = verdict(nodes: nodes).state else {
            return XCTFail("the modal path precedes a 50-tab strip and must be inspected before it")
        }
    }

    // MARK: #328 — window chrome is never a JavaScript dialog

    private static let chromeContainers: [(name: String, node: Node)] = [
        ("toolbar", Node(role: "AXToolbar")),
        // Pins the order: chrome is decided before the dialog test.
        ("toolbar reporting a dialog subrole", Node(role: "AXToolbar", subrole: "AXDialog")),
        ("tab bar", Node(role: "AXOpaqueProviderGroup", subrole: "AXOpaqueProviderList")),
        ("tab button", Node(role: "AXRadioButton", subrole: "AXTabButton")),
    ]
    private static let dialogLikeNodes: [Node] = [
        Node(subrole: "AXDialog"), Node(role: "AXSheet"), Node(role: "AXDialog"), Node(subrole: "AXSystemDialog"),
    ]

    /// One shape that would give the reported false positive (the address
    /// field's controls and the page title, read as a dialog): a node with a
    /// dialog role inside window chrome. Safari puts JavaScript dialogs in the
    /// tab content. Another shape, the window itself, is tested below; the
    /// actual node was not reproduced.
    func testDialogLikeNodesInsideToolbarOrTabBarAreNotBlockingDialogs() {
        for (name, container) in Self.chromeContainers {
            for candidate in Self.dialogLikeNodes {
                var chrome = container
                chrome.children = [3]
                var dialogLike = candidate
                dialogLike.children = [4, 5]
                let nodes = [1: Node(role: "AXWindow", children: [2], windowID: 42),
                             2: chrome, 3: dialogLike,
                             4: Node(role: "AXStaticText", text: "Safari Browser Test Page"),
                             5: Node(role: "AXButton", title: "重新載入此網頁")]
                XCTAssertEqual(verdict(nodes: nodes).state, .clear,
                               "\(candidate.role)/\(candidate.subrole ?? "-") inside the \(name)")
            }
        }
    }

    func testContentDialogAfterChromeIsFoundWithItsOwnText() {
        let nodes: [Int: Node] = [
            1: Node(role: "AXWindow", children: [10, 20, 2], windowID: 42),
            10: Node(role: "AXOpaqueProviderGroup", subrole: "AXOpaqueProviderList", children: [11]),
            11: Node(role: "AXRadioButton", subrole: "AXTabButton", children: [12]),
            12: Node(subrole: "AXDialog", children: [13]),
            13: Node(role: "AXStaticText", text: "Safari Browser Test Page"),
            20: Node(role: "AXToolbar", children: [21]),
            21: Node(subrole: "AXDialog", children: [22]),
            22: Node(role: "AXButton", title: "重新載入此網頁"),
            2: Node(role: "AXSplitGroup", children: [3]),
            3: Node(role: "AXTabGroup", children: [4]),
            4: Node(subrole: "AXDialog", children: [5, 6]),
            5: Node(role: "AXStaticText", text: "這是訊息"),
            6: Node(role: "AXButton", title: "確定"),
        ]
        XCTAssertEqual(verdict(nodes: nodes).state,
                       .present(.init(message: "這是訊息", buttons: ["確定"])))
    }

    func testWindowLevelSheetBesideChromeIsStillFound() {
        let nodes: [Int: Node] = [
            1: Node(role: "AXWindow", children: [20, 30], windowID: 42),
            20: Node(role: "AXToolbar", children: [21]),
            21: Node(role: "AXButton", title: "重新載入此網頁"),
            30: Node(role: "AXSheet", children: [31, 32]),
            31: Node(role: "AXStaticText", text: "Save changes?"),
            32: Node(role: "AXButton", title: "Don't Save"),
        ]
        XCTAssertEqual(verdict(nodes: nodes).state,
                       .present(.init(message: "Save changes?", buttons: ["Don't Save"])))
    }

    /// Both orders: with the truncated branch first, a skip that reset the
    /// incomplete flag would turn the walk into clear.
    func testSkippedChromeDoesNotTurnATruncatedWalkIntoClear() {
        for order in [[20, 2], [2, 20]] {
            let nodes: [Int: Node] = [
                1: Node(role: "AXWindow", children: order, windowID: 42),
                20: Node(role: "AXToolbar", children: [21]),
                21: Node(role: "AXButton"),
                2: Node(children: [3]), 3: Node(children: [4]), 4: Node(children: [5]), 5: Node(),
            ]
            XCTAssertEqual(verdict(nodes: nodes, maxDepth: 2).state, .unprobed, "\(order)")
        }
    }

    /// The toolbar is decided on its role alone, so a subrole that cannot be
    /// read on it does not make the walk incomplete.
    func testToolbarIsSkippedBeforeItsSubroleIsRead() {
        let nodes: [Int: Node] = [
            1: Node(role: "AXWindow", children: [20, 2], windowID: 42),
            20: Node(role: "AXToolbar", children: [21], subroleFails: true),
            21: Node(role: "AXButton"),
            2: Node(),
        ]
        XCTAssertEqual(verdict(nodes: nodes).state, .clear)
    }

    /// #326 saw an unrelated web page window report subrole AXDialog. The target of the
    /// entry probe is a browser window; a JavaScript dialog is never the window
    /// itself, and reading the whole window would collect the address field's
    /// controls — the shape #328 reported.
    // spectra-scenario: blocking-dialog-probe / Target window reporting a dialog subrole
    func testTargetWindowReportingADialogSubroleIsNotItselfADialog() {
        for subrole in ["AXDialog", "AXSystemDialog"] {
            let nodes: [Int: Node] = [
                1: Node(role: "AXWindow", subrole: subrole, children: [20, 2], windowID: 42),
                20: Node(role: "AXToolbar", children: [21]),
                21: Node(children: [22, 23, 24]),
                22: Node(role: "AXStaticText", text: "Safari Browser Test Page"),
                23: Node(role: "AXButton", title: "頁面選單"),
                24: Node(role: "AXButton", title: "重新載入此網頁"),
                2: Node(role: "AXSplitGroup", children: [3]),
                3: Node(role: "AXTabGroup"),
            ]
            XCTAssertEqual(verdict(nodes: nodes).state, .clear, subrole)
        }
    }

    func testTargetWindowWithADialogSubroleStillReportsItsContentDialog() {
        let nodes: [Int: Node] = [
            1: Node(role: "AXWindow", subrole: "AXDialog", children: [20, 2], windowID: 42),
            20: Node(role: "AXToolbar", children: [21]),
            21: Node(role: "AXButton", title: "重新載入此網頁"),
            2: Node(role: "AXSplitGroup", children: [3]),
            3: Node(role: "AXTabGroup", children: [4]),
            4: Node(subrole: "AXDialog", children: [5, 6]),
            5: Node(role: "AXStaticText", text: "這是訊息"),
            6: Node(role: "AXButton", title: "確定"),
        ]
        XCTAssertEqual(verdict(nodes: nodes).state,
                       .present(.init(message: "這是訊息", buttons: ["確定"])))
    }

    /// Reading a found dialog's text and buttons skips chrome as well.
    func testDialogDetailsLeaveOutChromeBelowTheMatch() {
        for chrome in [Node(role: "AXToolbar"),
                       Node(role: "AXOpaqueProviderGroup", subrole: "AXOpaqueProviderList"),
                       Node(role: "AXRadioButton", subrole: "AXTabButton")] {
            var container = chrome
            container.children = [34, 35]
            let nodes: [Int: Node] = [
                1: Node(role: "AXWindow", children: [30], windowID: 42),
                30: Node(role: "AXSheet", children: [31, 32, 33]),
                31: Node(role: "AXStaticText", text: "Save changes?"),
                32: Node(role: "AXButton", title: "Save"),
                33: container,
                34: Node(role: "AXStaticText", text: "Safari Browser Test Page"),
                35: Node(role: "AXButton", title: "重新載入此網頁"),
            ]
            XCTAssertEqual(verdict(nodes: nodes).state,
                           .present(.init(message: "Save changes?", buttons: ["Save"])), chrome.role)
        }
    }

    /// A tab bar or tab whose subrole cannot be read is left out of the
    /// dialog's text and buttons rather than read as part of it.
    func testDialogDetailsLeaveOutATabBarWhoseSubroleCannotBeRead() {
        for role in ["AXOpaqueProviderGroup", "AXRadioButton"] {
            let nodes: [Int: Node] = [
                1: Node(role: "AXWindow", children: [30], windowID: 42),
                30: Node(role: "AXSheet", children: [31, 32, 33]),
                31: Node(role: "AXStaticText", text: "Save changes?"),
                32: Node(role: "AXButton", title: "Save"),
                33: Node(role: role, children: [34, 35], subroleFails: true),
                34: Node(role: "AXStaticText", text: "Safari Browser Test Page"),
                35: Node(role: "AXButton", title: "重新載入此網頁"),
            ]
            XCTAssertEqual(verdict(nodes: nodes).state,
                           .present(.init(message: "Save changes?", buttons: ["Save"])), role)
        }
    }

    /// A radio button or group that simply has no subrole is not chrome: its
    /// text stays part of the dialog. Only an unreadable subrole is left out.
    func testDialogDetailsKeepARadioButtonWithoutSubrole() {
        let nodes: [Int: Node] = [
            1: Node(role: "AXWindow", children: [30], windowID: 42),
            30: Node(role: "AXSheet", children: [31, 33, 32]),
            31: Node(role: "AXStaticText", text: "Choose one"),
            33: Node(role: "AXRadioButton", children: [34]),
            34: Node(role: "AXStaticText", text: "Keep both"),
            32: Node(role: "AXButton", title: "OK"),
        ]
        XCTAssertEqual(verdict(nodes: nodes).state,
                       .present(.init(message: "Choose one Keep both", buttons: ["OK"])))
    }

    /// Known limit (spec: Container spanning the chrome): a dialog-like node
    /// that contains the tab bar and the toolbar is still reported, with no
    /// text; the path is what lets a recurrence be named.
    func testContainerSpanningTheChromeIsAKnownLimitWithAPath() {
        let nodes: [Int: Node] = [
            1: Node(role: "AXWindow", children: [2], windowID: 42),
            2: Node(subrole: "AXDialog", children: [10, 20]),
            10: Node(role: "AXOpaqueProviderGroup", subrole: "AXOpaqueProviderList", children: [11]),
            11: Node(role: "AXStaticText", text: "Safari Browser Test Page"),
            20: Node(role: "AXToolbar", children: [21]),
            21: Node(role: "AXButton", title: "重新載入此網頁"),
        ]
        guard case .present(let dialog) = verdict(nodes: nodes).state else {
            return XCTFail("the spanning container is reported (known limit)")
        }
        XCTAssertEqual(dialog, .init(message: "", buttons: []))
        XCTAssertEqual(dialog.path, ["AXWindow", "AXGroup/AXDialog"])
    }

    func testEmptySubroleIsNotWrittenIntoThePath() {
        var nodes = Self.dialogTree
        nodes[2] = Node(subrole: "", children: [3])
        guard case .present(let dialog) = verdict(nodes: nodes).state else {
            return XCTFail("the dialog must be found")
        }
        XCTAssertEqual(dialog.path, ["AXWindow", "AXGroup", "AXGroup", "AXGroup/AXDialog"])
    }

    /// A window with many tabs used to exhaust the node budget in the tab bar
    /// and report "could not inspect completely". The tab bar is not inspected,
    /// so the parts that can hold a dialog are read in full.
    func testLargeTabBarNoLongerExhaustsTheNodeBudget() {
        var nodes: [Int: Node] = [
            1: Node(role: "AXWindow", children: [2, 8, 9], windowID: 42),
            2: Node(role: "AXSplitGroup", children: [3]),
            3: Node(role: "AXTabGroup", children: [4]),
            4: Node(),
            8: Node(role: "AXOpaqueProviderGroup", subrole: "AXOpaqueProviderList", children: Array(100..<240)),
            9: Node(role: "AXToolbar", children: [10]),
            10: Node(role: "AXButton"),
        ]
        for id in 100..<240 { nodes[id] = Node(role: "AXRadioButton", subrole: "AXTabButton") }
        XCTAssertEqual(verdict(nodes: nodes).state, .clear)
    }

    /// The roles and levels of a window of Safari 27.4 with two tabs, as they were read from it (#187).
    private static let safariWindow: [Int: Node] = [
        1: Node(role: "AXWindow", subrole: "AXStandardWindow", children: [2, 12, 15, 16, 18, 19], windowID: 42),
        2: Node(role: "AXSplitGroup", children: [3, 11]),
        3: Node(role: "AXTabGroup", children: [4]),
        4: Node(children: [5]),
        5: Node(children: [6]),
        6: Node(role: "AXScrollArea", children: [7, 8]),
        7: Node(role: "AXWebArea", children: [9]),
        8: Node(role: "AXScrollBar", children: [10]),
        9: Node(subrole: "AXDialog"),
        10: Node(role: "AXValueIndicator"),
        11: Node(role: "AXSplitter"),
        12: Node(role: "AXOpaqueProviderGroup", subrole: "AXOpaqueProviderList", children: [13, 14]),
        13: Node(role: "AXRadioButton", subrole: "AXTabButton"),
        14: Node(role: "AXRadioButton", subrole: "AXTabButton"),
        15: Node(role: "AXButton", subrole: "AXCloseButton"),
        16: Node(role: "AXButton", subrole: "AXFullScreenButton", children: [17]),
        17: Node(),
        18: Node(role: "AXToolbar", children: [20]),
        19: Node(role: "AXButton", subrole: "AXMinimizeButton"),
        20: Node(role: "AXButton"),
    ]

    // spectra-scenario: blocking-dialog-probe / A window without a dialog / a tab that shows a PDF
    func testADocumentInATabIsNotLookedInto() {
        var nodes = Self.safariWindow
        // The group of the document stands where the scroll area of a page does; its text is further down than the look goes (#345).
        nodes[6] = Node(subrole: "AXPDFPluginSubrole", children: [30])
        nodes[30] = Node(role: "AXPage", subrole: "AXDialog", children: [31]); nodes[31] = Node(children: [32]); nodes[32] = Node(children: [33])
        nodes[33] = Node(role: "AXStaticText")
        XCTAssertEqual(verdict(nodes: nodes).state, .clear)
        nodes[30]!.subrole = nil
        for other in [Node(children: [30]), Node(role: "AXScrollArea", subrole: "AXPDFPluginSubrole", children: [30])] {
            nodes[6] = other
            XCTAssertEqual(verdict(nodes: nodes).state, .unprobed)
        }
    }

    // spectra-scenario: blocking-dialog-probe / A window without a dialog / the levels of a plain window
    func testAPlainWindowIsReadWholeAndADialogBesideThePageIsFound() {
        XCTAssertEqual(verdict(nodes: Self.safariWindow).state, .clear, "the dialog in the page is none of Safari")
        // At each level down to the limit, and beside the page.
        for parent in [1, 2, 3, 4, 5, 6, 8, 10] {
            var nodes = Self.safariWindow
            nodes[parent]!.children.append(30)
            nodes[30] = Node(role: "AXSheet", children: [31])
            nodes[31] = Node(role: "AXButton", title: "OK")
            guard case .present(let dialog) = verdict(nodes: nodes).state else { XCTFail("below node \(parent)"); continue }
            XCTAssertEqual(dialog.buttons, ["OK"])
        }
        // What is below the limit was not looked at, and that is said.
        var deeper = Self.safariWindow
        deeper[10]!.children = [30]
        deeper[30] = Node(children: [31])
        deeper[31] = Node(role: "AXSheet")
        XCTAssertEqual(verdict(nodes: deeper).state, .unprobed)
    }

    /// `safariWindow` with a side bar before the page: a list of rows at level 5, each with a cell, an image and a text below.
    private static func safariWindow(rows: Int, slow: TimeInterval = 0) -> [Int: Node] {
        var nodes = safariWindow
        nodes[2]!.children.insert(1000, at: 0)
        nodes[1000] = Node(children: [1001])
        nodes[1001] = Node(role: "AXScrollArea", children: [1002])
        nodes[1002] = Node(role: "AXOutline", children: (0..<rows).map { 2000 + 10 * $0 })
        for row in (0..<rows).map({ 2000 + 10 * $0 }) {
            nodes[row] = Node(role: "AXRow", children: [row + 1])
            nodes[row + 1] = Node(role: "AXCell", children: [row + 2, row + 3], roleDelay: slow)
            nodes[row + 2] = Node(role: "AXImage", roleDelay: slow)
            nodes[row + 3] = Node(role: "AXStaticText", roleDelay: slow)
        }
        return nodes
    }

    /// The deeper look takes nothing from the five levels that were looked at before it (#187).
    // spectra-scenario: blocking-dialog-probe / Deep native dialog / a side bar before the page
    func testALongSideBarHidesNoDialogOfTheFirstLevels() {
        for (rows, slow) in [(35, 0), (60, 0), (100, 0), (20, 0.02)] as [(Int, TimeInterval)] {
            // At the fifth level, in the tab, and at the window itself; and with the side bar behind the page.
            for (parent, isLast) in [(5, false), (3, false), (1, false), (5, true)] {
                var nodes = Self.safariWindow(rows: rows, slow: slow)
                if isLast { nodes[2]!.children = [3, 11, 1000] }
                nodes[parent]!.children.append(30)
                nodes[30] = Node(role: "AXSheet", children: [31])
                nodes[31] = Node(role: "AXButton", title: "OK")
                guard case .present = verdict(nodes: nodes).state else { XCTFail("\(rows) rows, below node \(parent), \(isLast)"); continue }
            }
        }
        XCTAssertEqual(verdict(nodes: Self.safariWindow(rows: 20)).state, .clear)
        XCTAssertEqual(verdict(nodes: Self.safariWindow(rows: 35)).state, .unprobed, "more than the 128 elements that are looked at")
        // What is not looked at any more can be of the deeper levels alone: the part after the side bar took their room.
        var full = Self.safariWindow(rows: 40)
        for row in (0..<40).map({ 2000 + 10 * $0 }) { full[row + 1] = Node(role: "AXStaticText") }
        full[8] = Node(role: "AXScrollBar")
        XCTAssertEqual(verdict(nodes: full).state, .clear, "premise: each of the two parts has room by itself")
        full[1]!.children.append(3000)
        full[3000] = Node(children: Array(3001...3060))
        for id in 3001...3060 { full[id] = Node(role: "AXButton") }
        XCTAssertEqual(verdict(nodes: full).state, .unprobed)
    }

    // spectra-scenario: blocking-dialog-probe / A window without a dialog / the text of a dialog
    func testTheTextOfADialogIsReadFromItsFirstFiveLevels() {
        var nodes = Self.safariWindow
        nodes[1]!.children.append(30)
        nodes[30] = Node(role: "AXSheet", children: [31])
        for id in 31...34 { nodes[id] = Node(children: [id + 1]) }
        nodes[35] = Node(role: "AXStaticText", children: [36], text: "Save as")
        nodes[36] = Node(role: "AXStaticText", text: "a file of the folder")
        XCTAssertEqual(verdict(nodes: nodes).state, .present(.init(message: "Save as", buttons: [])))
    }

    func testPresentDialogCarriesARoleOnlyPathForDebugging() {
        guard case .present(let dialog) = verdict().state else {
            return XCTFail("the depth-three dialog must be found")
        }
        XCTAssertEqual(dialog.path, ["AXWindow", "AXGroup", "AXGroup", "AXGroup/AXDialog"])
        XCTAssertFalse(dialog.path.joined().contains("這是訊息"), "the path holds roles, never text")
    }

    func testPathIsDiagnosticAndNotPartOfDialogIdentity() {
        typealias Dialog = SafariBridge.BlockingDialog
        XCTAssertEqual(Dialog(message: "m", buttons: ["OK"], path: ["AXWindow", "AXSheet"]),
                       Dialog(message: "m", buttons: ["OK"]))
        XCTAssertNotEqual(Dialog(message: "m", buttons: ["OK"]), Dialog(message: "n", buttons: ["OK"]))
        XCTAssertNotEqual(Dialog(message: "m", buttons: ["OK"]), Dialog(message: "m", buttons: ["Cancel"]))
    }

    func testWebContentDialogDoesNotCountAsNativeBlockingDialog() {
        let nodes = [1: Node(role: "AXWindow", children: [2], windowID: 42),
                     2: Node(role: "AXWebArea", children: [3]),
                     3: Node(subrole: "AXDialog", children: [4]),
                     4: Node(role: "AXButton", title: "web button")]
        XCTAssertEqual(verdict(nodes: nodes).state, .clear)
    }

    func testCallerRemainingBudgetIsPassedToTheWorker() {
        let calls = Calls(blocked: .windows)
        defer { calls.release.signal() }
        let result = makeProbe(calls: calls).check(windowKey: .id(42), budget: 0.01)
        XCTAssertEqual(result, .unprobed)
        XCTAssertTrue(calls.timeouts.allSatisfy { $0 > 0 && $0 <= 0.01 })
    }

    func testStableIDIgnoresWindowOrderAndUnrelatedWindows() {
        XCTAssertEqual(verdict(roots: [7, 1], for: .id(99)).state, .clear)
        guard case .present = verdict(roots: [7, 1]).state else {
            return XCTFail("window ID 42 must select the dialog window despite reversed ordering")
        }
    }

    func testInvalidOrPositionalKeysNeverSelectAnotherWindow() {
        for key: BlockingDialogGate.WindowKey in [.front, .index(1), .id(0), .id(-1)] {
            let (state, calls) = verdict(for: key)
            XCTAssertEqual(state, .unprobed)
            XCTAssertEqual(calls.operations, [.windows], "invalid identity only permits application/window-list inspection")
        }
        XCTAssertEqual(verdict(for: .id(404)).state, .unprobed)
    }

    func testMissingTargetIdentityStillDistinguishesNoWindowsAndDeniedPermission() {
        XCTAssertEqual(verdict(roots: [], for: .front).state, .clear)
        XCTAssertEqual(verdict(roots: [], nodes: [:], denied: true, for: .index(1)).state, .accessibilityDenied)
    }

    func testDialogRoleWithoutSubroleIsRecognized() {
        let nodes = [1: Node(role: "AXWindow", children: [2], windowID: 42), 2: Node(role: "AXDialog")]
        guard case .present = verdict(nodes: nodes).state else { return XCTFail("dialog role was missed") }
    }

    func testEmptyWindowListIsClearButReadFailureIsUnknown() {
        XCTAssertEqual(verdict(roots: [], for: .front).state, .clear)
        XCTAssertEqual(verdict(roots: []).state, .unprobed,
                       "an empty AX list did not inspect the already-resolved window")
        XCTAssertEqual(verdict(failed: .windows).state, .unprobed)
    }

    func testDeniedPermissionIsReportedDistinctly() {
        XCTAssertEqual(verdict(roots: [], nodes: [:], denied: true).state, .accessibilityDenied)
    }

    func testFailedIdentificationAndTraversalReadsNeverBecomeClear() {
        for operation in [Operation.windowID, .role, .subrole, .children] {
            XCTAssertEqual(verdict(failed: operation).state, .unprobed, operation.rawValue)
        }
    }

    func testLockedSessionApplicationPlaceholdersAreUnknown() {
        let nodes = [1: Node(role: "AXApplication", windowID: 0)]
        XCTAssertEqual(verdict(roots: [1, 1, 1, 1], nodes: nodes).state, .unprobed)
    }

    func testDepthAndNodeTruncationAreUnknownRatherThanClear() {
        XCTAssertEqual(verdict(maxDepth: 2).state, .unprobed)
        XCTAssertEqual(verdict(maxNodes: 2).state, .unprobed)
    }

    /// With exactly as many elements as are looked at, all were read; with one more, one was not (#570).
    // spectra-scenario: blocking-dialog-probe / A window without a dialog / as many elements as are looked at
    func testAWindowWithAsManyElementsAsAreLookedAtIsReadWhole() {
        for depth in [2, 5, 6, 8] {   // of the first levels and of the deeper ones
            for (elements, state) in [(127, BlockingDialogState.clear), (128, .clear), (129, .unprobed)] {
                var nodes: [Int: Node] = [1: Node(role: "AXWindow", children: [2], windowID: 42)]
                for node in 2..<depth { nodes[node] = Node(children: [node + 1]) }
                nodes[depth] = Node(children: Array(depth + 1..<elements + 1))
                for node in depth + 1..<elements + 1 { nodes[node] = Node(role: "AXButton") }
                XCTAssertEqual(nodes.count, elements)
                XCTAssertEqual(verdict(nodes: nodes).state, state, "\(elements) elements, most of them below level \(depth)")
            }
        }
    }

    func testUnreadableDialogDetailsDoNotHideKnownDialog() {
        for operation in [Operation.text, .buttonTitle] {
            guard case .present = verdict(failed: operation).state else {
                XCTFail("failed \(operation) must preserve the confirmed dialog"); continue
            }
        }
    }

    func testEveryBlockingProviderPhaseHasABoundedCallerWaitAndNoQueue() {
        for operation in Operation.allCases {
            // A busy machine can delay one attempt, or let the budget pass before the operation is reached (#453). A
            // caller that waits for the provider is late in each of them.
            var bounded = false, waits: [TimeInterval] = []
            for _ in 0..<20 where !bounded {
                let calls = Calls(blocked: operation)
                var nodes = Self.dialogTree
                if operation == .valueSettable {
                    nodes[5] = Node(role: "AXTextArea", text: "這是訊息")
                }
                let probe = makeProbe(calls: calls, nodes: nodes)
                let started = Date()
                XCTAssertEqual(probe.check(windowKey: .id(42)), .unprobed, operation.rawValue)
                let first = Date().timeIntervalSince(started)
                let entered = calls.entered.wait(timeout: .now() + 0.3) == .success
                let busyStarted = Date()
                XCTAssertEqual(probe.check(windowKey: .id(42)), .unprobed)
                let busy = Date().timeIntervalSince(busyStarted)
                if entered { XCTAssertEqual(calls.count, 1, "busy probe must not create or queue another provider") }
                calls.release.signal()
                waits += [first, busy]
                bounded = entered && first < 0.3 && busy < 0.03
                if max(first, busy) > 30 { break }   // a call waited for the provider: another try would only take as long again
            }
            XCTAssertTrue(bounded, "\(operation): not bounded in any of the tries, or the machine was too slow for this test: \(waits)")
            if !bounded, waits.contains(where: { $0 > 30 }) { return }   // each of the others would take as long
        }
    }

    func testLateResultCannotBeReusedByNextRequest() {
        let blocked = Calls(blocked: .windows)
        let clear = Calls()
        let probe = BoundedDialogProbe {
            let invocation = blocked.factory()
            return Provider(
                nodes: Self.dialogTree, roots: invocation == 1 ? [1] : [7],
                calls: invocation == 1 ? blocked : clear)
        }
        XCTAssertEqual(probe.check(windowKey: .id(42)), .unprobed)
        blocked.release.signal()
        let deadline = Date().addingTimeInterval(30)
        var state = BlockingDialogState.unprobed
        repeat {
            Thread.sleep(forTimeInterval: 0.002)
            state = probe.check(windowKey: .id(99))
        } while state == .unprobed && Date() < deadline
        XCTAssertEqual(state, .clear, "late dialog result must not leak into the next call")
        XCTAssertGreaterThanOrEqual(blocked.count, 2, "a call that was not done in time is made again (#453)")
    }

    func testEachProviderCallReceivesRemainingBudget() {
        var nodes = Self.dialogTree
        nodes[5] = Node(role: "AXTextArea", text: "body")
        let calls = verdict(nodes: nodes).calls
        XCTAssertTrue(calls.operations.contains(.valueSettable))
        let timeouts = calls.timeouts
        XCTAssertGreaterThan(timeouts.count, 8)
        XCTAssertTrue(timeouts.allSatisfy { $0 > 0 && $0 <= 0.1 })
        // The first look for a sheet gives each child of the window a sixteenth of the time (#386). Every other read gets what is left.
        let brief = timeouts.filter { $0 <= 0.1 / 16 }, rest = timeouts.filter { $0 > 0.1 / 16 }
        XCTAssertLessThanOrEqual(brief.count, nodes[1]!.children.count, "\(timeouts)")
        XCTAssertGreaterThan(rest.count, 8)
        XCTAssertTrue(zip(rest, rest.dropFirst()).allSatisfy { $0 >= $1 }, "\(timeouts)")
    }
}
