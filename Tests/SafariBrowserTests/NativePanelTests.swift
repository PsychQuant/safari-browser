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
            // 19: a preview of the file that is selected, and 30 a short list right in the panel.
            11: Node(role: "AXSplitGroup", children: [12, 13, 14, 15, 16, 17, 18, 19, 30]),
            12: Node(role: "AXScrollArea", children: [20]),
            13: Node(role: "AXSplitGroup", children: [21]),
            14: Node(role: "AXStaticText", text: "Choose a file to upload"),
            15: Node(role: "AXPopUpButton", identifier: "where popup"),
            16: Node(role: "AXTextField", editable: true, identifier: "Search"),
            17: Node(role: "AXButton", title: "取消", identifier: "CancelButton"),
            18: Node(role: "AXButton", title: "上傳", identifier: "OKButton"),
            19: Node(children: [31]), 31: Node(role: "AXStaticText", text: "private.pdf"),
            30: Node(role: "AXList", children: [32, 33]), 32: Node(role: "AXStaticText", text: "tag of mine"), 33: Node(role: "AXButton", title: "退出"),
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
        // In any other dialog a list is what it asks about, and it is read: here it is too long.
        for identifier in ["something", nil] {
            var other = Self.fileChooser(); other.nodes[10]!.identifier = identifier
            XCTAssertTrue(observe(other).isIncomplete)
            for list in [20, 21] { other.nodes[list]!.children = [] }
            guard case .one(let short) = observe(other).scanResult else { return XCTFail("a dialog with a short list") }
            XCTAssertTrue(short.message.contains("tag of mine") && short.buttons.contains("退出"), "\(short)")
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
            return checkUnknown()
        }
        XCTFail("the panel was never seen")
    }

    /// One that cannot say what it is can be such a panel, and a node without a role can be a list.
    private func checkUnknown() {
        for (what, change) in [("identifier", { $0.fail = "identifier" }), ("role", { $0.unreadableNodes = [30] }), ("role, right below the panel", {
            $0.nodes[10]!.children = [11, 35]; $0.nodes[35] = Node(role: "AXList", children: [36]); $0.nodes[36] = Node(role: "AXButton", title: "Mine"); $0.unreadableNodes = [35]
        })] as [(String, (inout Provider) -> Void)] {
            var provider = Self.fileChooser(); change(&provider)
            let unknown = provider, probe = BoundedDialogProbe(provider: { unknown })
            let seen = (0..<50).lazy.compactMap { _ -> SafariBridge.BlockingDialog? in if case .present(let dialog) = probe.check(windowKey: .id(42)) { dialog } else { nil } }.first
            XCTAssertEqual(seen?.message, "Choose a file to upload", what); XCTAssertEqual(seen?.buttons, ["取消", "上傳"], what)
        }
    }

    // spectra-scenario: global-dialog-inspection / A sheet over a page that does not answer / the warning
    func testTheWarningLooksAtASheetBeforeThePage() {
        var slow = Self.fileChooser(); slow.slowSubroleOf = 2
        let provider = slow, probe = BoundedDialogProbe(provider: { provider })
        for _ in 0..<50 { if case .present(let dialog) = probe.check(windowKey: .id(42)) { return XCTAssertEqual(dialog.buttons, ["取消", "上傳"]) } }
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
        // It can be a panel of which most buttons may not be pressed. The one that prints has nothing else that cannot be read.
        XCTAssertFalse(observe(Self.print).isIncomplete)
        var printing = Self.print; printing.fail = "identifier"
        XCTAssertTrue(observe(printing).isIncomplete)
    }

    // spectra-scenario: global-dialog-inspection / The button that cancels / a panel that chooses or saves a file
    func testBothOptionsPressTheButtonThatCancelsAFileChooser() throws {
        for args in [["--cancel"], ["--button", "取消"]] {
            let command = try DialogDismissCommand.parse(args + ["--window-id", "42"]); var pressed: [String] = []
            try command.execute(in: .window(42), inspect: { _ in observe(Self.fileChooser()) }, press: { _, _, decide in
                guard case .one(let now) = observe(Self.fileChooser()).scanResult else { return .noDialogFound }
                switch decide(now) { case .cancel?: pressed.append("cancel"); case .at?: XCTFail("by its place, and not as the one that cancels"); case nil: return .refused(current: now) }
                return .pressed
            })
            XCTAssertEqual(pressed, ["cancel"])
        }
    }

    /// The panel that prints: it names its own button, and has no lists.
    static var print: Provider {
        Provider(nodes: [
            1: Node(role: "AXWindow", children: [10], id: 42),
            10: Node(role: "AXSheet", children: [11], cancel: 13, identifier: "PDPrintPanel"), 11: Node(role: "AXSplitGroup", children: [12, 13, 14]),
            12: Node(role: "AXStaticText", text: "Printer"), 13: Node(role: "AXButton", title: "取消", identifier: "PDCancel"), 14: Node(role: "AXButton", title: "列印", identifier: "PDPrint"),
        ])
    }

    // spectra-scenario: global-dialog-inspection / A button of a panel that does something / a button that is refused
    func testNoButtonOfAPanelButTheOneThatCancelsIsPressed() throws {
        var save = Self.fileChooser(); save.nodes[10]!.identifier = "save-panel"
        var unknown = Self.fileChooser(); unknown.nodes[17]!.identifier = nil
        for (panel, title, cancel) in [(Self.fileChooser(), "上傳", "取消"), (save, "上傳", "取消"), (Self.print, "列印", "取消"), (unknown, "取消", nil)] as [(Provider, String, String?)] {
            let command = try DialogDismissCommand.parse(["--button", title, "--window-id", "42"])
            XCTAssertThrowsError(try command.execute(in: .window(42), inspect: { _ in observe(panel) }, press: { _, _, _ in XCTFail("pressed"); return .pressed })) {
                XCTAssertEqual($0 as? PanelButtonRefused, .init(title: title, cancel: cancel))
                XCTAssertTrue(($0 as? LocalizedError)?.errorDescription?.contains("The person at the Mac has to press \"\(title)\"") == true)
            }
            // Whoever decides: the press itself takes no other button of a panel.
            let snapshot = DialogTreeScanner<Provider>().scan(provider: panel, deadline: .now() + 5)
            let outcome = DialogPressExecutor.perform(snapshot: snapshot, deadline: .now() + 5, session: .init { [:] }, expectedWindowID: 42,
                                                      decide: { _ in .at(1) }, press: { _, _ in XCTFail("pressed"); return .pressed })
            guard case .refused = outcome else { return XCTFail("\(outcome)") }
        }
        // Another panel with the same words is not the one that was read.
        let command = try DialogDismissCommand.parse(["--button", "取消", "--window-id", "42"])
        var other = Self.fileChooser(); other.nodes[100] = other.nodes[10]; other.nodes[1]!.children = [2, 100]
        let next = other
        XCTAssertThrowsError(try command.execute(in: .window(42), inspect: { _ in observe(Self.fileChooser()) }, press: { _, _, decide in
            guard case .one(let now) = observe(next).scanResult else { return .noDialogFound }
            XCTAssertNil(decide(now)); return .refused(current: now)
        }))
    }

    // spectra-scenario: global-dialog-inspection / A button of a panel that does something / a panel that is a window of its own
    func testAPanelThatIsAWindowOfItsOwnIsAPanelToo() throws {
        for identifier in ["open-panel", "save-panel", "PDPrintPanel"] {
            var provider = Self.fileChooser(folders: 3, files: 3)
            provider.nodes[10]!.identifier = nil
            provider.nodes[1] = Node(role: "AXWindow", subrole: "AXDialog", children: [11], id: 42, identifier: identifier)
            if identifier == "PDPrintPanel" { provider.nodes[1]!.cancel = 17 }
            guard case .one(let dialog) = observe(provider).scanResult else { return XCTFail(identifier) }
            XCTAssertTrue(dialog.isPanel, identifier); XCTAssertEqual(dialog.cancel?.title, "取消", identifier)
            if identifier != "PDPrintPanel" { XCTAssertEqual(dialog.message, "Choose a file to upload"); XCTAssertEqual(dialog.buttons, ["取消", "上傳"]) }
            let command = try DialogDismissCommand.parse(["--button", "上傳", "--window-id", "42"])
            XCTAssertThrowsError(try command.execute(in: .window(42), inspect: { _ in observe(provider) }, press: { _, _, _ in XCTFail("pressed"); return .pressed })) {
                XCTAssertTrue($0 is PanelButtonRefused, "\(identifier): \($0)")
            }
        }
    }

    private func scanWithSlowPage(_ fixture: Provider) -> DialogTreeSnapshot<Int> {
        let clock = DialogTreeScannerTests.ReadClock()
        var provider = fixture
        provider.readClock = clock
        return DialogTreeScanner<Provider>(scanNow: { clock.now() }).scan(provider: provider, deadline: .now() + 0.5)
    }

    // spectra-scenario: global-dialog-inspection / A sheet over a page that does not answer / a panel that is read whole
    func testThePageBehindAPanelThatIsReadWholeIsNotAsked() throws {
        // As Safari has it while it prints: the page is below the split group, does not answer, and the sheet is the last child.
        func window(_ sheet: Provider) -> Provider {
            var provider = sheet
            provider.nodes[1]!.children = [2, 5, 10]
            provider.nodes[2] = Node(role: "AXSplitGroup", children: [3]); provider.nodes[3] = Node(role: "AXWebArea"); provider.nodes[5] = Node(role: "AXButton", title: "x")
            provider.slowRoleOf = 3
            return provider
        }
        for panel in [Self.print, Self.fileChooser()] {
            let seen = scanWithSlowPage(window(panel))
            XCTAssertTrue(seen.isComplete); XCTAssertEqual(seen.candidates.count, 1); XCTAssertEqual(seen.candidates.first?.dialog.cancel?.title, "取消")
        }
        // Any other sheet, and a panel that is not read whole, leave the look as it was: not complete.
        var other = window(Self.print); other.nodes[10]!.identifier = "something"
        var partly = window(Self.print); partly.unreadableNodes = [12]
        // Then a dialog in the page is still looked for, and shown with it.
        var both = partly; both.slowRoleOf = nil; both.nodes[2]!.children = [6]; both.nodes[6] = Node(role: "AXGroup", subrole: "AXDialog", children: [])
        XCTAssertEqual(DialogTreeScanner<Provider>().scan(provider: both, deadline: .now() + 5).candidates.count, 2)
        // What is in front of the page is looked at all the same: a second sheet, and a child that does not say what it is.
        var second = window(Self.print); second.nodes[1]!.children = [2, 10, 40]; second.nodes[40] = Node(role: "AXSheet", children: [41]); second.nodes[41] = Node(role: "AXButton", title: "Replace")
        var child = window(Self.print); child.slowRoleOf = 2
        for (what, provider, count) in [("another sheet", other, 1), ("a panel in part", partly, 1), ("a child that does not answer", child, 1), ("a second sheet", second, 2)] {
            let seen = scanWithSlowPage(provider)
            XCTAssertEqual(seen.candidates.count, count, what)
            if count == 1 { XCTAssertFalse(seen.isComplete, what) }
        }
    }

    // spectra-scenario: global-dialog-inspection / A panel that chooses a file / one that may be a panel
    func testNoNamesAreShownWhenItIsNotKnownWhetherItIsAPanel() {
        var unknown = Self.fileChooser(folders: 3, files: 3); unknown.fail = "identifier"
        // Below the panel's own level, and in none of the lists: the title of a button can be a name as well.
        unknown.nodes[19]!.children = [31, 34]; unknown.nodes[34] = Node(role: "AXButton", title: "Thesis of mine")
        var known = unknown; known.fail = nil
        for provider in [unknown, known] {
            let seen = observe(provider)
            XCTAssertEqual(seen.isIncomplete, provider.fail != nil)
            let text = DialogListCommand.describe(seen: seen.seenDialogs, scope: .window(42))
            XCTAssertTrue(text.contains("Choose a file to upload") && text.contains("\"取消\", \"上傳\""), text)
            for name in ["folder", "file 0", "private.pdf", "tag of mine", "退出", "Thesis"] { XCTAssertFalse(text.contains(name), "\(name): \(text)") }
            let probe = BoundedDialogProbe(provider: { provider })
            let warned = (0..<50).lazy.compactMap { _ -> SafariBridge.BlockingDialog? in if case .present(let dialog) = probe.check(windowKey: .id(42)) { dialog } else { nil } }.first
            XCTAssertEqual(warned?.buttons, ["取消", "上傳"])
        }
    }

    // spectra-scenario: global-dialog-inspection / A panel that chooses a file / any other dialog in the warning
    func testAnotherDialogKeepsWhatIsBelowANodeThatDoesNotSayItsRole() {
        let provider = Provider(nodes: [
            1: Node(role: "AXWindow", children: [10], id: 42), 10: Node(role: "AXSheet", children: [11]), 11: Node(children: [12, 13]),
            12: Node(role: "AXStaticText", text: "Sure?"), 13: Node(role: "AXButton", title: "OK"),
        ], unreadableNodes: [11])
        let probe = BoundedDialogProbe(provider: { provider })
        let warned = (0..<50).lazy.compactMap { _ -> SafariBridge.BlockingDialog? in if case .present(let dialog) = probe.check(windowKey: .id(42)) { dialog } else { nil } }.first
        XCTAssertEqual(warned?.message, "Sure?"); XCTAssertEqual(warned?.buttons, ["OK"])
    }

    // spectra-scenario: global-dialog-inspection / A button of a panel that does something / the button that cancels is not known
    func testAPanelWithoutAKnownCancelButtonIsLeftToThePerson() throws {
        var full = Self.fileChooser(); full.nodes[17]!.identifier = nil
        var frame = Self.print; frame.nodes[10]!.identifier = "save-panel"; frame.nodes[10]!.children = []; frame.nodes[10]!.cancel = nil
        let cancel = try DialogDismissCommand.parse(["--cancel", "--window-id", "42"])
        for (panel, note) in [(full, PanelCancelUnknown.note), (frame, DialogListCommand.emptySheetNote)] {
            guard case .one(let dialog) = observe(panel).scanResult else { return XCTFail(note) }
            let text = DialogListCommand.describe(dialog, windowID: 42)
            XCTAssertTrue(text.hasSuffix(note) && !text.contains("--cancel") && !text.contains("--button"), text)
            XCTAssertThrowsError(try cancel.execute(in: .window(42), inspect: { _ in observe(panel) }, press: { _, _, _ in XCTFail("pressed"); return .pressed })) {
                let said = ($0 as? LocalizedError)?.errorDescription ?? ""
                XCTAssertTrue(said.contains(note) && !said.contains("--button"), said)
            }
        }
        // It was known, and is not any more at the press.
        XCTAssertThrowsError(try cancel.execute(in: .window(42), inspect: { _ in observe(Self.fileChooser()) }, press: { _, _, decide in
            guard case .one(let now) = observe(full).scanResult else { return .noDialogFound }
            XCTAssertNil(decide(now)); return .refused(current: now)
        })) { XCTAssertEqual($0 as? PanelCancelUnknown, PanelCancelUnknown()) }
    }

    // spectra-scenario: global-dialog-inspection / A sheet over a page that does not answer / the time for finding sheets
    func testFindingTheSheetsTakesAQuarterOfTheTimeAtMost() {
        var asked: [Int] = []
        let start = DispatchTime.now().uptimeNanoseconds
        let sorted = NativePanel.sheetsFirst(Array(0..<100), remaining: { 0.8 }) { node, time in
            asked.append(node); Thread.sleep(forTimeInterval: Double(time)); return node == 1 ? "AXSheet" : nil
        }
        // Each gets a sixteenth, 0.05 s, so four of them use up the quarter. The limit leaves room for a busy machine.
        XCTAssertTrue((1...5).contains(asked.count), "\(asked)")
        XCTAssertLessThan(Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000_000, 5)
        XCTAssertEqual(sorted.count, 100); if asked.count > 1 { XCTAssertEqual(sorted.first, 1) }
    }

    /// The panel that saves a PDF is a sheet of the one that prints (#302).
    static func saveOverPrint() -> Provider {
        var both = Self.fileChooser()
        both.nodes[10]!.identifier = "save-panel"
        both.nodes[1]!.children = [2, 50]
        both.nodes[50] = Node(role: "AXSheet", children: [51, 10], cancel: 53, identifier: "PDPrintPanel"); both.nodes[51] = Node(children: [52, 53, 54])
        both.nodes[52] = Node(role: "AXStaticText", text: "Printer"); both.nodes[53] = Node(role: "AXButton", title: "Cancel printing"); both.nodes[54] = Node(role: "AXButton", title: "列印")
        return both
    }

    // spectra-scenario: global-dialog-inspection / A panel that saves over the one that prints / list and cancel
    func testThePanelThatSavesIsReadAndNotTheOneBelowIt() throws {
        let both = Self.saveOverPrint(), snapshot = DialogTreeScanner<Provider>().scan(provider: both, deadline: .now() + 5)
        XCTAssertTrue(snapshot.isComplete); XCTAssertEqual(snapshot.candidates.map(\.element), [10]); XCTAssertEqual(snapshot.candidates.first?.cancel, 17)
        XCTAssertEqual(snapshot.candidates.first?.dialog.buttons, ["取消", "上傳"]); XCTAssertEqual(snapshot.candidates.first?.dialog.panel, .save)
        // The warning of a command: the files below it are the person's.
        let probe = BoundedDialogProbe(provider: { both })
        let warned = (0..<50).lazy.compactMap { _ -> SafariBridge.BlockingDialog? in if case .present(let dialog) = probe.check(windowKey: .id(42)) { dialog } else { nil } }.first
        XCTAssertEqual(warned?.message, "Choose a file to upload"); XCTAssertEqual(warned?.buttons, ["取消", "上傳"])
        // Two over it, or one that cannot be read: nothing is pressed.
        var two = both; two.nodes[50]!.children.append(60); two.nodes[60] = Node(role: "AXSheet")
        var unread = both; unread.unreadableNodes = [10]
        for provider in [two, unread] { XCTAssertTrue(observe(provider).isIncomplete || observe(provider).seenDialogs.count > 1) }
        // Over any other dialog, and any other sheet over the panel that prints, is a decision of its own, as before.
        var other = both, alert = both; other.nodes[50]!.identifier = nil; alert.nodes[10]!.identifier = nil
        for provider in [other, alert] { XCTAssertEqual(observe(provider).seenDialogs.count, 2); guard case .one = observe(provider).scanResult else { continue }; XCTFail("one of two") }
        let alerted = alert, under = BoundedDialogProbe(provider: { alerted })
        let warnedOf = (0..<50).lazy.compactMap { _ -> SafariBridge.BlockingDialog? in if case .present(let dialog) = under.check(windowKey: .id(42)) { dialog } else { nil } }.first
        XCTAssertEqual(warnedOf?.buttons, ["Cancel printing", "列印"], "the panel below, not the alert")
    }

    // spectra-scenario: global-dialog-inspection / A button of a panel that does something / what the listing says
    func testTheListingOfAPanelSaysWhatIsNotShown() throws {
        for panel in [Self.fileChooser(), Self.print] {
            guard case .one(let dialog) = observe(panel).scanResult else { return XCTFail() }
            let text = DialogListCommand.describe(dialog, windowID: 42)
            XCTAssertTrue(text.contains("Not shown, because it was not read: which file is selected, the name, the folder and the printer, and what is behind this panel."), text)
            XCTAssertTrue(text.hasSuffix("safari-browser dialog dismiss --window-id 42 --cancel") && !text.contains("--button"), text)
        }
    }

    // spectra-scenario: global-dialog-inspection / A sheet over a page that does not answer / what is seen of it
    func testASheetIsReadBeforeThePageBelowIt() {
        // The page is in front of the sheet or behind it, and either read of it takes all the time it gets.
        for order in [[2, 10], [10, 2]] {
            var hung = Self.fileChooser(); hung.nodes[1]!.children = order; hung.slowRoleOf = 2
            XCTAssertEqual(scanWithSlowPage(hung).candidates.map(\.dialog.buttons), [["取消", "上傳"]], "\(order)")
        }
        var slow = Self.fileChooser(); slow.slowSubroleOf = 2
        let seen = WindowDialogObservation(snapshot: scanWithSlowPage(slow))
        XCTAssertTrue(seen.isIncomplete, "the page was not read, so nothing is pressed")
        XCTAssertEqual(seen.seenDialogs.map(\.dialog.message), ["Choose a file to upload"])
        XCTAssertEqual(seen.seenDialogs.map(\.dialog.buttons), [["取消", "上傳"]])
    }
}

/// The fakes of other tests have no identifiers. The real provider has to say its own.
extension DialogProbeProvider {
    func identifier(_ node: Node, timeout: Float) throws -> String? { nil }
}
