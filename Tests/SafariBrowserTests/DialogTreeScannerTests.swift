import Foundation
import XCTest

@testable import SafariBrowser

final class DialogTreeScannerTests: XCTestCase {
    struct Node: Sendable {
        var role = "AXGroup"
        var subrole: String?
        var children: [Int] = []
        var id = 0
        var text: String?
        var title: String?
        var editable: Bool? = false
        /// The button that it names as cancelling it.
        var cancel: Int?
        var identifier: String?
    }
    /// Holds a read of the provider. How long it takes is up to the test, and not to how busy the machine is (#556).
    final class Gate: @unchecked Sendable {
        private let opened = DispatchSemaphore(value: 0)
        private let lock = NSLock()
        private var reached = false
        var isReached: Bool { lock.withLock { reached } }
        /// A caller that waits for its worker gets the real answer after 30 s, and the test fails instead of hanging.
        func pass() {
            lock.withLock { reached = true }
            _ = opened.wait(timeout: .now() + 30)
            opened.signal()
        }
        func open() { opened.signal() }
    }
    /// Asks a probe whose worker stays at `operation`. `ask` gets the probe and the budget, `then` runs while the worker is
    /// still there. A busy machine can use up the budget before the worker gets to the read, and can make any wait longer.
    /// Such an attempt says nothing, so this asks again, with a new probe, until the worker was at the read and the caller
    /// was back in time. A caller that does not keep to its budget is late every time, and one that lets go of the worker
    /// fails in `then`. What `then` asks finds the worker busy and has to be back at once: one that waits for the worker
    /// first is back after the 0.8 s that a probe has, every time.
    static func askWhileHeld(at operation: String, file: StaticString = #filePath, line: UInt = #line,
                             _ ask: (GlobalDialogProbe, TimeInterval) -> Void, then: (GlobalDialogProbe) -> Void) {
        let budget = 0.05, limit = 0.15, atOnce = 0.4
        var waits: [TimeInterval] = []   // of the attempts whose worker was at the read when the caller came back
        var next: [TimeInterval] = []    // and how long `then` took in them
        let end = ProcessInfo.processInfo.systemUptime + 30
        repeat {
            let gate = Gate(), worker = BoundedAXWorker()
            var held = dialog
            held.held = (operation, gate)
            let provider = held
            let global = GlobalDialogProbe(worker: worker) { provider }
            let start = ProcessInfo.processInfo.systemUptime
            ask(global, budget)
            let wait = ProcessInfo.processInfo.systemUptime - start
            if gate.isReached {
                waits.append(wait)
                XCTAssertFalse(worker.isQuiescent, "\(operation): the worker is still at the read", file: file, line: line)
                let asked = ProcessInfo.processInfo.systemUptime
                then(global)
                next.append(ProcessInfo.processInfo.systemUptime - asked)
            }
            gate.open()
        } while !(waits.contains { $0 < limit } && next.contains { $0 < atOnce }) && waits.count < 10 && ProcessInfo.processInfo.systemUptime < end
        XCTAssertFalse(waits.isEmpty, "\(operation): the worker never got to the read", file: file, line: line)
        XCTAssertLessThan(waits.min() ?? 0, limit, "\(operation): the caller waited longer than its budget", file: file, line: line)
        XCTAssertLessThan(next.min() ?? 0, atOnce, "\(operation): the next caller waited for the busy worker", file: file, line: line)
    }
    /// Charge the exact simulated AX latency in addition to real work. A coalesced host
    /// timer must not turn a short probe into a read that exceeds the entire scan budget.
    /// The worker and its caller still have their original independent wall-clock bounds.
    final class ReadClock: @unchecked Sendable {
        private let lock = NSLock()
        private var offset: TimeInterval = 0
        func advance(_ interval: TimeInterval) { lock.withLock { offset += interval } }
        func now() -> DispatchTime { lock.withLock { DispatchTime.now() + offset } }
    }

    struct Provider: DialogProbeProvider {
        var readClock: ReadClock?
        func spend(_ seconds: Float) {
            if let readClock { readClock.advance(Double(seconds)) }
            else { Thread.sleep(forTimeInterval: Double(seconds)) }
        }
        var roots: [Int] = [1]
        var nodes: [Int: DialogTreeScannerTests.Node] = [1: .init(role: "AXWindow", id: 42)]
        var fail: String?
        var deny = false
        /// The read that stays until the test lets it go on.
        var held: (operation: String, gate: Gate)?
        var minimumRoleTimeout: Float = 0
        var unreadableNodes: Set<Int> = []
        var slowNodes: Set<Int> = []
        var failFirstRoleOf: Int?
        var firstRoleOf: (node: Int, role: String)?
        var failFirstChildrenOfRoot = false
        /// What the first read of a subrole answers, nil for a failure.
        var firstSubroleOf: (node: Int, subrole: String?)?
        let subroles = CurrentWindowDialogProbeTests.Reads()
        /// A role that takes all the time it is given.
        var slowRoleOf: Int?
        /// The same for the button that cancels.
        var slowCancel = false
        /// The same for a subrole.
        var slowSubroleOf: Int?
        /// A role that is answered, but only after this time.
        var lateRoleOf: (node: Int, after: TimeInterval)?
        let reads = CurrentWindowDialogProbeTests.Reads()
        var firstChildrenOfRoot: [Int]?
        let listings = CurrentWindowDialogProbeTests.Reads()
        func check(_ op: String) throws {
            if let held, held.operation == op { held.gate.pass() }
            if fail == op { throw DialogProbeReadError.unavailable }
        }
        func windows(timeout: Float) throws -> [Int] {
            if deny { throw DialogProbeReadError.accessibilityDenied }
            try check("windows")
            return roots
        }
        func windowID(_ node: Int, timeout: Float) throws -> Int {
            try check("id")
            return nodes[node]!.id
        }
        func role(_ node: Int, timeout: Float) throws -> String {
            if slowNodes.contains(node) { Thread.sleep(forTimeInterval: 1) }
            if unreadableNodes.contains(node) { throw DialogProbeReadError.unavailable }
            guard timeout >= minimumRoleTimeout else { throw DialogProbeReadError.unavailable }
            try check("role")
            if slowRoleOf == node {
                spend(timeout)
                throw DialogProbeReadError.unavailable
            }
            if let late = lateRoleOf, late.node == node { Thread.sleep(forTimeInterval: late.after) }
            if failFirstRoleOf == node, reads.next() == 1 { throw DialogProbeReadError.unavailable }
            if let first = firstRoleOf, first.node == node, reads.next() == 1 { return first.role }
            return nodes[node]!.role
        }
        func subrole(_ node: Int, timeout: Float) throws -> String? {
            try check("subrole")
            if slowSubroleOf == node {
                spend(timeout)
                throw DialogProbeReadError.unavailable
            }
            if let first = firstSubroleOf, first.node == node, subroles.next() == 1 {
                guard let subrole = first.subrole else { throw DialogProbeReadError.unavailable }
                return subrole
            }
            return nodes[node]!.subrole
        }
        func children(_ node: Int, timeout: Float) throws -> [Int] {
            try check("children")
            if node == 1, failFirstChildrenOfRoot, listings.next() == 1 { throw DialogProbeReadError.unavailable }
            if node == 1, let firstChildrenOfRoot, listings.next() == 1 { return firstChildrenOfRoot }
            return nodes[node]!.children
        }
        func valueIsSettable(_ node: Int, timeout: Float) throws -> Bool? {
            try check("editable")
            return nodes[node]!.editable
        }
        func text(_ node: Int, timeout: Float) throws -> String? {
            try check("text")
            return nodes[node]!.text
        }
        func buttonTitle(_ node: Int, timeout: Float) throws -> String? {
            try check("title")
            return nodes[node]!.title
        }
        func cancelButton(_ node: Int, timeout: Float) throws -> Int? {
            try check("cancel")
            if slowCancel {
                Thread.sleep(forTimeInterval: TimeInterval(timeout))
                throw DialogProbeReadError.unavailable
            }
            return nodes[node]!.cancel
        }
        func identifier(_ node: Int, timeout: Float) throws -> String? {
            try check("identifier")
            return nodes[node]!.identifier
        }
    }
    static var dialog: Provider {
        Provider(nodes: [
            1: Node(role: "AXWindow", children: [2], id: 42),
            2: Node(subrole: "AXDialog", children: [3, 4, 6, 7]),
            3: Node(role: "AXStaticText", text: "Source"),
            4: Node(role: "AXScrollArea", children: [5]),
            5: Node(role: "AXTextArea", text: "Body"),
            6: Node(role: "AXButton", title: "Cancel"),
            7: Node(role: "AXButton", title: "Continue"),
        ])
    }
    func scan(_ provider: Provider, _ scanner: DialogTreeScanner<Provider> = .init()) -> DialogTreeSnapshot<Int> {
        scanner.scan(provider: provider, deadline: .now() + 0.7)
    }
    func testReadMayUseRemainingBudgetInsteadOfPrematurePerReadTimeout() {
        // Real 15-window scan failed AXRole at a 40ms per-read timeout even
        // though the complete scan returned after 595ms of an 800ms budget.
        // Model a responsive provider requiring 60ms, within the caller budget.
        let provider = Provider(minimumRoleTimeout: 0.06)
        let result = DialogTreeScanner<Provider>().scan(provider: provider, deadline: .now() + 0.2)
        XCTAssertTrue(result.isComplete)
        XCTAssertEqual(result.scanResult, .none)
        // A genuinely insufficient deadline must remain incomplete.
        let short = DialogTreeScanner<Provider>().scan(provider: provider, deadline: .now() + 0.01)
        XCTAssertFalse(short.isComplete)
        XCTAssertEqual(short.scanResult, .inspectionIncomplete)
    }

    func testFifteenClearWindowsAreCompletelyInspected() {
        let p = Provider(
            roots: Array(1...15),
            nodes: Dictionary(uniqueKeysWithValues: (1...15).map { ($0, Node(role: "AXWindow", id: $0)) }))
        let start = Date()
        let result = scan(p)
        XCTAssertTrue(result.isComplete)
        XCTAssertTrue(result.candidates.isEmpty)
        XCTAssertLessThan(Date().timeIntervalSince(start), 1)
    }
    func testDialogTextAndButtonElementsShareOneOrderedSnapshot() {
        let result = scan(Self.dialog)
        XCTAssertTrue(result.isComplete)
        XCTAssertEqual(result.candidates.count, 1)
        guard let found = result.candidates.first else { return }
        XCTAssertEqual(found.windowID, 42)
        XCTAssertEqual(found.dialog, .init(message: "Source Body", buttons: ["Cancel", "Continue"]))
        XCTAssertEqual(found.buttons.map(\.element), [6, 7])
        XCTAssertEqual(found.buttons.map(\.title), found.dialog.buttons)
    }
    func testEveryFailedReadPreventsACompleteSingleCandidate() {
        for op in ["windows", "id", "role", "subrole", "children", "editable", "text", "title"] {
            var p = Self.dialog
            p.fail = op
            XCTAssertFalse(scan(p).isComplete, op)
        }
    }
    func testWindowAndTraversalLimitsNeverProveAbsence() {
        var p = Provider()
        p.roots = [1, 8]
        p.nodes[8] = Node(role: "AXWindow", id: 99)
        XCTAssertFalse(scan(p, .init(maxWindows: 1)).isComplete)
        XCTAssertFalse(scan(Self.dialog, .init(maxNodes: 1)).isComplete)
        XCTAssertFalse(scan(Self.dialog, .init(maxDepth: 0)).isComplete)
        XCTAssertFalse(scan(Self.dialog, .init(maxDetailNodes: 1)).isComplete)
        XCTAssertFalse(scan(Self.dialog, .init(maxDetailDepth: 0)).isComplete)
    }
    func testInvalidDuplicateOrNonWindowRootsAreIncomplete() {
        for id in [0, -1] { XCTAssertFalse(scan(Provider(nodes: [1: Node(role: "AXWindow", id: id)])).isComplete) }
        XCTAssertFalse(scan(Provider(roots: [1, 1])).isComplete)
        XCTAssertFalse(scan(Provider(nodes: [1: Node(role: "AXApplication", id: 42)])).isComplete)
    }
    func testNativeDialogInSecondWindowAndMultipleCandidates() {
        var p = Self.dialog
        p.roots = [8, 1]
        p.nodes[8] = Node(role: "AXWindow", children: [9], id: 99)
        p.nodes[9] = Node(subrole: "AXDialog")
        let result = scan(p)
        XCTAssertTrue(result.isComplete)
        XCTAssertEqual(result.candidates.map(\.windowID), [99, 42])
    }
    func testWebAreaDialogsAreExcludedFromDiscoveryAndDetails() {
        var p = Provider(nodes: [
            1: Node(role: "AXWindow", children: [2], id: 42), 2: Node(role: "AXWebArea", children: [3]),
            3: Node(subrole: "AXDialog"),
        ])
        XCTAssertTrue(scan(p).isComplete)
        XCTAssertTrue(scan(p).candidates.isEmpty)
        p = Self.dialog
        p.nodes[2]!.children.append(8)
        p.nodes[8] = Node(role: "AXWebArea", children: [9])
        p.nodes[9] = Node(role: "AXStaticText", text: "Page text")
        let result = scan(p)
        XCTAssertTrue(result.isComplete)
        XCTAssertEqual(result.candidates.first?.dialog.message, "Source Body")
    }
    /// A window of Safari 27.4 whose tab shows a PDF, as it was read from it (#345): there is no web area, and the text of
    /// the document is as deep as this look goes.
    private static func pdfWindow(role: String = "AXGroup", subrole: String? = "AXPDFPluginSubrole") -> Provider {
        Provider(nodes: [
            1: Node(role: "AXWindow", subrole: "AXStandardWindow", children: [2, 11], id: 42), 2: Node(role: "AXSplitGroup", children: [3]),
            3: Node(role: "AXTabGroup", children: [4]), 4: Node(children: [5]), 5: Node(children: [6]),
            6: Node(role: role, subrole: subrole, children: [7]), 7: Node(role: "AXPage", children: [8]), 8: Node(children: [9]), 9: Node(children: [10]),
            10: Node(role: "AXStaticText", text: "Text of the document"), 11: Node(role: "AXToolbar"),
        ])
    }
    // spectra-scenario: global-dialog-inspection / A tab that shows a PDF / the document is not looked into
    func testADocumentInATabIsNotLookedInto() {
        XCTAssertTrue(scan(Self.pdfWindow()).isComplete)
        XCTAssertTrue(scan(Self.pdfWindow()).candidates.isEmpty)
        XCTAssertFalse(scan(Self.pdfWindow(subrole: nil)).isComplete)   // the same levels of anything else are native UI
        XCTAssertFalse(scan(Self.pdfWindow(role: "AXScrollArea")).isComplete)
        // Nor when the window itself was taken for a dialog, because its toolbar could not be read.
        var unread = Self.pdfWindow()
        unread.nodes[1]!.subrole = "AXDialog"; unread.nodes[7]!.subrole = "AXDialog"
        unread.nodes[1]!.children = [2, 12]; unread.unreadableNodes = [12]; unread.nodes[12] = Node()
        XCTAssertEqual(scan(unread).candidates.map(\.element), [1])
        // A sheet over the window is found, and what the document calls a dialog is not one.
        var p = Self.pdfWindow()
        p.nodes[7]!.subrole = "AXDialog"
        XCTAssertTrue(scan(p).candidates.isEmpty)
        p.nodes[1]!.children.append(20)
        p.nodes[20] = Node(role: "AXSheet", children: [21]); p.nodes[21] = Node(role: "AXButton", title: "OK")
        XCTAssertTrue(scan(p).isComplete)
        XCTAssertEqual(scan(p).candidates.map(\.dialog.buttons), [["OK"]])
    }
    // spectra-scenario: global-dialog-inspection / The Caps Lock indicator / it is no dialog
    func testTheCapsLockIndicatorIsNoDialog() {
        var p = Self.dialog
        p.roots = [30, 1]
        p.nodes[30] = Node(role: "AXWindow", subrole: "AXDialog", children: [31], id: 77)
        p.nodes[31] = Node(role: "AXButton", title: "", identifier: "Capslock")
        for scanner in [DialogTreeScanner<Provider>(), DialogTreeScanner<Provider>(sharesTimeBetweenWindows: true)] {
            let result = scanner.scan(provider: p, deadline: .now() + 0.7)
            XCTAssertTrue(result.isComplete); XCTAssertEqual(result.candidates.map(\.windowID), [42]); XCTAssertEqual(result.observedWindowIDs, [42, 77])
        }
        // Anything else about it, and it is a dialog as before.
        for change in [{ $0.nodes[31]!.identifier = "OK" }, { $0.fail = "identifier" }, { $0.nodes[31]!.identifier = nil }, { $0.nodes[31]!.role = "AXGroup" },
                       { $0.nodes[30]!.children = [31, 32]; $0.nodes[32] = Node(role: "AXStaticText", text: "Leave?") },
                       { $0.nodes[31]!.identifier = "capslock" }] as [(inout Provider) -> Void] {
            var other = p; change(&other)
            XCTAssertTrue(scan(other).candidates.contains { $0.windowID == 77 })
        }
    }
    func testAbsentOptionalTextAndUnnamedButtonsDoNotShiftNamedButtonElements() {
        var p = Self.dialog
        p.nodes[3]!.text = nil
        p.nodes[2]!.children.insert(8, at: 3)
        p.nodes[8] = Node(role: "AXButton", title: "")
        let result = scan(p)
        XCTAssertTrue(result.isComplete)
        XCTAssertEqual(result.candidates.first?.dialog.message, "Body")
        XCTAssertEqual(result.candidates.first?.dialog.buttons, ["Cancel", "Continue"])
        XCTAssertEqual(result.candidates.first?.buttons.map(\.element), [6, 7])
    }

    func testNestedNativeDialogIsRetainedAsAnAmbiguousCandidate() {
        var p = Self.dialog
        p.nodes[4]!.subrole = "AXDialog"
        let result = scan(p)
        XCTAssertFalse(result.isComplete)
        XCTAssertEqual(result.candidates.count, 2)
        XCTAssertEqual(result.scanResult, .many(messages: ["Source", ""]))
        XCTAssertEqual(result.candidates.first?.buttons.map(\.element), [6, 7])
        let press = DialogPressExecutor.perform(
            snapshot: result, deadline: .now() + 0.7, session: .init { [:] },
            decide: { _ in
                XCTFail("ambiguous candidates must not decide")
                return 0
            },
            press: { _, _ in
                XCTFail("ambiguous candidates must not press")
                return .pressed
            })
        XCTAssertEqual(press, .ambiguous(messages: ["Source", ""]))
    }

    func testRootModalSubroleIsDetectedInsteadOfReportedClear() {
        for subrole in ["AXDialog", "AXSystemDialog"] {
            let p = Provider(nodes: [
                1: Node(role: "AXWindow", subrole: subrole, children: [3], id: 42),
                3: Node(role: "AXStaticText", text: "App modal"),
            ])
            XCTAssertEqual(scan(p).scanResult, .one(.init(message: "App modal", buttons: [])))
        }
    }

    /// #333: a web page window that reports a dialog subrole, with its toolbar and its tab bar.
    private func browserWindow(_ subrole: String = "AXDialog", below: [Int: Node] = [:], children: [Int] = []) -> Provider {
        Provider(nodes: [
            1: Node(role: "AXWindow", subrole: subrole, children: children + [2, 5], id: 42),
            2: Node(role: "AXToolbar", children: [3]),
            3: Node(role: "AXButton", title: "Reload"),
            5: Node(role: "AXOpaqueProviderGroup", subrole: "AXOpaqueProviderList", children: [6]),
            6: Node(role: "AXRadioButton", subrole: "AXTabButton", title: "A page"),
        ].merging(below) { $1 })
    }

    // spectra-scenario: global-dialog-inspection / A web page window that reports a dialog subrole / its toolbar has buttons
    func testABrowserWindowIsNotItselfADialog() {
        for subrole in ["AXDialog", "AXSystemDialog"] {
            let result = scan(browserWindow(subrole))
            XCTAssertEqual(result.scanResult, .none)
            XCTAssertTrue(result.isComplete)
        }
        var tabBarOnly = browserWindow()
        tabBarOnly.nodes[1]!.children = [5]
        XCTAssertEqual(scan(tabBarOnly).scanResult, .none)
        tabBarOnly.nodes[1]!.children = [6] // a tab button alone does not make a browser window
        XCTAssertEqual(scan(tabBarOnly).candidates.count, 1)
        // What else has its role, or its subrole, is no tab bar.
        for node in [Node(role: "AXOpaqueProviderGroup", subrole: "AXCollectionList"), Node(role: "AXGroup", subrole: "AXOpaqueProviderList")] {
            tabBarOnly.nodes[5] = node
            tabBarOnly.nodes[1]!.children = [5]
            XCTAssertEqual(scan(tabBarOnly).candidates.map(\.element), [1], "\(node)")
        }
    }

    /// The toolbar of a sheet, or of a group inside a dialog window, belongs to the dialog.
    func testAToolbarInsideADialogIsPartOfIt() {
        let bars: [Int: Node] = [
            2: Node(role: "AXToolbar", children: [3]), 3: Node(role: "AXButton", title: "Share"),
            5: Node(role: "AXOpaqueProviderGroup", subrole: "AXOpaqueProviderList", children: [6]), 6: Node(role: "AXButton", title: "General"),
        ]
        let sheet = Provider(nodes: [1: Node(role: "AXWindow", children: [7], id: 42), 7: Node(role: "AXSheet", children: [2, 5])].merging(bars) { $1 })
        let window = Provider(nodes: [1: Node(role: "AXWindow", subrole: "AXDialog", children: [7], id: 42), 7: Node(children: [2, 5])].merging(bars) { $1 })
        for provider in [sheet, window] {
            XCTAssertEqual(scan(provider).scanResult, .one(.init(message: "", buttons: ["Share", "General"])))
        }
    }

    // spectra-scenario: global-dialog-inspection / A web page window that reports a dialog subrole / with a sheet
    func testASheetOfSuchAWindowIsFoundAlone() {
        let result = scan(browserWindow(below: [
            7: Node(role: "AXSheet", children: [8, 9]),
            8: Node(role: "AXStaticText", text: "Save as"),
            9: Node(role: "AXButton", title: "Cancel"),
        ], children: [7]))
        XCTAssertEqual(result.scanResult, .one(.init(message: "Save as", buttons: ["Cancel"])))
    }

    /// Whether it is a browser window is not known: it stays a candidate, and nothing may be pressed on it.
    func testAWindowWhoseChildrenCannotBeReadStaysAnIncompleteCandidate() {
        var p = Provider(nodes: [
            1: Node(role: "AXWindow", subrole: "AXDialog", children: [2], id: 42),
            2: Node(role: "AXButton", title: "OK"),
        ])
        XCTAssertEqual(scan(p).scanResult, .one(.init(message: "", buttons: ["OK"])))
        p.failFirstRoleOf = 2 // it could be a toolbar, so nothing of it is in the candidate
        let result = scan(p)
        XCTAssertFalse(result.isComplete)
        XCTAssertEqual(result.candidates.map(\.element), [1])
        XCTAssertEqual(result.candidates.first?.dialog.buttons, [])
        XCTAssertEqual(result.scanResult, .inspectionIncomplete)
        var browser = browserWindow()
        browser.nodes[1]!.children = [4, 2] // 4 could not be read when the window was judged
        browser.nodes[4] = Node()
        browser.failFirstRoleOf = 4
        XCTAssertEqual(scan(browser).scanResult, .inspectionIncomplete)
        // The toolbar after it settles what the window is, and only the sheet is left.
        browser = browserWindow(below: [4: Node(), 7: Node(role: "AXSheet")])
        browser.nodes[1]!.children = [4, 2, 7]
        browser.failFirstRoleOf = 4
        XCTAssertEqual(scan(browser).candidates.map(\.element), [7])
    }

    /// The list of the children cannot be read at first; what a second read has was not judged.
    func testAWindowWhoseListOfChildrenCannotBeReadHasNoControls() {
        var p = browserWindow(below: [7: Node(role: "AXButton", title: "OK")], children: [7])
        p.failFirstChildrenOfRoot = true
        let result = scan(p)
        XCTAssertEqual(result.candidates.map(\.element), [1])
        XCTAssertEqual(result.candidates.first?.dialog.buttons, [])
        XCTAssertEqual(result.scanResult, .inspectionIncomplete)
    }

    /// The child that was a button when the window was judged says toolbar afterwards, and the other way round.
    func testTheRoleOfAChildIsReadOnce() {
        for (first, then) in [("AXButton", "AXToolbar"), ("AXToolbar", "AXButton")] {
            var p = Provider(nodes: [
                1: Node(role: "AXWindow", subrole: "AXDialog", children: [2], id: 42),
                2: Node(role: then, title: "OK"),
            ])
            p.firstRoleOf = (2, first)
            let result = scan(p)
            XCTAssertTrue(result.isComplete)
            XCTAssertEqual(result.scanResult, first == "AXToolbar" ? .none : .one(.init(message: "", buttons: ["OK"])))
            XCTAssertEqual(p.reads.next(), 2, "read once")
        }
    }

    func testAToolbarThatReportsADialogSubroleIsNotADialog() {
        var p = browserWindow()
        p.nodes[2]!.subrole = "AXDialog"
        XCTAssertEqual(scan(p).scanResult, .none)
        p.nodes[1]!.children = [5, 2] // the tab bar is found first
        XCTAssertEqual(scan(p).scanResult, .none)
    }

    /// Whether the window itself calls itself a dialog makes no difference to its toolbar; a sheet below it is found.
    func testTheToolbarOfAWindowThatReportsNoDialogIsNotOneEither() {
        var p = browserWindow()
        p.nodes[1]!.subrole = nil
        p.nodes[2]!.subrole = "AXDialog"
        XCTAssertEqual(scan(p).scanResult, .none)
        p.nodes[2]!.children = [3, 7]
        p.nodes[7] = Node(role: "AXSheet", children: [9])
        p.nodes[9] = Node(role: "AXButton", title: "Cancel")
        XCTAssertEqual(scan(p).scanResult, .one(.init(message: "", buttons: ["Cancel"])))
    }

    /// The subrole of a toolbar decides nothing, so a toolbar that does not give it is walked all the same.
    func testASheetBelowAToolbarWhoseSubroleCannotBeReadIsFound() {
        var p = browserWindow()
        p.nodes[1]!.subrole = nil
        p.firstSubroleOf = (2, nil)
        p.nodes[2]!.children = [3, 7]
        p.nodes[7] = Node(role: "AXSheet", children: [9])
        p.nodes[9] = Node(role: "AXButton", title: "Cancel")
        XCTAssertEqual(scan(p).scanResult, .one(.init(message: "", buttons: ["Cancel"])))
    }

    /// A child that two windows list is asked once in a scan: the second window is judged by the same answer.
    func testAChildOfTwoWindowsIsReadOnce() {
        var p = browserWindow()
        p.roots = [1, 8]
        p.nodes[1]!.children = [5, 2]
        p.nodes[2] = Node(role: "AXToolbar", title: "OK")
        p.nodes[8] = Node(role: "AXWindow", subrole: "AXDialog", children: [2], id: 99)
        p.firstRoleOf = (2, "AXButton")
        let result = scan(p)
        XCTAssertEqual(p.reads.next(), 2, "read once")
        XCTAssertEqual(result.candidates.map(\.element), [8], "a button does not make it a browser window")
        XCTAssertEqual(result.scanResult, .inspectionIncomplete)
    }

    /// The tab bar is told by its subrole, which could be another one, or readable, the second time.
    func testTheSubroleOfAChildIsReadOnce() {
        var p = browserWindow()
        p.nodes[1]!.children = [5]
        p.nodes[5]!.subrole = "AXDialog"
        p.firstSubroleOf = (5, "AXOpaqueProviderList")
        XCTAssertEqual(scan(p).scanResult, .none)
        p = browserWindow()
        p.nodes[1]!.children = [5]
        p.nodes[5] = Node(role: "AXOpaqueProviderGroup", children: [3])
        p.firstSubroleOf = (5, nil)
        let result = scan(p)
        XCTAssertFalse(result.isComplete)
        XCTAssertEqual(result.candidates.map(\.dialog.buttons), [[]])
    }

    func testAChildListedTwiceIsReadOnce() {
        var p = Provider(nodes: [
            1: Node(role: "AXWindow", subrole: "AXDialog", children: [2, 2], id: 42),
            2: Node(role: "AXToolbar", title: "OK"),
        ])
        p.firstRoleOf = (2, "AXButton")
        let result = scan(p)
        XCTAssertFalse(result.isComplete)
        XCTAssertEqual(result.candidates.map(\.dialog.buttons), [["OK"]])
    }

    /// The sheet is found by the role read when the window was judged, and its details go by the same one.
    func testTheDetailsOfASheetGoByTheRoleItWasFoundBy() {
        var p = browserWindow(below: [7: Node(role: "AXWebArea", children: [9]), 9: Node(role: "AXButton", title: "Cancel")], children: [7])
        p.firstRoleOf = (7, "AXSheet")
        XCTAssertEqual(scan(p).scanResult, .one(.init(message: "", buttons: ["Cancel"])))
    }

    /// A child that does not answer takes half of the time at most: the sheet before it is still found.
    func testASlowChildLeavesTimeForTheSheetNextToIt() {
        for slow in ["role", "subrole"] {
            var p = browserWindow(below: [
                4: Node(role: "AXOpaqueProviderGroup"), 7: Node(role: "AXSheet", children: [9]), 9: Node(role: "AXButton", title: "Cancel"),
            ], children: [7, 4])
            if slow == "role" { p.slowRoleOf = 4 } else { p.slowSubroleOf = 4 }
            let result = DialogTreeScanner<Provider>().scan(provider: p, deadline: .now() + 0.8)
            XCTAssertFalse(result.isComplete, slow)
            XCTAssertTrue(result.candidates.contains { $0.element == 7 }, "\(slow) \(result.candidates.map(\.element))")
        }
    }

    /// A child that answers late, but does: judging the window had ended, so what comes after it was not judged, and
    /// the candidate must not be pressed even though every read succeeded.
    func testAWindowThatWasNotJudgedToTheEndIsIncomplete() {
        let button = Node(role: "AXButton", title: "OK")
        let tabBar = Node(role: "AXOpaqueProviderGroup", subrole: "AXOpaqueProviderList", children: [6])
        for (last, buttons) in [(button, ["Cancel", "OK"]), (tabBar, ["Cancel"])] {
            var p = Provider(nodes: [
                1: Node(role: "AXWindow", subrole: "AXDialog", children: [2, 5], id: 42),
                2: Node(role: "AXButton", title: "Cancel"), 5: last, 6: Node(role: "AXButton", title: "New Tab"),
            ])
            p.lateRoleOf = (2, 1.6)
            let result = DialogTreeScanner<Provider>().scan(provider: p, deadline: .now() + 3)
            XCTAssertEqual(result.scanResult, .inspectionIncomplete)
            XCTAssertEqual(result.candidates.map(\.dialog.buttons), [buttons])
        }
    }

    /// Only the toolbar directly under a listed window is known not to be a dialog.
    func testAToolbarFurtherDownThatReportsADialogSubroleIsOne() {
        let p = Provider(nodes: [
            1: Node(role: "AXWindow", children: [2], id: 42), 2: Node(role: "AXWindow", children: [3]),
            3: Node(role: "AXToolbar", subrole: "AXDialog", children: [4]), 4: Node(role: "AXButton", title: "OK"),
        ])
        XCTAssertEqual(scan(p).scanResult, .one(.init(message: "", buttons: ["OK"])))
    }

    /// The limit of the walk is not that of the details: a sheet behind it is still there, and a toolbar adds nothing.
    func testTheChildrenBeyondTheLimitOfTheWalkAreStillLookedAt() {
        let p = browserWindow(below: [7: Node(role: "AXSheet"), 9: Node(role: "AXButton", title: "OK")], children: [9, 7])
        var scanner = DialogTreeScanner<Provider>()
        scanner.maxNodes = 1
        let result = scanner.scan(provider: p, deadline: .now() + 0.8)
        XCTAssertFalse(result.isComplete)
        XCTAssertEqual(result.candidates.map(\.element), [1, 7])
        XCTAssertEqual(result.candidates.first?.dialog.buttons, ["OK"])
    }

    /// The second read of the children would have a toolbar in it.
    func testTheDetailsAreReadFromTheChildrenTheWindowWasJudgedBy() {
        var p = browserWindow()
        p.nodes[7] = Node(role: "AXButton", title: "OK")
        p.firstChildrenOfRoot = [7]
        XCTAssertEqual(scan(p).scanResult, .one(.init(message: "", buttons: ["OK"])))
    }

    func testRepeatedNodesAndCyclesRemainUnknownWithoutInventingExtraCandidates() {
        var p = Self.dialog
        p.nodes[1]!.children.append(2)
        let repeated = scan(p)
        XCTAssertFalse(repeated.isComplete)
        XCTAssertEqual(repeated.candidates.count, 1)
        p = Self.dialog
        p.nodes[2]!.children.append(2)
        let cycle = scan(p)
        XCTAssertFalse(cycle.isComplete)
        XCTAssertEqual(cycle.candidates.count, 1)
    }

    func testSharedNodeAcrossDiscoveryAndDetailsCannotAuthorizePress() {
        for crossWindow in [false, true] {
            var p = Self.dialog
            if crossWindow {
                p.roots.append(8)
                p.nodes[8] = Node(role: "AXWindow", children: [3], id: 99)
            } else {
                p.nodes[1]!.children.append(3)
            }
            let result = scan(p)
            XCTAssertFalse(result.isComplete)
            XCTAssertEqual(result.candidates.count, 1)
            XCTAssertEqual(result.scanResult, .inspectionIncomplete)
            let pressed = DialogPressExecutor.perform(
                snapshot: result, deadline: .now() + 0.7, session: .init { [:] },
                decide: { _ in
                    XCTFail("shared reference must not authorize a decision")
                    return 0
                },
                press: { _, _ in
                    XCTFail("shared reference must not authorize a press")
                    return .pressed
                })
            XCTAssertEqual(pressed, .inspectionIncomplete)
        }
    }

    func testExpiredDeadlineAndUnknownMessageMetadataAreIncomplete() {
        XCTAssertFalse(DialogTreeScanner<Provider>().scan(provider: Self.dialog, deadline: .now() - 1).isComplete)
        var p = Self.dialog
        p.nodes[5]!.editable = nil
        XCTAssertFalse(scan(p).isComplete)
    }
}
