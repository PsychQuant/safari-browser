import CoreGraphics
import XCTest
@testable import SafariBrowser

/// #302: a page that printed itself is saved as a PDF through the panel. The panel here changes as the one of macOS 27.4 does
/// when it is pressed: the PDF button opens a menu, its item a panel that saves, and that one closes both.
final class PrintPanelPDFTests: XCTestCase {
    final class Panel: PrintPanelControls, @unchecked Sendable {
        struct Failed: Error {}
        struct Element { var role = "AXGroup", children: [Int] = [], id = 0, identifier: String?, description: String?, value: String? }
        var nodes: [Int: Element], log: [String] = [], unanswered = 0
        /// What does not work.
        var ignores: Set<String> = [], refuses: Set<String> = [], keepsName = false, unreadable: Set<Int> = []
        var onCancelMenu: () -> Void = {}
        var saves: (String) -> Void = { _ in }, onPress: (String) -> Void = { _ in }

        init() {
            nodes = [
                1: Element(role: "AXWindow", children: [2, 10], id: 42), 2: Element(role: "AXSplitGroup", children: [3]), 3: Element(role: "AXWebArea"),
                4: Element(role: "AXWindow", children: [5], id: 43), 5: Element(role: "AXSplitGroup"),
                10: Element(role: "AXSheet", children: [11], identifier: "PDPrintPanel"), 11: Element(role: "AXGroup", children: [12, 13, 14, 15]),
                12: Element(role: "AXPopUpButton", identifier: "PDPrintersPopup", value: "Office (10.0.0.9)"), 13: Element(role: "AXButton", identifier: "PDCancel"),
                14: Element(role: "AXButton", identifier: "PDPrint"), 15: Element(role: "AXMenuButton", description: "PDF"),
                20: Element(role: "AXMenu", children: [21, 22]), 21: Element(role: "AXMenuItem", identifier: "doPreviewAsPDF:"), 22: Element(role: "AXMenuItem", identifier: "doSaveAsPDF:"),
                // A side bar, and below it what would be taken for the button if the names of the person were read.
                30: Element(role: "AXSheet", children: [31, 36], identifier: "save-panel"), 31: Element(role: "AXSplitGroup", children: [32, 33, 34, 35]), 32: Element(role: "AXOutline", children: [37]),
                33: Element(role: "AXTextField", identifier: "saveAsNameTextField", value: "Page.pdf"), 34: Element(role: "AXButton", identifier: "CancelButton"), 35: Element(role: "AXButton", identifier: "OKButton"),
                36: Element(role: "AXTextField", identifier: "PDFAccTitle"), 37: Element(role: "AXButton", identifier: "OKButton"),
            ]
        }
        func windows() throws -> [Int] { if unanswered > 0 { unanswered -= 1; throw Failed() }; return [4, 1] }
        func windowID(_ node: Int) throws -> Int { nodes[node]!.id }
        func string(_ node: Int, _ attribute: String) throws -> String? {
            switch attribute { case "AXRole": nodes[node]!.role; case "AXIdentifier": nodes[node]!.identifier; case "AXDescription": nodes[node]!.description; case "AXValue": nodes[node]!.value; default: nil }
        }
        func children(_ node: Int) throws -> [Int] { if unreadable.contains(node) { throw Failed() }; return nodes[node]!.children }
        func perform(_ action: PrintPanelAction, _ node: Int) -> Bool {
            let name = nodes[node]!.identifier ?? nodes[node]!.description ?? nodes[node]!.role
            log.append("\(action) \(name)")
            if refuses.contains(name) { return false }
            if ignores.contains(name) { return true }
            defer { onPress(name) }
            switch (action, name) {
            case (.press, "PDF"): nodes[15]!.children = [20]
            case (.cancel, "AXMenu"): nodes[15]!.children = []; onCancelMenu()
            case (.press, "doSaveAsPDF:"): nodes[15]!.children = []; nodes[10]!.children.append(30)
            case (.press, "CancelButton"): nodes[10]!.children.removeAll { $0 == 30 }
            case (.press, "OKButton"): nodes[1]!.children = [2]; saves(nodes[33]!.value!)
            default: XCTFail("\(action) \(name)")
            }
            return true
        }
        func set(_ node: Int, value: String) -> Bool { log.append("name"); if !keepsName { nodes[node]!.value = value }; return true }
    }

    /// Files appear where the panel would put them, in a folder that the command is not told.
    private var folder: URL!, destination = "", elapsed = 0.0, warned = ""
    private static let name = "safari-browser-3F2504E0"
    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("print-panel-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("last used"), withIntermediateDirectories: true)
        destination = folder.appendingPathComponent("report.pdf").path
    }
    override func tearDown() { try? FileManager.default.removeItem(at: folder) }

    private static func pdf(pages: Int = 1) -> Data {
        let data = NSMutableData(), consumer = CGDataConsumer(data: data)!
        let context = CGContext(consumer: consumer, mediaBox: nil, nil)!
        for _ in 0..<pages { context.beginPDFPage(nil); context.endPDFPage() }
        context.closePDF()
        return data as Data
    }

    private final class Watch: SavedFileWatching, @unchecked Sendable {
        var paths: [String] = []
        func found() -> [String] { paths }
        func foundByNow() -> [String] { paths }
    }

    /// Runs the steps with a clock of its own: a wait costs no time.
    private func save(_ panel: Panel, window: Int = 42, force: Bool = false, file: Data? = pdf(), copies: [String] = [], onWait: @escaping (Int) throws -> Void = { _ in }) async throws -> PDFCacheOutput.Result {
        let watch = Watch(), saved = folder.appendingPathComponent("last used/\(Self.name).pdf")
        let before = panel.saves
        panel.saves = { name in
            before(name); XCTAssertEqual(name, Self.name)
            if let file { try! file.write(to: saved); watch.paths = [saved.path] + copies }
        }
        var clock = 0.0, waits = 0
        warned = ""
        defer { elapsed = clock }
        let steps = PrintPanelPDF(windowID: window, name: Self.name, now: { clock }, wait: { clock += $0; waits += 1; try onWait(waits) }, warn: { self.warned += $0 }, controls: { _ in panel })
        return try await steps.save(to: destination, force: force, watch: watch)
    }
    private var leftOvers: [String] { (try? FileManager.default.contentsOfDirectory(atPath: folder.appendingPathComponent("last used").path)) ?? [] }

    // spectra-scenario: print-panel-pdf / A page that printed itself / the steps
    func testThePageIsSavedAndNothingIsPrinted() async throws {
        let panel = Panel(), result = try await save(panel)
        XCTAssertEqual(panel.log, ["press PDF", "press doSaveAsPDF:", "name", "press OKButton"])
        XCTAssertEqual(result.pages, 1); XCTAssertTrue(FileManager.default.fileExists(atPath: destination))
        XCTAssertEqual(leftOvers, [], "the file in the folder that was used last is gone"); XCTAssertEqual(warned, "")
    }

    // spectra-scenario: print-panel-pdf / A page that printed itself / a look without an answer
    func testALookWithoutAnAnswerIsRepeated() async throws {
        let panel = Panel(); panel.unanswered = 3
        _ = try await save(panel)
        XCTAssertEqual(panel.log.count, 4)
        try FileManager.default.removeItem(atPath: destination)
        let silent = Panel(); silent.unanswered = .max
        await assertFails(silent, .unread)
        XCTAssertEqual(silent.log, []); XCTAssertEqual(elapsed, 5, accuracy: 0.5)
    }

    private func assertFails(_ panel: Panel, window: Int = 42, _ expected: PrintPanelFailure, file: Data? = pdf(), line: UInt = #line) async {
        do { _ = try await save(panel, window: window, file: file); XCTFail("saved", line: line) }
        catch { XCTAssertEqual(error as? PrintPanelFailure, expected, "\(error)", line: line) }
        XCTAssertFalse(panel.log.contains { $0.contains("PDPrint") || $0.contains("PDCancel") }, "\(panel.log)", line: line)
        XCTAssertFalse(FileManager.default.fileExists(atPath: destination), line: line)
    }

    // spectra-scenario: print-panel-pdf / A step that does not come about / what is left open
    func testAStepThatDoesNotComeAboutLeavesThePanelAsItWas() async throws {
        func panel(_ change: (Panel) -> Void) -> Panel { let panel = Panel(); change(panel); return panel }
        let before = Panel().nodes[10]!.children
        for (what, panel, failure, log) in [
            ("no PDF button", panel { $0.nodes[15]!.description = "Other" }, .noMenu, []),
            ("two of them", panel { $0.nodes[12] = $0.nodes[15] }, .noMenu, []),
            ("the button refuses", panel { $0.refuses = ["PDF"] }, .noMenu, ["press PDF"]),
            ("the menu does not open", panel { $0.ignores = ["PDF"] }, .noItem, ["press PDF"]),
            ("a menu without the item", panel { $0.nodes[22]!.identifier = "other" }, .noItem, ["press PDF", "cancel AXMenu"]),
            ("the item refuses", panel { $0.refuses = ["doSaveAsPDF:"] }, .noItem, ["press PDF", "press doSaveAsPDF:", "cancel AXMenu"]),
            ("no panel that saves", panel { $0.ignores = ["doSaveAsPDF:"] }, .noSavePanel, ["press PDF", "press doSaveAsPDF:", "cancel AXMenu"]),
            ("another panel", panel { $0.nodes[30]!.identifier = "open-panel" }, .noSavePanel.leftOpen, ["press PDF", "press doSaveAsPDF:"]),
            ("a menu that cannot be read", panel { one in one.onPress = { if $0 == "PDF" { one.unreadable = [15] } } }, .unread.leftOpen, ["press PDF"]),
            ("no field for the name", panel { $0.nodes[33]!.identifier = nil }, .noName, ["press PDF", "press doSaveAsPDF:", "press CancelButton"]),
            ("the name is not taken", panel { $0.keepsName = true }, .noName, ["press PDF", "press doSaveAsPDF:", "name", "press CancelButton"]),
            ("no button that saves", panel { $0.nodes[35]!.identifier = nil }, .noName, ["press PDF", "press doSaveAsPDF:", "name", "press CancelButton"]),
            ("it refuses", panel { $0.refuses = ["OKButton"] }, .noName, ["press PDF", "press doSaveAsPDF:", "name", "press OKButton", "press CancelButton"]),
        ] as [(String, Panel, PrintPanelFailure, [String])] {
            await assertFails(panel, failure)
            XCTAssertEqual(panel.log, log, what)
            if failure.isPutBack { XCTAssertEqual(panel.nodes[10]!.children, before, what); XCTAssertEqual(panel.nodes[15]!.children, [], what) }
        }
    }

    // spectra-scenario: print-panel-pdf / A step that does not come about / what may stay open
    func testWhatMayStayOpenIsSaid() async {
        for (what, ignored) in [("name", "CancelButton"), ("menu", "AXMenu")] {
            let panel = Panel(); panel.ignores = [ignored]
            if what == "name" { panel.keepsName = true } else { panel.nodes[22]!.identifier = "other" }
            await assertFails(panel, (what == "name" ? PrintPanelFailure.noName : .noItem).leftOpen)
            XCTAssertGreaterThan(panel.log.filter { $0.hasSuffix(ignored) }.count, 3, "it is tried until it is seen to be closed")
        }
        XCTAssertTrue(PrintPanelFailure.noName.leftOpen.errorDescription?.contains("may still be open") == true)
        // A panel that opens late is cancelled as well.
        let late = Panel(); late.ignores = ["doSaveAsPDF:"]; late.onCancelMenu = { late.nodes[10]!.children.append(30) }
        await assertFails(late, .noSavePanel)
        XCTAssertEqual(late.log.last, "press CancelButton")
        let later = Panel(); later.ignores = ["doSaveAsPDF:"]
        do { _ = try await save(later, onWait: { if $0 == 115 { later.nodes[10]!.children.append(30) } }); XCTFail() } catch { XCTAssertEqual(error as? PrintPanelFailure, .noSavePanel) }
        XCTAssertEqual(later.log.last, "press CancelButton"); XCTAssertEqual(later.nodes[10]!.children, [11])
        XCTAssertGreaterThan(elapsed, 13.3, "it is looked at for 2 seconds again after one was cancelled")
        // So it is when Safari gave no answer all the time.
        let busy = Panel(); busy.onPress = { if $0 == "doSaveAsPDF:" { busy.nodes[10]!.children = [11]; busy.unanswered = .max } }
        do {
            _ = try await save(busy, onWait: { if $0 == 103 { busy.unanswered = 0 } else if $0 == 110 { busy.nodes[10]!.children.append(30) } }); XCTFail()
        } catch { XCTAssertEqual(error as? PrintPanelFailure, .unread) }
        XCTAssertEqual(busy.log.last, "press CancelButton"); XCTAssertEqual(busy.nodes[10]!.children, [11])
        // A command that was stopped closes the menu all the same.
        let stopped = Panel(); stopped.nodes[22]!.identifier = "other"
        do { _ = try await save(stopped, onWait: { _ in throw CancellationError() }); XCTFail() } catch { XCTAssertEqual(error as? PrintPanelFailure, nil) }
        XCTAssertEqual(stopped.log, ["press PDF", "cancel AXMenu"])
        for failure in [PrintPanelFailure.panelOverIt, .noMenu.leftOpen] { XCTAssertTrue(failure.errorDescription?.contains("by the person at the Mac") == true) }
        // When the person closed both in the meantime, nothing is open.
        let gone = Panel(); gone.keepsName = true; gone.onPress = { if $0 == "CancelButton" { gone.nodes[1]!.children = [2] } }
        await assertFails(gone, .noName)
        for failure in [PrintPanelFailure.notPrinting, .panelOverIt, .noMenu, .noItem, .noSavePanel, .noName, .unread] {
            XCTAssertTrue(failure.errorDescription?.hasPrefix("Nothing was saved, and nothing was printed.") == true, "\(failure)")
        }
    }

    // spectra-scenario: print-panel-pdf / A window without the panel / what it is instead
    func testOnlyThePanelThatPrintsInTheNamedWindowIsUsed() async {
        let other = Panel(); await assertFails(other, window: 43, .notPrinting); XCTAssertEqual(other.log, [])
        let gone = Panel(); await assertFails(gone, window: 44, .unread); XCTAssertEqual(gone.log, [])
        // It is asked for a while: a window can be missing from one answer.
        let blink = Panel(); blink.nodes[1]!.id = 7
        _ = try? await save(blink, onWait: { if $0 == 2 { blink.nodes[1]!.id = 42 } }); XCTAssertEqual(blink.log.last, "press OKButton")
        try? FileManager.default.removeItem(atPath: destination)
        let alert = Panel(); alert.nodes[10]!.identifier = nil; await assertFails(alert, .notPrinting); XCTAssertEqual(alert.log, [])
        let second = Panel(); second.nodes[1]!.children.append(30); await assertFails(second, .notPrinting); XCTAssertEqual(second.log, [])
        let over = Panel(); over.nodes[10]!.children.append(30); await assertFails(over, .panelOverIt); XCTAssertEqual(over.log, [])
    }

    // spectra-scenario: print-panel-pdf / The file of the panel / one that does not come
    func testAFileThatDoesNotComeIsSaidByItsName() async {
        let panel = Panel()
        await assertFails(panel, .notFound(name: Self.name + ".pdf"), file: nil)
        XCTAssertEqual(elapsed, 60, accuracy: 2)
        let text = PrintPanelFailure.notFound(name: "a.pdf").errorDescription ?? ""
        XCTAssertTrue(text.contains("a.pdf") && text.contains("Nothing was printed") && !text.contains("Nothing was saved"), text)
        XCTAssertTrue(text.contains("can still be open") && text.contains("dialog list") && !text.contains("onfirmed"), text)
    }

    // spectra-scenario: print-panel-pdf / The file of the panel / one that is still being written
    func testAFileIsTakenWhenItIsWhole() async throws {
        let whole = Self.pdf(pages: 3), file = folder.appendingPathComponent("last used/\(Self.name).pdf")
        let result = try await save(Panel(), file: whole.prefix(whole.count / 2), onWait: { if $0 == 9 { try! whole.write(to: file) } })
        XCTAssertEqual(result.pages, 3)
    }

    // spectra-scenario: print-panel-pdf / The file of the panel / one that is no PDF, or cannot be moved
    func testWhatCannotBeTakenStaysAndIsNamed() async throws {
        let file = folder.appendingPathComponent("last used/\(Self.name).pdf")
        do { _ = try await save(Panel(), file: Data("not a pdf".utf8)); XCTFail() }
        catch { XCTAssertEqual((error as? PrintPanelFailure)?.keptPath, file.path, "\(error)") }
        XCTAssertEqual(elapsed, 10, accuracy: 2)
        XCTAssertEqual(leftOvers, [file.lastPathComponent])
        try FileManager.default.removeItem(at: file)
        // The destination came into being in the meantime.
        let panel = Panel(), path = destination
        panel.saves = { _ in try! Data("mine".utf8).write(to: URL(fileURLWithPath: path)) }
        do { _ = try await save(panel); XCTFail() }
        catch { XCTAssertEqual((error as? PrintPanelFailure)?.keptPath, file.path); XCTAssertTrue((error as? LocalizedError)?.errorDescription?.contains(file.path) == true) }
        XCTAssertEqual(try String(contentsOfFile: destination, encoding: .utf8), "mine")
        try FileManager.default.removeItem(at: file)
        let result = try await save(Panel(), force: true)
        XCTAssertEqual(result.pages, 1)
    }

    // spectra-scenario: print-panel-pdf / The file of the panel / one that never becomes whole
    func testAFileThatKeepsGrowingIsNamed() async throws {
        let file = folder.appendingPathComponent("last used/\(Self.name).pdf"), half = Self.pdf().prefix(200)
        do { _ = try await save(Panel(), file: half, onWait: { try! (half + Data(repeating: 32, count: $0)).write(to: file) }); XCTFail() }
        catch { XCTAssertEqual(error as? PrintPanelFailure, .kept(path: file.path, why: "It was not seen to be whole in time.")) }
        XCTAssertEqual(elapsed, 60, accuracy: 2); XCTAssertEqual(leftOvers, [file.lastPathComponent])
        // One that was saved when the command was stopped.
        let panel = Panel()
        do { _ = try await save(panel, file: half, onWait: { _ in if panel.log.last == "press OKButton" { throw CancellationError() } }); XCTFail() }
        catch { XCTAssertEqual(error as? PrintPanelFailure, .kept(path: file.path, why: "The command was stopped before it was copied.")) }
    }

    private final class Changing: SavedFileWatching, @unchecked Sendable {
        let path: String, change: () -> [String]
        init(_ path: String, _ change: @escaping () -> [String]) { (self.path, self.change) = (path, change) }
        func found() -> [String] { [path] }
        func foundByNow() -> [String] { change() }
    }

    // spectra-scenario: print-panel-pdf / The file of the panel / one that changes after it was copied
    func testAFileThatWasChangedOrMovedMeanwhile() async throws {
        let file = folder.appendingPathComponent("last used/\(Self.name).pdf"), moved = folder.appendingPathComponent("\(Self.name).pdf"), fm = FileManager.default
        for (what, change, left) in [
            ("changed", { try! Self.pdf(pages: 5).write(to: file, options: []); return [file.path] }, [file]),
            ("the same size", { try! fm.setAttributes([.modificationDate: Date(timeIntervalSince1970: 9)], ofItemAtPath: file.path); return [file.path] }, [file]),
            ("another file", { try! fm.removeItem(at: file); try! Self.pdf().write(to: file); return [file.path] }, [file]),
            ("moved", { try! fm.moveItem(at: file, to: moved); return [file.path, moved.path] }, []),
            ("removed", { try! fm.removeItem(at: file); return [file.path] }, []),
        ] as [(String, () -> [String], [URL])] {
            try Self.pdf().write(to: file); warned = ""
            let panel = Panel(), steps = PrintPanelPDF(windowID: 42, name: Self.name, wait: { _ in }, warn: { self.warned += $0 }, controls: { _ in panel })
            let result = try await steps.save(to: destination, force: true, watch: Changing(file.path, change))
            XCTAssertEqual(result.pages, 1, what)
            XCTAssertEqual([file, moved].filter { fm.fileExists(atPath: $0.path) }, left, what)
            XCTAssertEqual(warned.split(separator: "\n").dropFirst().map(String.init), left.map { "  " + $0.path }, what)
            left.forEach { try? fm.removeItem(at: $0) }
        }
    }

    // spectra-scenario: print-panel-pdf / The file of the panel / another file of that name
    func testOfTwoFilesOfTheNameNoneIsRemoved() async throws {
        let copy = folder.appendingPathComponent("\(Self.name).pdf"), panel = Panel()
        panel.saves = { _ in try! Self.pdf(pages: 2).write(to: copy) }
        let result = try await save(panel, copies: [copy.path])
        XCTAssertEqual(result.pages, 1, "the one that came first")
        XCTAssertEqual(leftOvers, ["\(Self.name).pdf"]); XCTAssertTrue(FileManager.default.fileExists(atPath: copy.path))
        XCTAssertTrue(warned.contains("\n  \(copy.path)\n") && warned.contains("last used/\(Self.name).pdf\n"), warned)
        // One that is gone again is no file, and another name of the same file is the same one.
        try FileManager.default.removeItem(atPath: destination); try FileManager.default.removeItem(at: copy)
        let again = try await save(Panel(), copies: ["/nowhere/\(Self.name).pdf", folder.path + "/./last used/\(Self.name).pdf"])
        XCTAssertEqual(again.pages, 1); XCTAssertEqual(leftOvers, [])
    }

    /// What macOS tells of the folder, whatever the program makes of it.
    private final class Control: @unchecked Sendable {
        private let lock = NSLock()
        private var names: [String] = [], stream: FSEventStreamRef?
        init(_ folder: String) {
            var context = FSEventStreamContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(), retain: nil, release: nil, copyDescription: nil)
            stream = FSEventStreamCreate(nil, { _, info, _, paths, _, _ in
                let control = Unmanaged<Control>.fromOpaque(info!).takeUnretainedValue(), new = unsafeBitCast(paths, to: NSArray.self) as? [String] ?? []
                control.lock.withLock { control.names += new.map { ($0 as NSString).lastPathComponent } }
            }, &context, [folder] as CFArray, FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 0.1, UInt32(kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagUseCFTypes))
            FSEventStreamSetDispatchQueue(stream!, queue); FSEventStreamStart(stream!)
        }
        private let queue = DispatchQueue(label: "control")
        func told(of name: String) -> Bool { lock.withLock { names.contains(name) } }
        /// No call comes after it.
        func stop() { FSEventStreamStop(stream!); FSEventStreamInvalidate(stream!); queue.sync {}; FSEventStreamRelease(stream!) }
    }

    // spectra-scenario: print-panel-pdf / The file of the panel / how it is found
    func testTheFileIsFoundByItsNameWhereverItIs() async throws {
        XCTAssertEqual(SavedFileWatch.paths(named: "a.pdf", in: ["/x/a.pdf", "/y/a.pdf", "/y/xa.pdf", "/y/a.pdf.part", "/x/A.pdf", "/a.pdf/b"]), ["/x/a.pdf", "/y/a.pdf"])
        let name = "safari-browser-\(UUID().uuidString)", watch = try SavedFileWatch(named: name + ".pdf", below: folder.resolvingSymlinksInPath().path, search: { _ in [] })
        let control = Control(folder.resolvingSymlinksInPath().path)
        defer { watch.stop(); control.stop() }
        for other in ["other.pdf", name, name + ".pdf.part", "x" + name + ".pdf"] { try Data("x".utf8).write(to: folder.appendingPathComponent(other)) }
        let file = folder.appendingPathComponent("last used/\(name).pdf"); try Self.pdf().write(to: file)
        // A busy Mac told of it only after more than ten seconds, and one with a load of 200 not within a minute.
        for _ in 0..<1200 where watch.found().isEmpty { try await Task.sleep(nanoseconds: 50_000_000) }
        if watch.found().isEmpty, !control.told(of: name + ".pdf") { throw XCTSkip("macOS did not tell of the file within a minute, so there is nothing to test") }
        let found = try XCTUnwrap(watch.found().first)
        XCTAssertEqual(URL(fileURLWithPath: found).resolvingSymlinksInPath(), file.resolvingSymlinksInPath())
        // A second one of the name is told as well, and the first is not forgotten.
        try Self.pdf().write(to: folder.appendingPathComponent(name + ".pdf"))
        for _ in 0..<1200 where watch.found().count < 2 { try await Task.sleep(nanoseconds: 50_000_000) }
        if watch.found().count < 2 { throw XCTSkip("macOS did not tell of the second file within a minute") }
        XCTAssertEqual(watch.found().count, 2); XCTAssertEqual(watch.found().first, found)
    }

    // spectra-scenario: print-panel-pdf / The file of the panel / when macOS does not tell of it
    func testSpotlightIsAskedWhenMacOSDoesNotTellOfTheFile() throws {
        var clock = 0.0, asked: [(Double, String)] = [], known: [String] = []
        let watch = try SavedFileWatch(named: "a.pdf", below: folder.path, now: { clock }, search: { asked.append((clock, $0)); return known })
        defer { watch.stop() }
        for tick in 0..<20 { clock = Double(tick) / 5; XCTAssertEqual(watch.found(), []) }
        XCTAssertEqual(asked.map(\.0), [2, 3], "not at once, and then once a second"); XCTAssertEqual(Set(asked.map(\.1)), ["a.pdf"])
        known = ["/x/a.pdf", "/x/other.pdf", "/y/a.pdf"]; clock = 10
        XCTAssertEqual(watch.found(), ["/x/a.pdf", "/y/a.pdf"])
        // What macOS left out can be another file of the name too, so it is asked again, and before a file is removed at once.
        known.append("/z/a.pdf")
        XCTAssertEqual(watch.found().count, 2); XCTAssertEqual(asked.count, 3)
        XCTAssertEqual(watch.foundByNow(), ["/x/a.pdf", "/y/a.pdf", "/z/a.pdf"]); XCTAssertEqual(asked.count, 4)
        // A file that macOS told of, with nothing left out, needs no search.
        let told = try SavedFileWatch(named: "a.pdf", below: folder.path, now: { clock }, search: { asked.append((clock, $0)); return known })
        defer { told.stop() }
        clock = 30; told.see(["/x/a.pdf"], isIncomplete: false)
        XCTAssertEqual(told.found(), ["/x/a.pdf"]); XCTAssertEqual(told.foundByNow(), ["/x/a.pdf"]); XCTAssertEqual(asked.count, 4)
        told.see([], isIncomplete: true); XCTAssertEqual(told.found().count, 3); XCTAssertEqual(asked.count, 5)
        XCTAssertTrue(SavedFileWatch.leftOut([0, UInt32(kFSEventStreamEventFlagMustScanSubDirs | kFSEventStreamEventFlagUserDropped)])); XCTAssertFalse(SavedFileWatch.leftOut([0, UInt32(kFSEventStreamEventFlagItemCreated)]))
        // One that does not answer is not waited for.
        let start = Date(), gate = DispatchSemaphore(value: 0)
        XCTAssertEqual(SavedFileWatch.answer(within: 0.2) { gate.wait(); return ["/late"] }, []); XCTAssertLessThan(Date().timeIntervalSince(start), 5); gate.signal()
        XCTAssertEqual(SavedFileWatch.answer(within: 20) { ["/x"] }, ["/x"])
    }

    // spectra-scenario: print-panel-pdf / The printer / what is read
    func testThePrinterIsReadOnlyFromThePanelThatPrints() {
        let panel = Panel()
        func printer(_ window: Int = 42) -> String? { PrintPanelPDF(windowID: window, name: "", controls: { _ in panel }).printer() }
        XCTAssertEqual(printer(), "Office (10.0.0.9)"); XCTAssertEqual(panel.log, [])
        XCTAssertNil(printer(43)); panel.nodes[12]!.identifier = nil; XCTAssertNil(printer())
    }

    // spectra-scenario: print-panel-pdf / The printer / the command
    func testTheListingHasThePrinterOnlyWhenItIsAskedFor() throws {
        XCTAssertTrue(try DialogListCommand.parse(["--printer"]).printer); XCTAssertFalse(try DialogListCommand.parse([]).printer)
        let dialog = SafariBridge.BlockingDialog(message: "Printer", buttons: ["取消"], cancel: .init(title: "取消", isListed: true), panel: .print)
        let without = DialogListCommand.describe(dialog, windowID: 42)
        XCTAssertFalse(without.contains("\n  printer: "), without)
        XCTAssertTrue(without.contains("safari-browser dialog save-pdf --window-id 42 <path>"), without)
        XCTAssertTrue(without.contains("the folder and the printer, and what is behind this panel"), without)
        let with = DialogListCommand.describe(dialog, windowID: 42, printer: .name("Office\n(10.0.0.9)"))
        XCTAssertTrue(with.contains("\n  printer: \"Office (10.0.0.9)\"\n"), with)
        XCTAssertTrue(with.contains("the name and the folder, and what is behind this panel"), with)
        XCTAssertTrue(DialogListCommand.describe(dialog, windowID: 42, printer: .unread).contains("\n  printer: it could not be read\n"))
        // A panel that is not the one that prints has nothing to save as a PDF.
        let save = SafariBridge.BlockingDialog(message: "", buttons: ["取消"], cancel: .init(title: "取消", isListed: true), panel: .save)
        XCTAssertFalse(DialogListCommand.describe(save, windowID: 42).contains("save-pdf"))
    }

    // spectra-scenario: print-panel-pdf / A page that printed itself / what the command takes
    func testTheCommandNamesAPathAndAWindow() throws {
        let command = try DialogSavePDFCommand.parse(["/tmp/a.pdf", "--window-id", "42", "--force", "--json"])
        XCTAssertEqual(command.path, "/tmp/a.pdf"); XCTAssertEqual(command.scope.windowID, 42); XCTAssertTrue(command.force && command.json)
        XCTAssertThrowsError(try DialogSavePDFCommand.parse([])); XCTAssertThrowsError(try DialogSavePDFCommand.parse([""]))
        for said in ["synced to a cloud", "the owner of the", "print nothing", "stopped with Control-C can leave the menu"] { XCTAssertTrue((DialogSavePDFCommand.configuration.abstract + DialogSavePDFCommand.configuration.discussion).contains(said), said) }
        let json = try JSONSerialization.jsonObject(with: DialogSavePDFCommand.json(.init(path: "/tmp/a.pdf", size: 9, pages: 2), windowID: 42)) as? [String: Any]
        XCTAssertEqual(json?["path"] as? String, "/tmp/a.pdf"); XCTAssertEqual(json?["pages"] as? Int, 2); XCTAssertEqual(json?["window_id"] as? Int, 42); XCTAssertEqual(json?["source"] as? String, "print-panel")
    }

    // spectra-scenario: print-panel-pdf / A window without the panel / what the command does with it
    func testTheCommandGoesOnOnlyWithOneDialogThatCanBeThePanel() async throws {
        func window(_ provider: DialogTreeScannerTests.Provider) throws -> Int {
            try DialogSavePDFCommand.window(in: .window(42), of: WindowDialogObservation(snapshot: DialogTreeScanner<DialogTreeScannerTests.Provider>().scan(provider: provider, deadline: .now() + 5)),
                                            lookEverywhere: { .unavailable(reason: "incomplete") })
        }
        XCTAssertEqual(try window(NativePanelTests.print), 42)
        XCTAssertEqual(try window(NativePanelTests.saveOverPrint()), 42, "what is over it is said by the steps, before anything is pressed")
        XCTAssertThrowsError(try window(NativePanelTests.fileChooser())) { XCTAssertEqual($0 as? PrintPanelFailure, .notPrinting) }
        var alert = NativePanelTests.print; alert.nodes[10]!.identifier = nil
        XCTAssertThrowsError(try window(alert)) { XCTAssertEqual($0 as? PrintPanelFailure, .notPrinting) }
        var none = NativePanelTests.print; none.nodes[1]!.children = []
        XCTAssertThrowsError(try window(none)) { guard case SafariBrowserError.noBlockingDialog? = $0 as? SafariBrowserError else { return XCTFail("\($0)") } }
        var unread = NativePanelTests.print; unread.unreadableNodes = [12]
        XCTAssertThrowsError(try window(unread)) { guard case SafariBrowserError.dialogInspectionIncomplete? = $0 as? SafariBrowserError else { return XCTFail("\($0)") } }
        // A file at the destination is refused before Safari is asked anything.
        try Data().write(to: URL(fileURLWithPath: destination))
        let command = try DialogSavePDFCommand.parse([destination, "--window-id", "42"])
        do { try await command.run(); XCTFail() } catch { guard case .pdfCache(.destinationExists)? = error as? SafariBrowserError else { return XCTFail("\(error)") } }
    }
}

private extension PrintPanelFailure {
    var isPutBack: Bool { if case .stillOpen = self { false } else { true } }
}
