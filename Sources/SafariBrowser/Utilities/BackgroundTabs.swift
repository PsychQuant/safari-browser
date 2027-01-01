import Foundation

/// What a command does with the page, for the case that it names no tab (#494). Every call of
/// `TargetOptions.pinWindowAtStart(for:)` says it: there is no default, so a new command cannot leave it out.
enum PageUse: Sendable {
    /// It changes the page, its address, its storage or its tab, or runs code of the caller in it.
    case changes
    /// It only reads.
    case reads
    /// `exec`: each step says it for itself.
    case stepsDecide
}

/// The tab that `open` and `tab new` put last behind what the person is looking at (#494), one for each window.
///
/// A command without a target acts on the current tab of the front window. After `open` that used to be the new page;
/// now it is the page the person is reading. The two commands are processes of their own, so the first one leaves a
/// note for the second: the id of the window, the position of the tab and the time, and nothing about the page.
///
/// While the note counts, a command without a target may change a page only when the tab in front is the one that was
/// opened last. Whether that tab is still there is not asked: when it is gone, the one in front is the person's too.
enum BackgroundTabs {
    struct Entry: Codable, Equatable, Sendable {
        let window: Int
        /// nil when `close` closed it, or when it is not known where it is after a close that Safari has not carried out.
        var tab: Int?
        let time: TimeInterval
        /// true after a command chose what the front window shows: the note then counts with `--profile` only.
        var past: Bool?
    }

    /// How long a note counts. A choice: a run that opens a page and goes on with it is over by then, or names its tab.
    static let lifetime: TimeInterval = 30 * 60

    /// The file of the notes. nil under XCTest: a test must not read what the person's own commands left, nor leave
    /// anything for them.
    @TaskLocal static var file: String? = ProcessInfo.processInfo.processName == "xctest" ? nil
        : folder() + "/safari-browser-background-tabs.json"
    /// The temporary folder that macOS gives the user. Not `$TMPDIR`: it can differ from one command to the next, and
    /// without it `/tmp` is a folder of everyone.
    static func folder() -> String {
        var path = [CChar](repeating: 0, count: Int(PATH_MAX))
        guard confstr(_CS_DARWIN_USER_TEMP_DIR, &path, path.count) > 0 else { return NSTemporaryDirectory() }
        return String(cString: path)
    }
    @TaskLocal static var now: @Sendable () -> TimeInterval = { Date().timeIntervalSince1970 }

    /// The one that was opened last comes last.
    static func entries() -> [Entry] {
        guard let file, let data = FileManager.default.contents(atPath: file),
              let all = try? JSONDecoder().decode([Entry].self, from: data) else { return [] }
        let now = now()
        return all.filter { $0.time <= now && now - $0.time < lifetime }
    }

    /// false when the note could not be written. That is not an error of `open`, which has done its work.
    static func add(_ place: SafariBridge.TabPlace) -> Bool {
        change { $0.filter { $0.window != place.window } + [Entry(window: place.window, tab: place.tab, time: now())] }
    }

    /// After a command that chose what the front window shows (`--foreground`, or `tab N` there), a command without a
    /// target means that page again. In the other windows nothing was chosen, so their notes stay for `--profile`.
    /// `window` is nil when the front one is not known; its note stays then as well.
    static func shown(in window: Int?) {
        guard !entries().isEmpty else { return }
        _ = change { all in
            all.filter { $0.window != window }.map { Entry(window: $0.window, tab: $0.tab, time: $0.time, past: true) }
        }
    }

    /// The same for a command that does not know the id of the window it brought to the front. Without a note Safari is
    /// not asked.
    static func shownInFront() async {
        guard !entries().isEmpty else { return }
        shown(in: await SafariBridge.frontWindowID())
    }

    /// `close` closed this tab: the tabs to its right have moved up by one.
    static func closed(_ place: SafariBridge.TabPlace) {
        guard entries().contains(where: { $0.window == place.window }) else { return }
        _ = change { all in
            all.map { entry in
                guard entry.window == place.window, let tab = entry.tab, tab >= place.tab else { return entry }
                return Entry(window: entry.window, tab: tab == place.tab ? nil : tab - 1, time: entry.time, past: entry.past)
            }
        }
    }

    /// This tab can still close (#595), so where the noted tabs from it on will be is not known; without a tab that is so for
    /// the whole window, or all windows if even the id is unknown. A command without a target then changes nothing until a tab is named.
    static func unsure(_ place: SafariBridge.TabPlace?, windowID: Int? = nil) {
        guard !entries().isEmpty else { return }
        _ = change { all in
            all.map { entry in
                if let id = place?.window ?? windowID, entry.window != id { return entry }
                if let place, (entry.tab ?? 0) < place.tab { return entry }
                return Entry(window: entry.window, tab: nil, time: entry.time, past: entry.past)
            }
        }
    }

    /// Reads, changes and writes while no other command does: two that end at the same moment would else lose one of
    /// their notes. A lock that is held for a second is not waited for any longer.
    private static func change(_ new: ([Entry]) -> [Entry]) -> Bool {
        guard let file else { return true }
        let lock = Darwin.open(file + ".lock", O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
        defer { if lock >= 0 { Darwin.close(lock) } }
        for _ in 0..<100 where lock >= 0 {
            if flock(lock, LOCK_EX | LOCK_NB) == 0 { break }
            usleep(10_000)
        }
        do {
            try JSONEncoder().encode(new(entries())).write(to: URL(fileURLWithPath: file), options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file)
            return true
        } catch { return false }
    }

    /// Stops a command that changes a page and names no tab, unless the tab it would act on is the one that was opened
    /// last. Not known, because Safari does not answer, is not the same. When Safari says that no tab is in front, there is
    /// no page of anyone, and the command says itself what is missing. One that reads gets a line on stderr. Without
    /// a note Safari is not asked anything.
    static func check(
        _ target: TargetOptions, for use: PageUse,
        warn: (String) -> Void = { TargetOptions.stderrWarnWriter($0) }
    ) async throws {
        guard use != .stepsDecide, !target.hasExplicitTarget else { return }
        try await WindowChoice.check(target) // with several windows it is stopped whatever was opened (#287)
        guard !entries().isEmpty else { return }
        let last: Entry, inFront: (window: Int, tab: Int)?
        if let profile = target.resolveProfile(), !profile.isEmpty {
            // `--profile` names whose windows, not which tab: the command would act on the front one of that person.
            let windows = try await SafariBridge.listAllWindows().filter { $0.profile == profile }
            guard let noted = entries().last(where: { entry in windows.contains { $0.windowID == entry.window } }) else { return }
            last = noted
            if windows.first?.tabs.isEmpty == true { return }
            inFront = windows.first.flatMap { window in window.windowID.map { ($0, window.currentTabIndex) } }
        } else {
            guard let newest = entries().last(where: { $0.past != true }) else { return }
            last = newest
            inFront = await SafariBridge.readWindowAnchor(index: 1).map { ($0.windowID, $0.currentTabIndex) }
            try Task.checkCancellation()
            if inFront == nil, try await SafariBridge.noTabInFront() != nil { return }
        }
        if let inFront, inFront.window == last.window, inFront.tab == last.tab { return }
        let unnamed = BackgroundTabNotNamed(place: last.tab.map { .init(window: last.window, tab: $0) }, use: use)
        guard use == .changes else { return warn(unnamed.message + "\n") }
        throw unnamed
    }
}

/// #494: a page was opened in the background, and a command that names no tab would act on the one in front.
struct BackgroundTabNotNamed: LocalizedError, CustomStringConvertible, Equatable {
    /// nil when it has been closed since, or it is not known where it is (`BackgroundTabs.unsure`).
    let place: SafariBridge.TabPlace?
    let use: PageUse

    var message: String {
        let which = place.map { "The page that was opened last is in the background: add `\($0.flags)` (or --url with a part of its address) to use it" }
            ?? "The page that was opened last has been closed, or its position is no longer known; `safari-browser documents` lists the others"
        return use == .changes
            ? """
            This command names no tab, so it would act on the tab that is in front now, which someone may be using. \
            Nothing was sent to it. \(which). To use the tab in front all the same, name its window: --window 1.
            """
            : "note: this command names no tab, so it reads the tab that is in front now. \(which)."
    }

    var errorDescription: String? { message }
    /// The daemon and the steps of `exec` put an error into text this way.
    var description: String { message }
}
