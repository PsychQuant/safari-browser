import ApplicationServices
import ArgumentParser
import Darwin
import Foundation

struct PdfCommand: AsyncParsableCommand {
    /// Replace the GUI boundary only in tests; real CLI runs use the native flow.
    @TaskLocal static var nativeExporter: (@Sendable (String) async throws -> Void)?

    static let configuration = CommandConfiguration(
        commandName: "pdf",
        abstract: "Export page as PDF (requires --allow-hid: it brings Safari to the front for a moment; an agent should ask the person first)",
        discussion: """
            Safari takes "Export as PDF…" only while it is in front, so it comes there for a moment, and what was in front comes back. \
            The rest is done behind it. When macOS goes to another Space for the window, Safari stays until the panel is answered. When \
            it does not, as for a full-screen window while Safari has others on your desktop, the command fails and presses nothing. \
            Neither the keyboard nor the clipboard is used. Let the command end by itself: one that is stopped with \
            Control-C can leave Safari in front, or its panel open.

            Safari first saves the file under a name of its own, such as safari-browser-3F2504E0.pdf, in the folder that was used \
            last in Safari; the command moves it from there to <path>, or names it when it has to stay there. If that folder is \
            synced to a cloud service, the file can be there for a moment. It needs the Accessibility permission. macOS 27.4 was \
            measured; on another version the panel can differ, and the command then says which step did not work.
            """
    )

    @Argument(help: "Output file path (default: page.pdf)")
    var path: String = "page.pdf"

    @Flag(name: .long, help: "Allow Safari to come to the front for a moment (required for PDF export); an agent should ask the person first (#494).")
    var allowHid = false

    @Flag(name: .long, help: "Allow replacing an existing PDF destination (also requires --allow-hid)")
    var overwrite = false

    /// #26: pdf now accepts the full TargetOptions (`--url`, `--tab`,
    /// `--document`, `--window`). The native-path resolver maps each
    /// targeting flag to a physical window + tab-in-window. When the
    /// target is a background tab, the script makes it the current tab of
    /// its window (`SafariBridge.bringTabForwardStatements`) before the menu
    /// is used.
    @OptionGroup var target: TargetOptions

    func run() async throws {
        guard allowHid else {
            FileHandle.standardError.write(Data("""
                PDF export needs Safari in front for a moment.
                Run the same command again with --allow-hid.
                ⚠️  --allow-hid brings Safari to the front. An agent should ask the person first.

                """.utf8))
            throw SafariBrowserError.appleScriptFailed("PDF export requires --allow-hid flag")
        }

        let destination = try Self.effectiveDestination(path, overwrite: overwrite)
        try await BackgroundTabs.check(target, for: .reads)
        let published = try await PDFExportTransaction.run(destination: destination, overwrite: overwrite) { staging, deadline in
            if let nativeExporter = Self.nativeExporter {
                try await nativeExporter(staging.path)
            } else {
                try await exportNative(to: staging.path, deadline: deadline)
            }
        }
        print("PDF saved to \(TerminalText.escaped(published.path))")
    }

    /// Validate raw directory semantics before extension normalization, so an
    /// existing directory or directory symlink cannot become a different file.
    static func effectiveDestination(_ path: String, overwrite: Bool) throws -> URL {
        guard !path.utf8.contains(0) else { throw ValidationError("PDF destination contains a NUL character.") }
        guard !path.isEmpty, !path.hasSuffix("/") else { throw ValidationError("PDF destination must be a file, not a directory.") }
        let expanded = (path as NSString).expandingTildeInPath
        let raw = URL(fileURLWithPath: expanded)
        try validateDestination(raw.path, overwrite: true)
        let destination = raw.pathExtension.isEmpty ? raw.appendingPathExtension("pdf") : raw
        try validateDestination(destination.path, overwrite: overwrite)
        return destination
    }

    /// What the native export is about to run: the script that checks the page and brings it forward, and the target a miss
    /// is worded for.
    struct ExportPlan {
        let script: String
        let missTarget: SafariBridge.TargetDocument
        let profile: String?
        /// Whether the resolution found the target in a background tab, so that the user is told a tab will
        /// be brought forward. The script itself checks the named tab either way.
        let switchesTab: Bool
        /// The window whose dialog would be in the way.
        var dialogKey: BlockingDialogGate.WindowKey = .front
    }

    /// Everything the native export does before Safari comes to the front (#353): `--window N` becomes the
    /// window's id once (#354), the target is resolved, and the script is built to name that window by
    /// its id. A bad window index or URL pattern throws `documentNotFound` / `ambiguousWindowMatch` here, so a
    /// typo never shows the warning for a run that does nothing. Separate from
    /// `exportNative` so a test can drive it against a fake Safari: the script itself goes straight to
    /// `osascript`.
    func plannedExport() async throws -> ExportPlan {
        let target = try await self.target.pinWindowAtStart(for: .reads)
        let profile = target.resolveProfile()
        try await SafariBridge.requireTabInFront(named: target.hasExplicitTarget || profile != nil)
        let named = target.resolve()
        let resolved = try await SafariBridge.resolveWindowLevelTarget(
            named: named, firstMatch: target.firstMatch, warnWriter: TargetOptions.stderrWarnWriter, profile: profile)
        let script = PdfCommand.openingScript(
            window: SafariBridge.actingWindow(for: resolved, named: named, profile: profile),
            tab: resolved.anchorTabIndex,
            guardClause: SafariBridge.tabGuardClause(for: resolved, named: named, firstMatch: target.firstMatch))
        return ExportPlan(
            script: script,
            missTarget: SafariBridge.actedTarget(for: resolved, named: named, profile: profile),
            profile: profile,
            switchesTab: resolved.tabIndexInWindow != nil,
            dialogKey: SafariBridge.actingWindow(for: resolved, named: named, profile: profile).windowID.map { .id($0) } ?? .front)
    }

    func exportNative(to stagingPath: String, deadline: PDFExportDeadline) async throws {
        try deadline.check()
        let plan = try await plannedExport()
        let name = "safari-browser-\(UUID().uuidString)"
        // Safari must not come to the front for what cannot end well.
        if SafariBridge.fileDialogStandIn == nil { try Self.requirePanels() }
        BlockingDialogGate.shared.check(plan.dialogKey, forceRefresh: true)
        try BlockingDialogGate.shared.throwIfBlocked(plan.dialogKey)
        // One at a time, and not while a native upload has the front: neither would know its own panel. It is given back when
        // `turn` goes.
        let turn = try await MainActor.run { try FileURLClipboard.reserve(UploadCommand.fileDialog.pasteboard()) }
        defer { withExtendedLifetime(turn) {} }
        let watch = try SavedFileWatch(named: name + ".pdf")
        defer { watch.stop() }
        try await Self.export(plan, named: name, to: stagingPath, deadline: deadline, watch: watch, controls: { seconds in
            // A test that stands in for the script does not get to the Safari of the person who runs it (#544).
            guard SafariBridge.fileDialogStandIn == nil else { throw SafariBridge.FileDialogInATest() }
            return try PrintPanelAXControls(seconds: seconds)
        })
    }

    private static func requirePanels() throws {
        guard AccessibilityTrust.coversSafari() else { throw PrintPanelFailure.noPermission }
        try AccessibilityTrust.requireFilePanels()
        do { _ = try PrintPanelAXControls(seconds: 1) } catch { throw PrintPanelFailure.unread }
    }

    /// The steps of the export, from the notices to the file at `stagingPath`. What reaches Safari and the screen are
    /// parameters, so a test runs this function, wiring included, without either.
    static func export<P: ExportMenuControls>(
        _ plan: ExportPlan, named name: String, to stagingPath: String, deadline: PDFExportDeadline, watch: some SavedFileWatching,
        controls: @escaping (TimeInterval) throws -> P,
        run: (String, TimeInterval) async throws -> String = { try await SafariBridge.runFileDialogScript($0, timeout: $1) },
        giveBack: (String) async -> Bool = FrontApplication.giveBack,
        now: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
        wait: @escaping (TimeInterval) async throws -> Void = { try await Task.sleep(nanoseconds: UInt64($0 * 1_000_000_000)) },
        warn: @escaping (String) -> Void = { FileHandle.standardError.write(Data($0.utf8)) }
    ) async throws {
        // The switch of the tab is a side effect that `--allow-hid` allows as well. Both are said before Safari moves.
        for line in exportNotices(switchesTab: plan.switchesTab) { warn(line) }
        let shown = SafariBridge.shownSpaces(), front = try? await run(FrontApplication.script, min(5, deadline.remaining()))
        var isBack = false
        func back() async {
            guard !isBack else { return }
            isBack = true
            guard let front, await giveBack(front) else { return warn("ℹ️  Safari may still be in front: what was there before could not be brought back.\n") }
        }
        var steps: PrintPanelPDF<P>, page: ExportedPage
        do {
            // One script from the check of the page to the front (#353), so nothing comes between.
            let answer = try await SafariBridge.translatingWindowLevelMarkers(target: plan.missTarget, profile: plan.profile) {
                try await run(plan.script, try deadline.remaining())
            }
            guard let read = ExportedPage(answer) else { throw SafariBrowserError.appleScriptFailed("Safari did not say which window it exports") }
            page = read
            steps = PrintPanelPDF(windowID: page.windowID, name: name, now: now, wait: wait, warn: warn, controls: controls)
            try await steps.openExport()
            // A window in a Space that was not shown cannot be read any more when the front goes back.
            if let shown, let spaces = SafariBridge.windowSpaces(1, page.windowID), spaces.isDisjoint(with: shown) {} else { await back() }
            try await steps.confirmExport {
                // A question of the page keeps it from answering.
                let address = try? await run("tell application \"Safari\" to get URL of current tab of window id \(page.windowID)", min(5, deadline.remaining()))
                guard address == page.address else { throw PrintPanelFailure.pageChanged }
            }
        } catch {
            await back()
            throw error
        }
        await back()
        // What is found late stays where it is and is named: some time has to be left to publish it.
        steps.patience = max(0, ((try? deadline.remaining()) ?? 0) - 5)
        _ = try await steps.take(watch, to: stagingPath, force: false)
    }

    /// What goes to stderr before Safari comes to the front, in order: the tab-switch notice when the target is a
    /// background tab, then the warning.
    static func exportNotices(switchesTab: Bool) -> [String] {
        var lines: [String] = []
        if switchesTab {
            lines.append("ℹ️  Target tab will be brought to the front of its window before PDF export.\n")
        }
        lines.append("⚠️  Safari comes to the front for a moment for the PDF export, and then goes back. Do not type until it has.\n")
        return lines
    }

    static func validateDestination(_ path: String, overwrite: Bool) throws {
        try PDFExportTransaction.validateDestination(path: path, overwrite: overwrite)
    }

    /// The one script of the export. Pure, so a test can look at it without Safari.
    ///
    /// #353: `window` is how the script names the window. By id, it checks that the window
    /// still exists (a missing one ends the script with `SB_WINDOW_GONE` before anything is done). When the
    /// resolution named a tab (`tab`), it then binds it, reads its URL, runs `guardClause` on that value when the
    /// tab was found by its URL, and makes it current when it is not: a tab that was already current is checked too.
    /// Then it raises the window and activates. It answers the window and the address it read (#102).
    static func openingScript(window: SafariBridge.ActingWindow, tab: Int? = nil, guardClause: String? = nil) -> String {
        let reference = window.reference
        var open: [String] = []
        if let id = window.windowID {
            open.append(SafariBridge.windowGoneCheck(windowID: id))
            open.append("set pdfWindowID to \(id)")
        } else {
            open.append("set pdfWindowID to id of \(reference)")
        }
        if let tab {
            // The URL that is compared with later is the one the check was made on, read once from the tab
            // that is bound: neither a tab switch nor a redirect in between makes another URL the expected one.
            open += SafariBridge.bringTabForwardStatements(
                windowReference: reference, tab: tab, guardClause: guardClause, readingURLInto: "pdfPageURL")
        } else {
            open.append("set pdfPageURL to URL of current tab of \(reference)")
        }
        open += [
            "set index of \(reference) to 1",
            "activate",
        ]
        return """
        tell application "Safari"
            \(open.joined(separator: "\n    "))
        end tell
        return (pdfWindowID as text) & linefeed & pdfPageURL
        """
    }
}
