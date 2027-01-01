import ApplicationServices
import Foundation

/// A page that printed itself is saved as a PDF through the panel that prints (#302). Each control of it has an identifier
/// that is the same in every language (measured on macOS 27.4), and everything is done by an action of Accessibility: no key
/// is pressed, and Safari stays where it is. The button that prints is not named here, so nothing can press it.
///
/// A panel that saves does not say in which folder it is, and takes no path as a name. So the file gets a name that no other
/// has, macOS tells where a file of that name came into being, and it is moved from there to where it was asked for.
enum PrintPanelAction: String { case press = "AXPress", cancel = "AXCancel" }

protocol PrintPanelControls {
    associatedtype Node: Equatable
    func windows() throws -> [Node]
    func windowID(_ node: Node) throws -> Int
    func string(_ node: Node, _ attribute: String) throws -> String?
    /// Empty when it has none.
    func children(_ node: Node) throws -> [Node]
    /// false when it is certain that nothing was done.
    func perform(_ action: PrintPanelAction, _ node: Node) -> Bool
    func set(_ node: Node, value: String) -> Bool
}

indirect enum PrintPanelFailure: LocalizedError, Equatable {
    case notPrinting, panelOverIt, noMenu, noItem, noSavePanel, noName, unread
    /// Of "Export as PDF…" (#102).
    case noPermission, inTheWay, noExport, pageChanged
    /// The same, and it was not seen that no panel is open.
    case exportLeftOpen(PrintPanelFailure)
    /// The same, and it was not seen that the menu is closed and nothing is open over the panel.
    case stillOpen(PrintPanelFailure)
    /// "Save" was pressed, and no file of this name came.
    case notFound(name: String)
    /// The file was saved, and could not be moved to where it was asked for.
    case kept(path: String, why: String)

    var leftOpen: PrintPanelFailure { .stillOpen(self) }
    var keptPath: String? { if case .kept(let path, _) = self { path } else { nil } }

    var errorDescription: String? {
        let nothing = "Nothing was saved, and nothing was printed."
        switch self {
        case .notPrinting: return nothing + " The window does not show the panel that prints, or shows more than that. `safari-browser dialog list` says what it shows."
        case .panelOverIt: return nothing + " Another panel is open over the one that prints. `safari-browser dialog list` shows it. `dialog dismiss --cancel` cancels it when it is the one that saves; any other has to be answered by the person at the Mac."
        case .noMenu: return nothing + " The panel that prints has no \"PDF\" button that can be pressed."
        case .noItem: return nothing + " The menu of the \"PDF\" button did not open, or cannot save a PDF."
        case .noSavePanel: return nothing + " The panel that saves did not open in time."
        case .noName: return nothing + " The panel that saves did not take or keep the name of the file, or its button could not be pressed."
        case .unread: return nothing + " The window could not be read. A window in a Space that is not shown now cannot be."
        case .noPermission: return nothing + " `pdf` uses the menu of Safari and needs Accessibility for the whole Mac. `safari-browser setup`, run by a person in a terminal, says how to give it."
        case .inTheWay: return nothing + " The window shows a dialog or a panel. `safari-browser dialog list` says what it shows; it has to be answered first."
        case .noExport: return nothing + " \"Export as PDF…\" in the File menu of Safari could not be used for this window. Another window can have come to the front, or Safari cannot export this page."
        case .pageChanged: return nothing + " The tab went to another address, or did not answer, before the page was saved."
        case .exportLeftOpen(let why): return (why.errorDescription ?? "") + " The panel that saves may still be open. `safari-browser dialog list` shows it, and `dialog dismiss --cancel` cancels it."
        case .stillOpen(let why): return (why.errorDescription ?? "") + " The menu of the \"PDF\" button, or a panel over the one that prints, may still be open. `safari-browser dialog list` shows such a panel, and `dialog dismiss --cancel` cancels one that saves. Any other panel, and the menu, which keeps Safari from answering, have to be closed by the person at the Mac."
        case .notFound(let name):
            return "Nothing was printed. \"Save\" was pressed, and no file \"\(name)\" was found. Safari can still be writing it, to the folder that was used last, or the panel that saves can still be open or say what went wrong: see `safari-browser dialog list` and its window before you try again."
        case .kept(let path, let why):
            return "Nothing was printed. The page was saved, and is not where you asked for it. \(why)\nIt is here: \(TerminalText.escaped(path, limit: 2048))"
        }
    }
}

struct PrintPanelPDF<P: PrintPanelControls> {
    let windowID: Int
    /// Without the extension, which the panel adds.
    let name: String
    var now: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
    var wait: (TimeInterval) async throws -> Void = { try await Task.sleep(nanoseconds: UInt64($0 * 1_000_000_000)) }
    var warn: (String) -> Void = { FileHandle.standardError.write(Data($0.utf8)) }
    /// What is read through one of these has so many seconds.
    let controls: (TimeInterval) throws -> P

    /// How long the file may take to come: a long page takes its time.
    var patience: TimeInterval = 60

    private static var maxNodes: Int { 400 }
    private static var maxDepth: Int { 10 }
    /// How long a step may take to show.
    static var step: TimeInterval { 5 }

    func save(to destination: String, force: Bool, watch: some SavedFileWatching) async throws -> PDFCacheOutput.Result {
        guard let button = try await shown(Self.step, { p in
            let panel = try panel(p)
            guard try sheets(p, panel).isEmpty else { throw PrintPanelFailure.panelOverIt }
            return try one(p, in: panel, "AXMenuButton", "AXDescription", "PDF")
        }), act(.press, button) else { throw PrintPanelFailure.noMenu }
        var canOpen = false
        do { try await confirm(from: button, canOpen: &canOpen) } catch {
            if await putBack(button, settled: canOpen ? 2 : 0) { throw error }
            throw ((error as? PrintPanelFailure) ?? .unread).leftOpen
        }
        return try await take(watch, to: destination, force: force)
    }

    /// From the open menu to "Save". It is pressed last, so a failure here is one before anything was saved.
    /// `canOpen`: the panel that saves was asked for and not seen, so it can open later.
    private func confirm(from button: P.Node, canOpen: inout Bool) async throws {
        guard let item = try await shown(Self.step, { p in try one(p, in: button, "AXMenuItem", "AXIdentifier", "doSaveAsPDF:") }),
              act(.press, item) else { throw PrintPanelFailure.noItem }
        canOpen = true
        guard let save = try await shown(Self.step * 2, { p in try saving(p, over: panel(p)) }) else { throw PrintPanelFailure.noSavePanel }
        canOpen = false
        try await fill(save, with: name)
    }

    /// Gives the file its name and presses "Save". `check` is made right before that.
    func fill(_ save: P.Node, with name: String, check: () async throws -> Void = {}) async throws {
        guard let field = try await shown(Self.step, { p in try one(p, in: save, "AXTextField", "AXIdentifier", "saveAsNameTextField") }),
              (try? controls(1))?.set(field, value: name) == true,
              try await shown(1, { p in try p.string(field, "AXValue") == name ? true : nil }) != nil,
              let ok = try await shown(Self.step, { p in try one(p, in: save, "AXButton", "AXIdentifier", "OKButton") }) else { throw PrintPanelFailure.noName }
        try await check()
        // The person can have changed it meanwhile, and the file would not be found.
        guard (try? controls(1).string(field, "AXValue")) == name, act(.press, ok) else { throw PrintPanelFailure.noName }
    }

    /// Closes the menu and cancels the panel that saves, and answers whether the window was seen without them. While the
    /// menu is open Safari answers nothing, so it must not stay open, whatever went wrong.
    private func putBack(_ button: P.Node, settled: TimeInterval) async -> Bool { await stays(for: settled) { isPutBack(button) } }

    /// Looks until `isSo` was true for so many seconds. false: it was not in time.
    func stays(for settled: TimeInterval, _ isSo: () -> Bool) async -> Bool {
        let start = now()
        var since: TimeInterval?
        repeat {
            since = isSo() ? since ?? now() : nil
            if let since, now() - since >= settled { return true }
            // Also when the command was stopped: what it opened has to be closed.
            do { try await wait(0.1) } catch { usleep(100_000) }
        } while now() - start < Self.step
        return false
    }

    /// Looks once, and does the next thing when something is open.
    private func isPutBack(_ button: P.Node) -> Bool {
        guard let p = try? controls(1) else { return false }
        let menus = try? p.children(button).filter { try p.string($0, "AXRole") == "AXMenu" }
        if let menu = menus?.first { _ = p.perform(.cancel, menu); return false }
        guard let top = try? sheets(p, window(p)) else { return false }
        if top.isEmpty { return true } // the person closed the panel that prints
        guard top.count == 1, (try? p.string(top[0], "AXIdentifier")) == NativePanel.print.rawValue, let over = try? sheets(p, top[0]) else { return false }
        if let save = try? saving(p, over: top[0]), let cancel = try? one(p, in: save, "AXButton", "AXIdentifier", NativePanel.cancelButton) {
            _ = p.perform(.press, cancel)
        }
        return over.isEmpty && menus != nil
    }

    /// The printer that the panel has, or nil when it cannot be read.
    func printer() -> String? {
        guard let p = try? controls(1), let panel = try? panel(p) else { return nil }
        return try? one(p, in: panel, "AXPopUpButton", "AXIdentifier", "PDPrintersPopup").flatMap { try p.string($0, "AXValue") }
    }

    // MARK: The file

    /// The first file of that name that is still there: another program can have made a copy of it, and macOS can have made it
    /// somewhere else first. It can be found before it is whole. A PDF that is cut short has no page tree, so a copy of it is
    /// refused, and it is tried again until the file is the same for a while.
    func take(_ watch: some SavedFileWatching, to destination: String, force: Bool) async throws -> PDFCacheOutput.Result {
        let start = now()
        var last: SavedFile?, since = start, isStopped = false
        while now() - start < patience {
            let files = watch.found().compactMap(SavedFile.init)
            if let file = files.first {
                if file != last { (last, since) = (file, now()) } else {
                    do {
                        let result = try PDFCacheOutput.copyVerified(from: URL(fileURLWithPath: file.path), to: destination, force: force)
                        remove(file, amid: watch.foundByNow())
                        return result
                    } catch {
                        let isCut = if case .pdfCache(let why)? = error as? SafariBrowserError { why.isUnreadable } else { false }
                        guard isCut, now() - since < 10 else { throw PrintPanelFailure.kept(path: file.path, why: error.localizedDescription) }
                    }
                }
            }
            do { try await wait(0.2) } catch { isStopped = true; break } // what was saved has to be named
        }
        if let file = watch.found().compactMap(SavedFile.init).first {
            throw PrintPanelFailure.kept(path: file.path, why: isStopped ? "The command was stopped before it was copied." : "It was not seen to be whole in time.")
        }
        throw PrintPanelFailure.notFound(name: name + ".pdf")
    }

    /// Only the file that was copied, as it was before, and only when no other of its name is there: of two it is not known
    /// which one is a copy. What stays is named.
    private func remove(_ file: SavedFile, amid paths: [String]) {
        let files = paths.compactMap(SavedFile.init)
        if files.allSatisfy({ $0.isSameFile(as: file) }), let now = files.first, now.isUnchanged(since: file) { unlink(now.path) }
        let left = paths.filter { SavedFile($0) != nil }.map { "  " + TerminalText.escaped($0, limit: 2048) }
        guard !left.isEmpty else { return }
        warn("What the panel saved was copied to where you asked for it, and this was not removed, because there is more than one file of that name, or it was changed meanwhile or cannot be removed:\n\(left.joined(separator: "\n"))\n")
    }

    // MARK: The panel

    /// What `look` finds within so many seconds, or nil when it was not there. That there was no answer at all is a failure,
    /// and a failure of its own ends it.
    func shown<T>(_ seconds: TimeInterval, every pause: TimeInterval = 0.1, _ look: (P) throws -> T?) async throws -> T? {
        let start = now()
        var answered = false
        repeat {
            do {
                if let found = try look(try controls(1)) { return found }
                answered = true
            } catch let failure as PrintPanelFailure { throw failure } catch {}
            try await wait(pause)
        } while now() - start < seconds
        guard answered else { throw PrintPanelFailure.unread }
        return nil
    }

    private struct NotListed: Error {}
    func window(_ p: P) throws -> P.Node {
        let windows = try p.windows().filter { try p.windowID($0) == windowID }
        guard windows.count == 1 else { throw NotListed() }
        return windows[0]
    }

    /// The panel that saves, over the one that prints, or over the window itself (#102).
    func saving(_ p: P, over panel: P.Node) throws -> P.Node? {
        try sheets(p, panel).first { try p.string($0, "AXIdentifier") == NativePanel.save.rawValue }
    }

    private func panel(_ p: P) throws -> P.Node {
        let sheets = try sheets(p, window(p))
        guard sheets.count == 1, try p.string(sheets[0], "AXIdentifier") == NativePanel.print.rawValue else { throw PrintPanelFailure.notPrinting }
        return sheets[0]
    }

    func sheets(_ p: P, _ node: P.Node) throws -> [P.Node] {
        try p.children(node).filter { try p.string($0, "AXRole") == "AXSheet" }
    }

    /// The one control with this role and name; nil when there is none or more than one. Neither another panel nor the
    /// folders and files of the person are looked at.
    func one(_ p: P, in root: P.Node, _ role: String, _ attribute: String, _ name: String) throws -> P.Node? {
        var pending = [(root, 0)], found: [P.Node] = [], seen = 0
        while let (node, depth) = pending.popLast() {
            seen += 1
            guard seen <= Self.maxNodes else { return nil }
            let itsRole = try p.string(node, "AXRole")
            if depth > 0, itsRole == "AXSheet" || itsRole == "AXWebArea" || itsRole.map(NativePanel.lists.contains) == true { continue }
            if itsRole == role, try p.string(node, attribute) == name { found.append(node) }
            if depth < Self.maxDepth { pending += try p.children(node).map { ($0, depth + 1) } }
        }
        return found.count == 1 ? found[0] : nil
    }

    /// false when it is certain that nothing was done.
    func act(_ action: PrintPanelAction, _ node: P.Node) -> Bool { (try? controls(1))?.perform(action, node) == true }
}

extension PDFCacheFailure {
    /// Whether the file is not a whole PDF, which one that is still being written is not.
    var isUnreadable: Bool { switch self { case .notAPDF, .unreadablePDF: true; default: false } }
}

protocol SavedFileWatching: Sendable {
    /// Every place where a file of the name is known to have come into being, the first one first as far as macOS told of it.
    /// It need not be there any more.
    func found() -> [String]
    /// The same, after one more search when something can be missing.
    func foundByNow() -> [String]
}

/// A regular file as it was at one moment.
struct SavedFile: Equatable {
    let path: String
    private let device: dev_t, inode: ino_t, size: off_t, seconds: Int, nanoseconds: Int
    init?(_ path: String) {
        var info = stat()
        guard lstat(path, &info) == 0, info.st_mode & S_IFMT == S_IFREG else { return nil }
        (self.path, device, inode, size) = (path, info.st_dev, info.st_ino, info.st_size)
        (seconds, nanoseconds) = (info.st_mtimespec.tv_sec, info.st_mtimespec.tv_nsec)
    }
    func isSameFile(as other: SavedFile) -> Bool { device == other.device && inode == other.inode }
    /// It can have another path by now.
    func isUnchanged(since other: SavedFile) -> Bool {
        isSameFile(as: other) && size == other.size && seconds == other.seconds && nanoseconds == other.nanoseconds
    }
}

/// Where macOS says that a file of one name came into being. It looks at no folder, and at no other name. When very many files
/// change at once macOS leaves events out and says only that it did (measured), so Spotlight is asked for the name as well.
final class SavedFileWatch: SavedFileWatching, @unchecked Sendable {
    struct Unavailable: LocalizedError { var errorDescription: String? { "Nothing was saved, and nothing was printed. macOS does not say where new files are made." } }
    private final class Found: @unchecked Sendable {
        let name: String
        private let lock = NSLock()
        private var paths: [String] = [], isIncomplete = false
        init(_ name: String) { self.name = name }
        func see(_ new: [String], isIncomplete: Bool) {
            let ours = SavedFileWatch.paths(named: name, in: new)
            guard !ours.isEmpty || isIncomplete else { return }
            lock.withLock {
                for path in ours where !paths.contains(path) { paths.append(path) }
                if isIncomplete { self.isIncomplete = true }
            }
        }
        var value: (paths: [String], isIncomplete: Bool) { lock.withLock { (paths, isIncomplete) } }
    }
    private let seen: Found
    private let stream: FSEventStreamRef
    private let now: () -> TimeInterval, search: (String) -> [String]
    private var nextSearch: TimeInterval

    init(named name: String, below root: String = "/", now: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
         search: @escaping (String) -> [String] = SavedFileWatch.spotlight) throws {
        seen = Found(name)
        (self.now, self.search) = (now, search)
        nextSearch = now() + 2
        // The stream keeps it as long as a call can come.
        var context = FSEventStreamContext(
            version: 0, info: Unmanaged.passUnretained(seen).toOpaque(),
            retain: { UnsafeRawPointer(Unmanaged<AnyObject>.fromOpaque($0!).retain().toOpaque()) },
            release: { Unmanaged<AnyObject>.fromOpaque($0!).release() }, copyDescription: nil)
        let flags = kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagNoDefer
        guard let stream = FSEventStreamCreate(nil, { _, info, count, paths, flags, _ in
            guard let info else { return }
            Unmanaged<Found>.fromOpaque(info).takeUnretainedValue().see(unsafeBitCast(paths, to: NSArray.self) as? [String] ?? [],
                                                                        isIncomplete: SavedFileWatch.leftOut(UnsafeBufferPointer(start: flags, count: count)))
        }, &context, [root] as CFArray, FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 0.1, UInt32(flags)) else { throw Unavailable() }
        self.stream = stream
        FSEventStreamSetDispatchQueue(stream, DispatchQueue(label: "safari-browser.saved-file"))
        guard FSEventStreamStart(stream) else { FSEventStreamInvalidate(stream); FSEventStreamRelease(stream); throw Unavailable() }
    }
    /// Byte by byte: two names that only look alike are two files.
    static func paths(named name: String, in paths: [String]) -> [String] {
        paths.filter { Data(($0 as NSString).lastPathComponent.utf8) == Data(name.utf8) }
    }
    static func leftOut(_ flags: some Sequence<FSEventStreamEventFlags>) -> Bool { flags.contains { $0 & UInt32(kFSEventStreamEventFlagMustScanSubDirs) != 0 } }

    /// A search that does not answer must not hold up the command, which has to say where the file is.
    static func spotlight(_ name: String) -> [String] { answer(within: 2) { query(name) } }
    private static let searches = DispatchQueue(label: "safari-browser.spotlight")
    static func answer(within seconds: TimeInterval, _ search: @escaping @Sendable () -> [String]) -> [String] {
        final class Box: @unchecked Sendable { var paths: [String] = [] }
        let box = Box(), item = DispatchWorkItem { box.paths = search() }
        searches.async(execute: item)
        if item.wait(timeout: .now() + seconds) == .success { return box.paths }
        item.cancel() // one that has not begun never does
        return []
    }
    /// The name is one that the command made, so it has nothing that a query would take for its own.
    private static func query(_ name: String) -> [String] {
        guard let query = MDQueryCreate(nil, "kMDItemFSName == \"\(name)\"" as CFString, nil, nil) else { return [] }
        MDQuerySetSearchScope(query, [kMDQueryScopeComputer] as CFArray, 0)
        guard MDQueryExecute(query, CFOptionFlags(kMDQuerySynchronous.rawValue)) else { return [] }
        return (0..<MDQueryGetResultCount(query)).compactMap { index in
            MDQueryGetResultAtIndex(query, index).flatMap { MDItemCopyAttribute(Unmanaged<MDItem>.fromOpaque($0).takeUnretainedValue(), kMDItemPath) as? String }
        }
    }
    func see(_ paths: [String], isIncomplete: Bool) { seen.see(paths, isIncomplete: isIncomplete) }
    func found() -> [String] { now() >= nextSearch ? foundByNow() : seen.value.paths }
    func foundByNow() -> [String] {
        let told = seen.value
        if told.paths.isEmpty || told.isIncomplete {
            nextSearch = now() + 1
            let known = search(seen.name)
            // Where macOS did not tell of a file, it can have left out another one as well.
            seen.see(known, isIncomplete: !known.isEmpty)
        }
        return seen.value.paths
    }
    func stop() { FSEventStreamStop(stream); FSEventStreamInvalidate(stream); FSEventStreamRelease(stream) }
}

/// The panel in Safari, behind whatever is in front.
struct PrintPanelAXControls: PrintPanelControls {
    let ax: NativeSelectionAXProvider
    init(seconds: TimeInterval) throws { ax = try NativeSelectionAXProvider(deadline: .now() + seconds, mustBeInFront: false) }

    func windows() throws -> [AXUIElement] { try elements(ax.root, kAXWindowsAttribute) }
    func windowID(_ node: AXUIElement) throws -> Int { try ax.windowID(node) }
    func string(_ node: AXUIElement, _ attribute: String) throws -> String? { try ax.value(node, attribute) as? String }
    func children(_ node: AXUIElement) throws -> [AXUIElement] { try elements(node, kAXChildrenAttribute) }
    func elements(_ node: AXUIElement, _ attribute: String) throws -> [AXUIElement] {
        guard let values = try ax.value(node, attribute) else { return [] }
        return (values as? [AnyObject] ?? []).filter { CFGetTypeID($0) == AXUIElementGetTypeID() }.map { $0 as! AXUIElement }
    }
    /// An action that Safari does not confirm may have been taken.
    func perform(_ action: PrintPanelAction, _ node: AXUIElement) -> Bool {
        guard (try? ax.prepare(node)) != nil else { return false }
        return NativeUploadPanelReader.canBeTaken(AXUIElementPerformAction(node, action.rawValue as CFString))
    }
    func set(_ node: AXUIElement, value: String) -> Bool {
        guard (try? ax.prepare(node)) != nil else { return false }
        return AXUIElementSetAttributeValue(node, kAXValueAttribute as CFString, value as CFString) == .success
    }
}
