import ArgumentParser
import Foundation

/// Lists every Safari tab across all windows so users can discover
/// which index / URL substring / `(window, tab-in-window)` coordinate
/// to pass to the global targeting flags (`--url`, `--window`,
/// `--tab-in-window`, `--document`). Complements the
/// `SafariBrowserError.documentNotFound` error, whose description uses
/// the same listing format.
///
/// Output is tab-level (one line per tab, including background tabs),
/// not window-level — per the `human-emulation` principle, the tab bar
/// is the ground truth a user sees, so the CLI enumerates the same
/// thing.
struct DocumentsCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "documents",
        abstract: "List all Safari tabs (index, window, tab-in-window, URL, title) for target discovery"
    )

    @Flag(name: .long, help: "Output as JSON array")
    var json = false

    @OptionGroup var target: TargetOptions

    func run() async throws {
        // #95: `documents` is the command #85 names as the way to diagnose a
        // stuck Safari, but its output is tab-level — a 0-tab window has no
        // tabs to list, so the very window causing the trouble was the one
        // thing it could not show. Read the window list too and account for
        // them. The note goes to stderr because stdout is a parseable tab list
        // (#46, #53) and a synthetic row would corrupt it for every existing
        // consumer.
        // #389: a tab that closes while the list is read (a download link's short-lived tab) used to fail the
        // whole command with -1719; the list is read again instead.
        let windows = try await SafariBridge.listAllWindowsRereadingOnChange()
        let allDocuments = SafariBridge.flattenWindowsToDocuments(windows)
        // Apply --profile filter (Issue #47) at the listing layer so
        // `documents --profile X` enumerates only the requested
        // profile's tabs. Other lock flags (--url, --window, etc.) are
        // not applied here — `documents` is for *discovery*, not
        // single-tab targeting.
        let profileFilter = target.resolveProfile()
        let documents: [SafariBridge.DocumentInfo]
        if let profile = profileFilter {
            documents = allDocuments.filter { $0.profile == profile }
        } else {
            documents = allDocuments
        }

        guard !documents.isEmpty else {
            // An empty list is an answer; whose windows were left out is not in it (#554).
            if !allDocuments.isEmpty, let note = PreferredProfile.noteOnNothing(flag: target.profileFlag != nil) { TargetOptions.stderrWarnWriter(note) }
            if json { print("[]") }
            return
        }
        // One bounded observation serves the entire filtered listing. Match
        // stable IDs retained during enumeration, never current window order.
        let observation = WindowDialogObservation.capture()
        // #321: asked only with --json or a targeting flag, so that a plain listing runs no JavaScript.
        let visibility = json || target.hasExplicitTarget || target.tabInWindow != nil || target.profile != nil
            ? await PageVisibility.states(of: documents, observation: observation) : nil
        if json {
            Self.emitDialogWarning(Self.dialogWarnings(commandName: "documents",
                statuses: documents.map { observation.status(for: $0.windowID) }, includeLegend: false))
            let data = try JSONSerialization.data(
                withJSONObject: Self.jsonRows(documents, observation: observation, visibility: visibility),
                options: [.prettyPrinted, .sortedKeys]
            )
            print(String(data: data, encoding: .utf8) ?? "[]")
            return
        }

        // #46: emit the active-tab legend to stderr so humans can decode the
        // '*' marker, while stdout stays a bit-stable parseable tab list
        // (scripts that pipe stdout are unaffected; for programmatic active
        // detection use --json's is_current field).
        TargetOptions.stderrWarnWriter(Self.legendLine())
        let dialogWarning = Self.dialogWarnings(commandName: "documents", statuses: documents.map { observation.status(for: $0.windowID) })
        Self.emitDialogWarning(dialogWarning)
        if let note = DocumentsCommand.tablessWindowNote(
            for: windows, profileFilter: profileFilter) {
            TargetOptions.stderrWarnWriter(note)
        }
        for line in Self.formatText(documents, observation: observation, visibility: visibility) {
            print(line)
        }
    }

    /// #95: names any window that has no tabs, so a window that cannot appear
    /// in a tab listing is still accounted for. Returns nil when there are
    /// none — silence is correct in the ordinary case, and a note printed
    /// every run would stop being read.
    ///
    /// Honors `--profile` so a filtered listing does not report windows the
    /// user just filtered out. A tab-less window whose profile could not be
    /// parsed is reported only in the unfiltered listing, where it is still a
    /// real answer to "what else is open?".
    static func tablessWindowNote(
        for windows: [SafariBridge.WindowInfo],
        profileFilter: String?
    ) -> String? {
        let empty = windows.filter { window in
            guard window.tabs.isEmpty else { return false }
            guard let profileFilter else { return true }
            return window.profile == profileFilter
        }
        guard !empty.isEmpty else { return nil }
        let list = empty.map { "window \($0.windowIndex)" }.joined(separator: ", ")
        let subject = empty.count == 1 ? "\(list) has" : "\(list) have"
        return """
            documents: \(subject) no tabs, so \(empty.count == 1 ? "it is" : "they are") not listed above. \
            A tab-less window still occupies its position for --window N.\n
            """
    }

    /// One-line legend explaining the `*` active-tab marker in text output.
    /// Emitted to stderr (never stdout) so the parseable tab list stays
    /// bit-stable for scripts. Pure helper for unit testing. #46.
    static func legendLine() -> String {
        "documents: '*' marks the active tab of each window (live snapshot; "
            + "a window usually has one, so multiple '*' across windows is normal, "
            + "and a window read while a tab was opening has none — "
            + "for scripting use the is_current field from --json).\n"
    }

    /// Shared wording for window annotations in documents and tabs listings.
    static func dialogLegendLine(commandName: String) -> String {
        "\(commandName): [dialog: ...] / [dialogs: N] describe visible native dialogs of the window; "
            + "unknown observation is reported separately on stderr; unmarked rows do not prove clear. "
            + "This does not mean every tab is blocked or exclude background pending dialogs. "
            + "For scripting use blocking_dialog from --json.\n"
    }

    static func emitDialogWarning(_ warning: String) {
        guard !warning.isEmpty else { return }
        if let context = DaemonRequestContext.current { context.emit(warning) }
        else { TargetOptions.stderrWarnWriter(warning) }
    }

    static func dialogWarnings(commandName: String, statuses: [WindowDialogStatus], includeLegend: Bool = true) -> String {
        var warning = includeLegend && statuses.contains { $0.state == .present } ? dialogLegendLine(commandName: commandName) : ""
        let reasons = Set(statuses.compactMap { status -> String? in
            guard status.state == .unknown, status.reason != "disabled" else { return nil }
            return status.reason ?? "incomplete"
        }).sorted()
        if !reasons.isEmpty {
            warning += "\(commandName): dialog observation unknown (\(reasons.joined(separator: ", "))); "
                + "unmarked rows may still have dialogs. Use blocking_dialog from --json for each window's state.\n"
        }
        return warning
    }

    static func jsonRows(
        _ documents: [SafariBridge.DocumentInfo], observation: WindowDialogObservation, visibility: [PageVisibility]? = nil
    ) -> [[String: Any]] {
        documents.enumerated().map { index, doc in
            [
                "index": doc.index,
                "window": doc.window,
                // #352: the stable id `--window-id` takes (same value as
                // `blocking_dialog.window_id`); null when it could not be read.
                "window_id": doc.windowID as Any? ?? NSNull(),
                "tab_in_window": doc.tabInWindow,
                "is_current": doc.isCurrent,
                "visibility": (visibility?[index] ?? .unknown).rawValue,
                "url": doc.url,
                "title": doc.title,
                "profile": doc.profile as Any? ?? NSNull(),
                "blocking_dialog": observation.status(for: doc.windowID).jsonObject,
            ]
        }
    }

    /// Pure formatter for the text output mode. Exposed for unit testing
    /// independently of Safari.
    ///
    /// Issue #47: when ANY document in the list has a non-nil profile,
    /// the formatter inserts a `[profile]` column between the
    /// `wN.tM` coordinates and the URL. When the entire list has
    /// `profile == nil` (single-profile or pre-Safari 17 setups), the
    /// column is omitted — preserving bit-exact output for users who
    /// don't have multi-profile enabled (zero break for legacy parsers).
    static func formatText(
        _ documents: [SafariBridge.DocumentInfo], observation: WindowDialogObservation? = nil, visibility: [PageVisibility]? = nil
    ) -> [String] {
        let hasAnyProfile = documents.contains { $0.profile != nil }
        // #56: pad the [profile] column to the widest bracketed value so the
        // URL column stays aligned across variable-length profile names.
        // Width is by Character count; CJK names occupy fewer display columns
        // than their count, so alignment is exact only for same-script names
        // (true display-width alignment is out of scope — see #56).
        // #369: titles are page text, and a profile can be when the name of a
        // window and its title do not fit (#364); both are escaped like the local-data rows, which
        // share this row's two-space columns and ` — ` separator, so a page
        // cannot print a line or a column that reads as a real row. `--json`
        // keeps them as Safari returned them.
        var profileCols: [(text: String, width: Int)] = []
        var profileColWidth = 0
        if hasAnyProfile {
            profileCols.reserveCapacity(documents.count)
            var previous: String?
            for doc in documents {
                // String equality would collapse canonically equivalent spellings.
                if let name = doc.profile, let previous, name.utf8.elementsEqual(previous.utf8),
                   let last = profileCols.last {
                    profileCols.append(last)
                    continue
                }
                let text = "[\(doc.profile.map(LocalDataOutput.sanitizeTextField) ?? "-")]"
                let width = text.count
                profileColWidth = max(profileColWidth, width)
                profileCols.append((text, width))
                previous = doc.profile
            }
        }
        var dialog = ListingDialogSuffix(observation)
        return documents.enumerated().map { index, doc in
            let marker = doc.isCurrent ? "*" : " "
            let coords = "w\(doc.window).t\(doc.tabInWindow)"
            let body = "\(doc.url) — \(LocalDataOutput.sanitizeTextField(doc.title))"
            let suffix = (dialog.text(for: doc.windowID).map { " " + $0 } ?? "")
                + (visibility?[index] == .hidden ? " [hidden]" : visibility?[index] == .unknown ? " [visibility unknown]" : "")
            if hasAnyProfile {
                let (raw, width) = profileCols[index]
                let profileCol = raw + String(repeating: " ", count: profileColWidth - width)
                return "[\(doc.index)] \(marker) \(coords)  \(profileCol)  \(body)\(suffix)"
            }
            return "[\(doc.index)] \(marker) \(coords)  \(body)\(suffix)"
        }
    }
}
