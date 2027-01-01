import CoreGraphics
import XCTest
@testable import SafariBrowser

/// #102: `pdf` uses the menu of Safari and the panel that saves without a key and without the clipboard, and gives the front
/// back before it answers the panel. The Safari here changes as the one of macOS 27.4 does when something in it is pressed.
final class PDFExportTests: XCTestCase {
    private final class Menu: ExportMenuControls, @unchecked Sendable {
        struct Element { var role = "AXGroup", children: [Int] = [], identifier: String?, value: String? }
        var nodes: [Int: Element] = [
            1: Element(role: "AXWindow", children: [2]), 2: Element(role: "AXSplitGroup"), 9: Element(role: "AXWindow"),
            30: Element(role: "AXSheet", children: [31], identifier: "save-panel"), 31: Element(role: "AXSplitGroup", children: [32, 33, 34, 35]),
            32: Element(role: "AXOutline", children: [37]), 33: Element(role: "AXTextField", identifier: "saveAsNameTextField", value: "Page.pdf"),
            34: Element(role: "AXButton", identifier: "CancelButton"), 35: Element(role: "AXButton", identifier: "OKButton"),
            37: Element(role: "AXButton", identifier: "OKButton"), 50: Element(role: "AXMenuItem", identifier: "ExportAsPDF"),
        ]
        /// How often no window can be read once the item was pressed.
        var silentAfterExport = 0, isPressed = false
        var log: [String] = [], hasItem = true, enabledAfter = 0, focused: Int? = 42
        var refuses: Set<String> = [], ignores: Set<String> = [], keepsName = false, saves: (String) -> Void = { _ in }

        func windows() throws -> [Int] { if isPressed, silentAfterExport > 0 { silentAfterExport -= 1; throw NoMenu() }; return [9, 1] }
        func windowID(_ node: Int) throws -> Int { node == 1 ? 42 : 43 }
        func string(_ node: Int, _ attribute: String) throws -> String? {
            switch attribute { case "AXRole": nodes[node]!.role; case "AXIdentifier": nodes[node]!.identifier; case "AXValue": nodes[node]!.value; default: nil }
        }
        func children(_ node: Int) throws -> [Int] { nodes[node]!.children }
        func exportItem() throws -> Int? { hasItem ? 50 : nil }
        func isEnabled(_ node: Int) throws -> Bool { enabledAfter -= 1; return enabledAfter < 0 }
        func focusedWindowID() throws -> Int? { focused }
        func perform(_ action: PrintPanelAction, _ node: Int) -> Bool {
            let name = nodes[node]!.identifier!
            log.append("\(action) \(name)")
            if refuses.contains(name) { return false }
            if ignores.contains(name) { return true }
            switch name {
            case "ExportAsPDF": isPressed = true; nodes[1]!.children.append(30)
            case "CancelButton": nodes[1]!.children = [2]
            case "OKButton": nodes[1]!.children = [2]; saves(nodes[33]!.value!)
            default: XCTFail(name)
            }
            return true
        }
        func set(_ node: Int, value: String) -> Bool { log.append("name \(value)"); if !keepsName { nodes[node]!.value = value }; return true }
    }
    private final class Watch: SavedFileWatching, @unchecked Sendable {
        var paths: [String] = []
        func found() -> [String] { paths }
        func foundByNow() -> [String] { paths }
    }
    private struct NoMenu: Error {}

    /// Runs the steps of a plan on a Safari that answers its script with `run` and has no menu, for the tests of the script.
    static func export(_ plan: PdfCommand.ExportPlan, run: (String, TimeInterval) async throws -> String, warn: @escaping (String) -> Void) async throws {
        try await PdfCommand.export(plan, named: "x", to: "/nonexistent/x.pdf", deadline: PDFExportDeadline(timeout: 30), watch: Watch(),
                                    controls: { _ -> Menu in throw NoMenu() },
                                    run: { $0 == FrontApplication.script ? "/Applications/Editor.app/" : try await run($0, $1) }, giveBack: { _ in true }, wait: { _ in throw NoMenu() }, warn: warn)
    }

    private var folder: URL!, staging = "", said: [String] = []
    private static let name = "safari-browser-3F2504E0", address = "https://e.example/a?b=1"
    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("pdf-export-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("last used"), withIntermediateDirectories: true)
        staging = folder.appendingPathComponent("staging.pdf").path
    }
    override func tearDown() { try? FileManager.default.removeItem(at: folder) }

    /// `now`: the address of the tab when the panel is answered. `file`: whether Safari writes one. `spaces`: those of the window,
    /// of which 1 is shown before. `time`: for all of it.
    private func export(_ menu: Menu, now: String = address, file: Bool = true, frontComesBack: Bool = true, spaces: Set<UInt64>? = [1], time: TimeInterval = 60,
                        answer: @escaping () throws -> String = { "42\n\(address)" }, onAddress: @escaping () -> Void = {}) async throws {
        let plan = PdfCommand.ExportPlan(script: "the script", missTarget: .frontWindow, profile: nil, switchesTab: false)
        let watch = Watch(), saved = folder.appendingPathComponent("last used/\(Self.name).pdf")
        menu.saves = { name in
            XCTAssertEqual(name, Self.name + ".pdf", "the panel adds no extension")
            if file { try! PDFCommandPublicationTests.writePDF(to: saved); watch.paths = [saved.path] }
        }
        said = []
        // A wait costs nothing, and the clock of the steps is the real one: so what does not come is given up by the waits.
        var clock = 0.0
        try await SafariBridge.$shownSpaces.withValue({ [1] }) { try await SafariBridge.$windowSpaces.withValue({ _, id in id == 42 ? spaces : nil }) { try await PdfCommand.export(
            plan, named: Self.name, to: staging, deadline: PDFExportDeadline(timeout: time), watch: watch, controls: { _ in menu },
            run: { script, _ in
                if script == FrontApplication.script { XCTAssertEqual(menu.log, []); return "/Applications/Editor.app/" }
                if script == "the script" { menu.log.append("front"); return try answer() }
                XCTAssertEqual(script, "tell application \"Safari\" to get URL of current tab of window id 42")
                menu.log.append("address"); onAddress(); return now
            },
            giveBack: { menu.log.append("back \($0)"); return frontComesBack }, now: { clock }, wait: { clock += $0 }, warn: { self.said.append($0) }) } }
    }
    private var leftOvers: [String] { (try? FileManager.default.contentsOfDirectory(atPath: folder.appendingPathComponent("last used").path)) ?? [] }
    private static let front = ["front", "press ExportAsPDF", "back /Applications/Editor.app/"], name_ = "name \(name).pdf"

    // spectra-scenario: pdf-export / Export without keys / the steps
    func testTheFrontIsGivenBackBeforeThePanelIsAnswered() async throws {
        let menu = Menu(); menu.enabledAfter = 4 // Safari enables the item a moment after it came to the front
        try await export(menu)
        XCTAssertEqual(menu.log, Self.front + [Self.name_, "address", "press OKButton"])
        XCTAssertTrue(FileManager.default.fileExists(atPath: staging)); XCTAssertEqual(leftOvers, [])
        XCTAssertEqual(said, PdfCommand.exportNotices(switchesTab: false))
    }

    // spectra-scenario: pdf-export / Export without keys / a front that does not come back
    func testAFrontThatDoesNotComeBackIsSaid() async throws {
        try await export(Menu(), frontComesBack: false)
        XCTAssertTrue(said.last?.contains("Safari may still be in front") == true, "\(said)")
    }

    /// When the front goes back the other Space goes with it, and a window there cannot be read.
    // spectra-scenario: pdf-export / Export without keys / a window in another Space
    func testAWindowInAnotherSpaceIsAnsweredBeforeTheFrontGoesBack() async throws {
        let back = Self.front[2], other = Menu()
        try await export(other, spaces: [7])
        XCTAssertEqual(other.log, ["front", "press ExportAsPDF", Self.name_, "address", "press OKButton", back])
        let fails = Menu(); fails.keepsName = true
        do { try await export(fails, spaces: [7]); XCTFail("the name was not taken") } catch {}
        XCTAssertEqual(fails.log, ["front", "press ExportAsPDF", Self.name_, "press CancelButton", back])
        for known in [[1, 7], nil] as [Set<UInt64>?] { // it can be seen, or that is not known
            let menu = Menu(); try FileManager.default.removeItem(atPath: staging)
            try await export(menu, spaces: known)
            XCTAssertEqual(menu.log.prefix(3), Self.front[...])
        }
    }

    // spectra-scenario: pdf-export / A step of the export that does not come about / a script that fails
    func testAScriptThatFailsGivesTheFrontBack() async throws {
        struct Late: Error {}
        let menu = Menu()
        do { try await export(menu, answer: { throw Late() }); XCTFail("it failed") } catch { XCTAssertTrue(error is Late, "\(error)") }
        XCTAssertEqual(menu.log, ["front", Self.front[2]])
    }

    /// Two that nobody can tell from a panel that opens a moment later.
    // spectra-scenario: pdf-export / A step of the export that does not come about / a panel that was not seen
    func testAPanelThatWasNotSeenIsNamedAndCancelledWhenItComes() async throws {
        let silent = Menu(); silent.silentAfterExport = .max
        do { try await export(silent); XCTFail("nothing was read") } catch { XCTAssertEqual(error as? PrintPanelFailure, .exportLeftOpen(.unread)) }
        let late = Menu(); late.silentAfterExport = 105 // more looks than the wait for the panel has
        do { try await export(late); XCTFail("it came too late") } catch { XCTAssertEqual(error as? PrintPanelFailure, .exportLeftOpen(.unread)) }
        XCTAssertEqual(late.log.last, "press CancelButton"); XCTAssertEqual(late.nodes[1]!.children, [2])
    }

    // spectra-scenario: pdf-export / A step of the export that does not come about / a name that was changed
    func testANameThatWasChangedMeanwhileIsNotSaved() async throws {
        let menu = Menu()
        do { try await export(menu, onAddress: { menu.nodes[33]!.value = "Mine.pdf" }); XCTFail("saved") } catch { XCTAssertEqual(error as? PrintPanelFailure, .noName) }
        XCTAssertEqual(menu.log.suffix(2), ["address", "press CancelButton"])
    }

    /// With no time left to publish it, the file stays where Safari put it.
    // spectra-scenario: pdf-export / A step of the export that does not come about / a file that comes late
    func testAFileThatComesTooLateIsNotRemoved() async throws {
        do { try await export(Menu(), time: 4); XCTFail("there is no time for it") } catch {
            guard case .kept(let path, _)? = error as? PrintPanelFailure else { return XCTFail("\(error)") }
            XCTAssertTrue(path.hasSuffix("last used/\(Self.name).pdf"), path)
        }
        XCTAssertEqual(leftOvers, ["\(Self.name).pdf"]); XCTAssertFalse(FileManager.default.fileExists(atPath: staging))
    }

    // spectra-scenario: pdf-export / A step of the export that does not come about / one at a time
    func testASecondExportStopsBeforeSafariComesToTheFront() async throws {
        let held = try await MainActor.run { try FileURLClipboard.reserve(UploadCommand.fileDialog.pasteboard()) }
        let fake = WindowLevelFakeSafari(), command = try PdfCommand.parse(["--allow-hid", "--window-id", "5822", "x.pdf"]), to = staging
        do {
            try await fake.drive {
                try await SafariBridge.$fileDialogStandIn.withValue({ _ in XCTFail("the script ran"); return "" }) { try await command.exportNative(to: to, deadline: PDFExportDeadline(timeout: 30)) }
            }
            XCTFail("two at once")
        } catch { guard case FileURLClipboard.ClipboardError.overlappingLease = error else { return XCTFail("\(error)") } }
        await held.release()
    }

    func testTheFrontIsTakenFromSafariAlone() async {
        var inFront = true, asked = 0
        let back = await FrontApplication.giveBack(toSafari: false, isSafariInFront: { inFront }, activate: { asked += 1; inFront = false })
        XCTAssertTrue(back); XCTAssertEqual(asked, 1)
        let taken = await FrontApplication.giveBack(toSafari: false, isSafariInFront: { false }, activate: { XCTFail("the person is somewhere else") })
        let own = await FrontApplication.giveBack(toSafari: true, isSafariInFront: { true }, activate: { XCTFail("Safari was there before") })
        XCTAssertTrue(taken && own)
        asked = 0
        let stays = await Task { withUnsafeCurrentTask { $0?.cancel() }; return await FrontApplication.giveBack(toSafari: false, isSafariInFront: { true }, activate: { asked += 1 }) }.value
        XCTAssertFalse(stays); XCTAssertEqual(asked, 2, "also when the command was stopped")
    }

    // spectra-scenario: pdf-export / A step of the export that does not come about / what is done and said
    func testAStepThatDoesNotComeAboutGivesTheFrontBackAndClosesThePanel() async throws {
        func menu(_ change: (Menu) -> Void) -> Menu { let menu = Menu(); change(menu); return menu }
        let only = ["front", "back /Applications/Editor.app/"], cancel = "press CancelButton"
        for (what, menu, now, failure, log) in [
            ("a panel was there", menu { $0.nodes[1]!.children = [2, 30] }, Self.address, .inTheWay, only),
            ("no such item", menu { $0.hasItem = false }, Self.address, .noExport, only),
            ("never enabled", menu { $0.enabledAfter = .max }, Self.address, .noExport, only),
            ("another window in front", menu { $0.focused = 43 }, Self.address, .noExport, only),
            ("the item refuses", menu { $0.refuses = ["ExportAsPDF"] }, Self.address, .noExport, Self.front),
            ("no panel comes", menu { $0.ignores = ["ExportAsPDF"] }, Self.address, .exportLeftOpen(.noSavePanel), Self.front),
            ("no field", menu { $0.nodes[33]!.identifier = nil }, Self.address, .noName, Self.front + [cancel]),
            ("the name is not taken", menu { $0.keepsName = true }, Self.address, .noName, Self.front + [Self.name_, cancel]),
            ("no button", menu { $0.nodes[35]!.identifier = nil }, Self.address, .noName, Self.front + [Self.name_, cancel]),
            ("the button refuses", menu { $0.refuses = ["OKButton"] }, Self.address, .noName, Self.front + [Self.name_, "address", "press OKButton", cancel]),
            ("another page", menu { _ in }, "https://e.example/A?b=1", .pageChanged, Self.front + [Self.name_, "address", cancel]),
        ] as [(String, Menu, String, PrintPanelFailure, [String])] {
            do { try await export(menu, now: now); XCTFail(what) } catch { XCTAssertEqual(error as? PrintPanelFailure, failure, "\(what): \(error)") }
            XCTAssertEqual(menu.log, log, what)
            XCTAssertFalse(FileManager.default.fileExists(atPath: staging), what)
            if what != "a panel was there" { XCTAssertEqual(menu.nodes[1]!.children, [2], what) }
        }
        let stuck = menu { $0.keepsName = true; $0.ignores = ["CancelButton"] }
        do { try await export(stuck); XCTFail("the name was not taken") } catch {
            XCTAssertEqual(error as? PrintPanelFailure, .exportLeftOpen(.noName))
            XCTAssertTrue(error.localizedDescription.contains("dialog dismiss --cancel"), error.localizedDescription)
        }
    }

    // spectra-scenario: non-interference / Initial press has an uncertain result
    // spectra-scenario: file-dialog-confirmations / Uncertain press
    func testSaveIsPressedOnceWhateverComesOfIt() async throws {
        let menu = Menu()
        do { try await export(menu, file: false); XCTFail("no file came") } catch {
            XCTAssertEqual(error as? PrintPanelFailure, .notFound(name: Self.name + ".pdf"))
        }
        XCTAssertEqual(menu.log.filter { $0 == "press OKButton" }.count, 1)
    }

    /// What the inventory says about a panel is a measurement of one version of macOS, and not what these tests show.
    // spectra-scenario: file-dialog-confirmations / Evidence boundary
    func testTheInventoryNamesTheVersionThatWasMeasured() throws {
        let rows = try String(contentsOfFile: "docs/operation-paths.md", encoding: .utf8).split(separator: "\n").filter { $0.hasPrefix("| ") && $0.contains("PDF") && $0.contains("(#102)") }
        XCTAssertEqual(rows.count, 2)
        for row in rows { XCTAssertTrue(row.contains("measured on macOS 27.4"), String(row)) }
    }

    func testWhatTheScriptAnswersIsReadWhole() {
        let page = ExportedPage("5822\nhttps://e.example/%0A?q=ü")
        XCTAssertEqual(page?.windowID, 5822); XCTAssertEqual(page?.address, "https://e.example/%0A?q=ü")
        for answer in ["", "5822", "x\ny", "1\n2\n3"] { XCTAssertNil(ExportedPage(answer), answer) }
    }
}
