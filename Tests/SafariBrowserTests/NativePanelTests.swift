import XCTest
@testable import SafariBrowser

/// #386: the panels that macOS draws for Safari. The trees are those that a file chooser, a save panel and a print panel
/// have on macOS 27.4, read by role and identifier; the folders and files in them are as many as a Mac can have.
final class NativePanelTests: XCTestCase {
    typealias Provider = DialogTreeScannerTests.Provider
    typealias Node = DialogTreeScannerTests.Node

    /// The panel that chooses a file, over the page of window 42: a side bar with `folders` rows, one of them with a button
    /// that ejects a disk, and the files of a folder below the browser.
    static func fileChooser(folders: Int = 58, files: Int = 80) -> Provider {
        var nodes: [Int: Node] = [
            1: Node(role: "AXWindow", children: [2, 10], id: 42),
            2: Node(role: "AXSplitGroup", children: [3]), 3: Node(role: "AXWebArea"),
            10: Node(role: "AXSheet", children: [11], identifier: "open-panel"),
            11: Node(role: "AXSplitGroup", children: [12, 13, 14, 15, 16, 17, 18]),
            12: Node(role: "AXScrollArea", children: [20]),
            13: Node(role: "AXSplitGroup", children: [21]),
            14: Node(role: "AXStaticText", text: "Choose a file to upload"),
            15: Node(role: "AXPopUpButton", identifier: "where popup"),
            16: Node(role: "AXTextField", editable: true, identifier: "Search"),
            17: Node(role: "AXButton", title: "取消", identifier: "CancelButton"),
            18: Node(role: "AXButton", title: "上傳", identifier: "OKButton"),
            20: Node(role: "AXOutline", children: (0..<folders).map { 1000 + 10 * $0 }),
            21: Node(role: "AXBrowser", children: (0..<files).map { 5000 + 10 * $0 }),
        ]
        for row in 0..<folders {
            let n = 1000 + 10 * row
            nodes[n] = Node(role: "AXRow", children: [n + 1]); nodes[n + 1] = Node(role: "AXCell", children: [n + 2, n + 3])
            nodes[n + 2] = Node(role: "AXStaticText", text: "folder \(row)"); nodes[n + 3] = Node(role: row == 3 ? "AXButton" : "AXImage", title: row == 3 ? "退出" : nil)
        }
        for file in 0..<files {
            let n = 5000 + 10 * file
            nodes[n] = Node(children: [n + 1]); nodes[n + 1] = Node(role: "AXTextField", text: "file \(file)", editable: false)
        }
        return Provider(nodes: nodes)
    }

    private func observe(_ provider: Provider) -> WindowDialogObservation {
        WindowDialogObservation(snapshot: DialogTreeScanner<Provider>().scan(provider: provider, deadline: .now() + 5))
    }

    // spectra-scenario: global-dialog-inspection / A panel that chooses a file / the panel that chooses a file
    func testAFileChooserIsReadWholeWithoutTheNamesInIt() throws {
        let seen = observe(Self.fileChooser())
        XCTAssertFalse(seen.isIncomplete)
        guard case .one(let dialog) = seen.scanResult else { return XCTFail("\(seen.scanResult)") }
        XCTAssertEqual(dialog.message, "Choose a file to upload")
        XCTAssertEqual(dialog.buttons, ["取消", "上傳"], "the button that ejects a disk is no button of the panel")
        for role in ["AXOutline", "AXTable", "AXBrowser", "AXList", "AXGrid"] {
            var other = Self.fileChooser(); other.nodes[20]!.role = role; other.nodes[21]!.role = role
            XCTAssertEqual(observe(other).scanResult, seen.scanResult, role)
        }
    }

    // spectra-scenario: global-dialog-inspection / A panel that chooses a file / the warning of a command
    func testTheWarningOfACommandHasNoNamesOfFolders() {
        let provider = Self.fileChooser()
        let probe = BoundedDialogProbe(provider: { provider })
        // A busy machine can use up the 95 ms; then nothing was seen, and it asks again.
        for _ in 0..<50 {
            guard case .present(let dialog) = probe.check(windowKey: .id(42)) else { continue }
            XCTAssertEqual(dialog.message, "Choose a file to upload"); XCTAssertEqual(dialog.buttons, ["取消", "上傳"])
            return
        }
        XCTFail("the panel was never seen")
    }

    // spectra-scenario: global-dialog-inspection / The button that cancels / a panel that chooses or saves a file
    func testTheCancelButtonOfAFilePanelIsKnownByItsIdentifier() throws {
        func cancel(_ provider: Provider) -> Int? {
            DialogTreeScanner<Provider>().scan(provider: provider, deadline: .now() + 5).candidates.first?.cancel
        }
        for panel in ["open-panel", "save-panel"] {
            var one = Self.fileChooser(); one.nodes[10]!.identifier = panel
            XCTAssertEqual(cancel(one), 17, panel)
        }
        // The dialog's own word comes first.
        var named = Self.fileChooser(); named.nodes[10]!.cancel = 18
        XCTAssertEqual(cancel(named), 18)
        // Not one of these two panels, two such buttons, or an identifier that cannot be read: none.
        var other = Self.fileChooser(); other.nodes[10]!.identifier = "something"
        XCTAssertNil(cancel(other))
        var two = Self.fileChooser(); two.nodes[18]!.identifier = "CancelButton"
        XCTAssertNil(cancel(two))
        var unread = Self.fileChooser(); unread.fail = "identifier"
        XCTAssertNil(cancel(unread))
        XCTAssertFalse(observe(unread).isIncomplete, "a named button can be pressed all the same")
    }

    // spectra-scenario: global-dialog-inspection / The button that cancels / a panel that chooses or saves a file
    func testBothOptionsPressTheButtonThatCancelsAFileChooser() throws {
        for args in [["--cancel"], ["--button", "取消"]] {
            let command = try DialogDismissCommand.parse(args + ["--window-id", "42"]); var pressed: [String] = []
            try command.execute(in: .window(42), inspect: { _ in observe(Self.fileChooser()) }, press: { _, _, decide in
                guard case .one(let now) = observe(Self.fileChooser()).scanResult else { return .noDialogFound }
                switch decide(now) { case .cancel?: pressed.append("cancel"); case .at(let index)?: pressed.append(now.buttons[index]); case nil: return .refused(current: now) }
                return .pressed
            })
            XCTAssertEqual(pressed, args == ["--cancel"] ? ["cancel"] : ["取消"])
        }
    }

    // spectra-scenario: global-dialog-inspection / A sheet over a page that does not answer / what is seen of it
    func testASheetIsReadBeforeThePageBelowIt() {
        var slow = Self.fileChooser(); slow.slowSubroleOf = 2
        let seen = WindowDialogObservation(snapshot: DialogTreeScanner<Provider>().scan(provider: slow, deadline: .now() + 0.5))
        XCTAssertTrue(seen.isIncomplete, "the page was not read, so nothing is pressed")
        XCTAssertEqual(seen.seenDialogs.map(\.dialog.message), ["Choose a file to upload"])
        XCTAssertEqual(seen.seenDialogs.map(\.dialog.buttons), [["取消", "上傳"]])
    }
}

/// The fakes of other tests have no identifiers. The real provider has to say its own.
extension DialogProbeProvider {
    func identifier(_ node: Node, timeout: Float) throws -> String? { nil }
}
