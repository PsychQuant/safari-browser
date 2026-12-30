import ArgumentParser
import Foundation

struct OpenCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "open",
        abstract: "Open a URL in Safari"
    )

    @Argument(help: "URL to open")
    var url: String

    @Flag(name: .long, help: "Open in a new tab")
    var newTab = false

    @Flag(name: .long, help: "Open in a new window")
    var newWindow = false

    @Flag(
        name: .long,
        help: ArgumentHelp(
            "With --new-window: open the window in whichever profile Safari picks.",
            discussion: "Safari's new-window command has no profile selector, so `open --new-window --profile P` fails without opening anything unless this flag or --allow-hid is given (#383, #321). Without a profile it fails when several windows are open, unless this flag is given (#287). --allow-hid brings the window to the front, so an agent should ask the person first. To open the page in an existing window of profile P, use `open <url> --new-tab --profile P`."
        )
    )
    var allowUnscopedWindow = false

    @Flag(
        name: .long,
        help: ArgumentHelp(
            "With --new-window and --profile: open the window in that profile through Safari's menu, in front.",
            discussion: "Presses File > New Window > New <profile> Window with System Events, which needs Accessibility and brings the new window to the front, so an agent should ask the person first (#321). English and Traditional Chinese menus."
        )
    )
    var allowHid = false

    @Flag(
        name: .long,
        help: ArgumentHelp(
            "Opt-out of focus-existing: navigate the current tab of the front window (of the --profile) instead of focusing a matching existing tab.",
            discussion: "Once the focus-existing default lands (Group 8), this flag restores v2.4 behavior where `open` always replaces the front tab's URL via JavaScript, even when a tab with that URL already exists. It fails, and replaces nothing, when the window is known to have a dialog open (#360)."
        )
    )
    var replaceTab = false

    @Flag(
        name: .long,
        help: ArgumentHelp(
            "Bring the page to the front: its tab becomes the current one, its window is raised, and Safari comes forward.",
            discussion: "Without it nothing comes forward (#494): a new tab or window is made behind, and the flags that name it are printed. --replace-tab, or a flag that names the tab the person is looking at, still puts the page there. An agent should ask the person before it uses this flag."
        )
    )
    var foreground = false

    @OptionGroup var target: TargetOptions

    func validate() throws {
        // --new-tab names a window (pick which window to add the tab to): --window,
        // --window-id, --profile. Every flag that names a tab is rejected (#352:
        // the URL flags other than --url used to be ignored, not rejected).
        if newTab {
            if target.hasURLFlag
                || target.tab != nil || target.document != nil || target.tabInWindow != nil {
                throw ValidationError(
                    "--new-tab only supports --window, --window-id, and --profile for targeting; --url, --url-exact, --url-endswith, --url-regex, --tab, --document, and --tab-in-window are not allowed."
                )
            }
        }
        if newTab && newWindow { throw ValidationError("--new-tab conflicts with --new-window. Pick one behavior.") }
        // --new-window creates a brand-new window — no targeting makes sense.
        if newWindow {
            if target.hasExplicitTarget || target.tabInWindow != nil {
                throw ValidationError(
                    "--new-window creates a new window and does not accept any targeting flags."
                )
            }
        }
        // #383: Safari cannot be told which profile a new window opens in, so `--new-window --profile P` would
        // open it in whichever profile Safari picks and exit 0. Fail closed, before anything is sent to Safari,
        // unless the caller opts in.
        if newWindow, let profile = target.resolveProfile(), !allowUnscopedWindow, !allowHid {
            throw ValidationError(
                "--new-window cannot honor --profile \"\(profile)\": Safari opens a new window in whichever profile it picks, so nothing was opened. "
                    + (target.profileFlag == nil ? "The profile comes from \(PreferredProfile.current?.place ?? "the settings"). " : "")
                    + "To open a new window of that profile through Safari's menu, add --allow-hid; it brings that window to the front, so an agent should ask the person first. "
                    + "To open the page in an existing window of that profile, use `open <url> --new-tab --profile\(profile.hasPrefix("-") ? "=" : " ")\"\(profile)\"`. "
                    + "To open a new window in whichever profile Safari picks, add --allow-unscoped-window."
            )
        }
        if allowUnscopedWindow && !newWindow {
            throw ValidationError("--allow-unscoped-window only applies to --new-window.")
        }
        if allowHid && !(newWindow && target.resolveProfile() != nil) {
            throw ValidationError("--allow-hid only applies to --new-window with --profile.")
        }
        if allowHid && allowUnscopedWindow {
            throw ValidationError("--allow-hid opens the window in the profile, --allow-unscoped-window in any: give one of them.")
        }
        // --replace-tab is mutually exclusive with tab/window creation.
        // It forces "navigate front tab" semantics, which conflicts with
        // both "create a new tab" and "create a new window".
        if replaceTab && (newTab || newWindow) {
            throw ValidationError(
                "--replace-tab conflicts with --new-tab and --new-window. Pick one behavior."
            )
        }
    }

    func run() async throws {
        let profile = target.resolveProfile()
        if newWindow, allowHid, let profile {
            let window = try await ProfileWindow.open(url, profile: profile)
            return OpenedTab.report(.init(window: window, tab: 1), foreground: true)
        }
        if newWindow {
            // #287: a new window is in the profile that Safari picks, and with several open it can be another person's.
            if !allowUnscopedWindow { try await WindowChoice.check(target, for: .newWindow) }
            // #51: Safari's new-window API has no profile selector, so
            // --profile can't be honored here. #383: `validate()` refuses it
            // unless --allow-unscoped-window was given; then say so.
            if profile != nil {
                FileHandle.standardError.write(Data(
                    "note: --profile is ignored with --new-window (Safari opens new windows without profile selection)\n".utf8
                ))
            }
            report(try await SafariBridge.openURLInNewWindow(url, foreground: foreground))
            return
        }
        // #287: also when a tab with this very address is open: it can be another person's.
        // `--replace-tab` asks where it looks up its window, below.
        if !replaceTab { try await WindowChoice.check(target, for: .newPage) }
        if newTab {
            // #51: open the new tab in the requested profile's window. #351 / #352: by its id, never by a position
            // read after Safari is activated.
            report(try await SafariBridge.openURLInNewTab(url, window: newTabWindow(), foreground: foreground))
            return
        }
        if replaceTab {
            // Opt-out of focus-existing: navigate the (profile-scoped) target
            // document via `do JavaScript window.location.href`.
            // #354: --window N becomes the id of that window, once; `openURL` then reads the reference,
            // and navigates, as for --window-id. `--new-tab` reads the id in its own script.
            let scoped = try await target.pinWindowAtStart(for: .changes).resolveProfileScoped()
            try await SafariBridge.openURL(url, target: scoped, firstMatch: target.firstMatch, foreground: foreground, warnWriter: TargetOptions.stderrWarnWriter)
            if foreground { await BackgroundTabs.shownInFront() }
            return
        }

        // Default path — focus-existing. A targeting flag says which tab to change, so the page goes there.
        // --profile alone (#360) says whose windows, not which tab: the search and the new tab stay in that
        // profile, and the page the profile shows now is left alone. Otherwise search for an exact URL match and
        // focus it; when no match exists, open a new tab.
        // #352: `TargetOptions.hasExplicitTarget` is the one list of flags that
        // name a tab — this used to be a local copy that left out --window-id
        // and the URL flags other than --url (safari-browser#233), so
        // `open --url-endswith S <url>` opened a new tab instead.
        let hasExplicitTarget = target.hasExplicitTarget || target.tabInWindow != nil

        if hasExplicitTarget {
            // #354: --window N becomes the id of that window, once; `openURL` then reads the reference,
            // and navigates, as for --window-id. `--new-tab` reads the id in its own script.
            let scoped = try await target.pinWindowAtStart(for: .stepsDecide).resolveProfileScoped()
            try await SafariBridge.openURL(url, target: scoped, firstMatch: target.firstMatch, foreground: foreground, warnWriter: TargetOptions.stderrWarnWriter)
            if foreground { await BackgroundTabs.shownInFront() }
            return
        }

        guard foreground else {
            let match = SafariBridge.findExactMatch(url: url, in: try await SafariBridge.listAllWindows(), profile: profile)
            guard let match else {
                return report(try await SafariBridge.openURLInNewTab(url, window: newTabWindow()))
            }
            FileHandle.standardError.write(Data(try await SafariBridge.useExistingTab(match, url: url, profile: profile).utf8))
            return report(match.windowID.map { .init(window: $0, tab: match.tabInWindow) }, isNew: false)
        }
        if let found = try await SafariBridge.findExactMatchingTab(url: url, profile: profile) {
            if let window = found.notKnown {
                FileHandle.standardError.write(Data("note: open could not tell in which macOS Space window \(window) is, so it is taken for one in this Space.\n".utf8))
            }
            let place = try await SafariBridge.focusExistingTab(
                found.match,
                action: found.action,
                url: url,
                profile: profile,
                newTabWindow: { try await newTabWindow() },
                warnWriter: { msg in
                    FileHandle.standardError.write(Data(msg.utf8))
                }
            )
            // A page in another Space became the current one there, and is not what the person sees.
            return OpenedTab.report(place, foreground: found.action != .crossSpaceTabSwitch, isNew: false)
        }

        // No existing tab matches — open a new tab in the front window (of the profile).
        report(try await SafariBridge.openURLInNewTab(url, window: newTabWindow(), foreground: true))
    }

    /// Prints the flags that name the page, for the next command, and leaves the note that stops a command which names
    /// no tab (#494).
    private func report(_ place: SafariBridge.TabPlace?, isNew: Bool = true) {
        OpenedTab.report(place, foreground: foreground, isNew: isNew)
    }

    /// The window `--new-tab` creates the tab in (#351, #352):
    /// - `--window-id W`: that window; with `--profile` the
    ///   enumeration first checks W belongs to the profile (fails closed otherwise).
    /// - `--profile P [--window k]`: the id the profile-scoped enumeration read
    ///   for that window; a record without an id (`missing value`) falls
    ///   back to its position, which the script pins first.
    /// - `--window N`: the position, pinned by id in the script.
    /// - nothing: the front window.
    private func newTabWindow() async throws -> SafariBridge.NewTabWindow {
        let profile = target.resolveProfile()
        if let windowID = target.windowID {
            // Checked before anything is sent, with or without --profile, so a
            // missing id is a targeting miss rather than a raw AppleScript error.
            try SafariBridge.checkWindowID(windowID, profile: profile, in: await SafariBridge.listAllWindows())
            return .id(windowID)
        }
        guard let profile else { return target.window.map { .index($0) } ?? .front }
        let base: SafariBridge.TargetDocument = target.window.map { .windowIndex($0) } ?? .frontWindow
        let resolved = try await SafariBridge.resolveNativeTarget(
            from: base,
            firstMatch: target.firstMatch,
            warnWriter: TargetOptions.stderrWarnWriter,
            profile: profile
        )
        return resolved.windowID.map { .id($0) } ?? .index(resolved.windowIndex)
    }
}

/// What `open` and `tab new` say about the tab they made (#494): on stdout only the flags that name it, so that a script
/// can take them as they are, and the sentence on stderr.
enum OpenedTab {
    static func report(_ place: SafariBridge.TabPlace?, foreground: Bool, isNew: Bool = true) {
        guard let place else {
            guard !foreground else { return BackgroundTabs.shown(in: nil) }
            TargetOptions.stderrWarnWriter("note: Safari did not say which tab it is; find it with `safari-browser documents`. A later command that names no tab is not stopped because of this page.\n")
            return
        }
        print(place.flags)
        guard !foreground else { return BackgroundTabs.shown(in: place.window) }
        if isNew {
            TargetOptions.stderrWarnWriter(place.isInFront
                ? "note: the page is the one in front in Safari, and Safari itself was not brought forward. Give the flags above to the next command.\n"
                : "note: opened in the background. Give the flags above to the next command. --foreground shows the page; an agent should ask the person first.\n")
        }
        if !BackgroundTabs.add(place) {
            TargetOptions.stderrWarnWriter("note: this could not be noted, so a later command that names no tab is not stopped because of this page. Give it the flags above.\n")
        }
    }
}
