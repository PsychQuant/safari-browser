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

/// The tabs that `open` and `tab new` put behind what the person is looking at (#494).
///
/// A command without a target acts on the current tab of the front window. After `open` that used to be the new page;
/// now it is the page the person is reading. The two commands are processes of their own, so the first one leaves a
/// note for the second: the id of the window, the position of the tab and the time, and nothing about the page.
enum BackgroundTabs {
    struct Entry: Codable, Equatable, Sendable {
        let window: Int
        let tab: Int
        let time: TimeInterval
    }

    /// How long a note counts. A choice: a run that opens a page and goes on with it is over by then, or names its tab.
    static let lifetime: TimeInterval = 30 * 60
    private static let most = 20

    /// The file of the notes, in the folder of the daemon's socket. nil under XCTest: a test must not read what the
    /// person's own commands left, nor leave anything for them.
    @TaskLocal static var file: String? = ProcessInfo.processInfo.processName == "xctest" ? nil
        : (ProcessInfo.processInfo.environment["TMPDIR"] ?? "/tmp") + "/safari-browser-background-tabs.json"
    @TaskLocal static var now: @Sendable () -> TimeInterval = { Date().timeIntervalSince1970 }

    static func entries() -> [Entry] {
        guard let file, let data = FileManager.default.contents(atPath: file),
              let all = try? JSONDecoder().decode([Entry].self, from: data) else { return [] }
        let now = now()
        return all.filter { $0.time <= now && now - $0.time < lifetime }
    }

    /// Notes that cannot be written are not an error of `open`, which has done its work.
    static func add(_ place: SafariBridge.TabPlace) {
        write(Array((entries().filter { ($0.window, $0.tab) != (place.window, place.tab) }
            + [Entry(window: place.window, tab: place.tab, time: now())]).suffix(most)))
    }

    /// After a command that chose what the front window shows (`--foreground`, or `tab N` there), a command without a
    /// target means that page again.
    static func forget() {
        guard let file, FileManager.default.fileExists(atPath: file) else { return }
        write([])
    }

    private static func write(_ all: [Entry]) {
        guard let file, let data = try? JSONEncoder().encode(all) else { return }
        try? data.write(to: URL(fileURLWithPath: file), options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file)
    }

    /// Stops a command that changes a page and names no tab while the front window shows another tab than the one that
    /// was opened behind it. One that reads gets a line on stderr. Without a note Safari is not asked anything.
    static func check(
        _ target: TargetOptions, for use: PageUse,
        warn: (String) -> Void = { TargetOptions.stderrWarnWriter($0) }
    ) async throws {
        guard use != .stepsDecide, !target.hasExplicitTarget else { return }
        let noted = entries()
        guard !noted.isEmpty else { return }
        let last: Entry
        if let profile = target.resolveProfile(), !profile.isEmpty {
            // `--profile` names whose windows, not which tab: the command would act on the front one of that person.
            let windows = try await SafariBridge.listAllWindows().filter { $0.profile == profile }
            guard let front = windows.first,
                  !noted.contains(where: { ($0.window, $0.tab) == (front.windowID, front.currentTabIndex) }),
                  let open = noted.last(where: { entry in windows.contains { $0.windowID == entry.window && $0.tabs.count >= entry.tab } })
            else { return }
            last = open
        } else {
            guard let front = await SafariBridge.readWindowAnchor(index: 1),
                  !noted.contains(where: { ($0.window, $0.tab) == (front.windowID, front.currentTabIndex) }) else { return }
            // Only now, where the command would stop, it is worth asking whether the tabs are still there.
            var open: Entry?
            for entry in noted.reversed() where open == nil {
                if let window = await SafariBridge.readTabAnchor(windowID: entry.window), window.tabCount >= entry.tab { open = entry }
            }
            try Task.checkCancellation()
            guard let open else { return forget() }
            last = open
        }
        let unnamed = BackgroundTabNotNamed(place: .init(window: last.window, tab: last.tab), use: use)
        guard use == .changes else { return warn(unnamed.message + "\n") }
        throw unnamed
    }
}

/// #494: a page was opened in the background, and a command that names no tab would act on the one in front.
struct BackgroundTabNotNamed: LocalizedError, Equatable {
    let place: SafariBridge.TabPlace
    let use: PageUse

    var message: String {
        let which = "The page that was opened last is in the background: add `\(place.flags)` (or --url with a part of its address) to use it"
        return use == .changes
            ? """
            This command names no tab, so it would act on the tab that is in front now, which someone may be using. \
            Nothing was sent to it. \(which). To use the tab in front all the same, name its window: --window 1.
            """
            : "note: this command names no tab, so it reads the tab that is in front now. \(which)."
    }

    var errorDescription: String? { message }
}
