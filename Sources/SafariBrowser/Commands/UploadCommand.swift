import AppKit
import ArgumentParser
import Foundation

struct UploadCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "upload",
        abstract: "Upload a file via file input element"
    )

    @Argument(help: "CSS selector of the file input element")
    var selector: String

    @Argument(help: "Path to the file to upload. A relative path is resolved against the working directory of the safari-browser process (for `mcp`, the directory the server started in), not against the folder the file dialog shows.")
    var filePath: String

    @Flag(name: .long, help: "Put the file in through JavaScript, up to 10 MB. This is the default; the flag is kept for scripts that name it.")
    var js = false

    @Flag(name: .long, help: ArgumentHelp(
        "Choose the file in Safari's file dialog, for files over 10 MB. Brings Safari to the front and uses the clipboard until the file is chosen.",
        discussion: "Needs Accessibility. An agent should ask the person before it uses this flag (#494)."))
    var native = false

    @Flag(name: .long, help: "The same as --native; an agent should ask the person first.")
    var allowHid = false

    @Option(name: .long, help: """
        CSS selector of a frame in the page; the file input is then looked up inside that frame. Needs --js. \
        The frame must be of the page's own origin, and both selectors must match exactly one element.
        """)
    var frame: String?

    @Option(
        name: .long,
        help: """
            Seconds before the native file dialog subprocess is terminated (default: 60). \
            The dialog, the menu item and the check of the chosen file share this one limit, \
            and up to 3 seconds of it are kept for the clean-up.
            """
    )
    var timeout: Double = 60.0

    @OptionGroup var target: TargetOptions

    /// #24 fix: `--js` path hard cap. Above this size, the base64 + JS
    /// DataTransfer approach is fundamentally unsafe (V8 memory pressure,
    /// osascript roundtrip count) even with the R1 Array.push fix. Users
    /// MUST use `--native` for large files — it mimics human upload and
    /// is the canonical path.
    private static let jsHardCapBytes = 10 * 1_048_576   // 10 MB

    /// The stderr warning of the native path, written before it changes the clipboard and before the file
    /// dialog opens (#104, #101). Whoever gave `--native` may not be the person at the Mac.
    ///
    /// The spec asks the warning to say two things: which kind of interference, and what the person should
    /// leave alone meanwhile. Both are asserted.
    static let nativeInterferenceWarning =
        "⚠️  Safari comes to the front for its file dialog, and the clipboard holds the file until it is chosen. Do not use Safari or copy anything until complete.\n"

    private static let jsSoftWarnBytes = 5 * 1_048_576   // 5 MB

    /// The path every step of the command uses: `~` expanded, then made absolute
    /// against the working directory (#395).
    ///
    /// The native path gives the file to the dialog as a file URL, which has to be absolute.
    /// Making the path absolute here keeps the check and the dialog on the same file.
    ///
    /// Only `.` and empty components are dropped. `..` is kept as given, because
    /// removing it as text would change the meaning of a path that goes through a
    /// symbolic link. The native path resolves it as the file system does (`NativeUploadFile`).
    ///
    /// A trailing `/` (or `/.`) is kept, so `notes.txt/` still fails the existence
    /// check as it did. When the argument is relative and the working directory is
    /// not an absolute path (empty when it cannot be read), the result is empty, so
    /// the command fails with "File not found" instead of looking at `/`.
    /// Components are split on the `/` byte, not on characters, so a combining
    /// mark after a `/` does not hide it. Only a leading `~` component goes through
    /// `expandingTildeInPath`, because that call also drops a trailing `/` and
    /// treats a `/` followed by a combining mark as part of a character.
    static func resolvedFilePath(_ filePath: String, workingDirectory: String) -> String {
        // An empty argument stays empty, so the existence check still fails on it
        // instead of finding the working directory.
        if filePath.isEmpty { return filePath }
        let slash = UInt8(ascii: "/")
        func components(_ s: String) -> [String] {
            Array(s.utf8).split(separator: slash, omittingEmptySubsequences: false)
                .map { String(decoding: $0, as: UTF8.self) }
        }
        var argument = components(filePath)
        var base: String? = nil
        if filePath.utf8.first == slash {
            base = ""
        } else if argument[0].hasPrefix("~") {
            let home = (argument[0] as NSString).expandingTildeInPath
            if home.utf8.first == slash {
                base = home
                argument.removeFirst()
            }
        }
        if base == nil {
            guard workingDirectory.utf8.first == slash else { return "" }
            base = workingDirectory
        }
        let all = components(base!) + argument
        let parts = all.filter { !$0.isEmpty && $0 != "." }
        let trailing = argument.count > 1 && (argument.last == "" || argument.last == ".")
        let path = "/" + parts.joined(separator: "/")
        return trailing && path != "/" ? path + "/" : path
    }

    /// Test seam: the working directory `resolvedPath` resolves against, in place of the process's (#395).
    @TaskLocal static var workingDirectoryOverride: String?

    private var resolvedPath: String {
        UploadCommand.resolvedFilePath(
            filePath,
            workingDirectory: UploadCommand.workingDirectoryOverride ?? FileManager.default.currentDirectoryPath)
    }

    func validate() throws {
        // Mirror runProcessWithTimeout's bounds so invalid CLI input surfaces
        // with a user-friendly ArgumentParser usage error before reaching the
        // library layer (#19 R2-F1').
        guard timeout.isFinite, timeout >= 0.001, timeout <= 86_400 else {
            throw ValidationError("--timeout must be a finite number between 0.001 and 86400 seconds, got \(timeout)")
        }

        // #26: --native / --allow-hid no longer rejects --url / --tab /
        // --document. The native-path resolver (SafariBridge.resolveNativeTarget)
        // maps those targeting flags to a concrete (window, tab) pair at
        // runtime and performs tab-switch + raise before the file dialog opens.
        // The previous #23 R5 reject was removed here; see proposal #26.

        guard !js || !(native || allowHid) else {
            throw ValidationError("--js puts the file in through JavaScript, and --native (or --allow-hid) uses Safari's file dialog: give one of them.")
        }

        // What the worker of the file dialog would refuse, before the clipboard is touched.
        guard !(native || allowHid) || (!selector.isEmpty && selector.utf8.count <= NativeUploadRequest.maximumSelectorBytes) else {
            throw ValidationError("--native needs the CSS selector or the @eN ref of the file field, of at most \(NativeUploadRequest.maximumSelectorBytes) bytes")
        }

        // #24: the JavaScript path ends at 10 MB. An explicit --js is refused
        // here, as a usage error; an upload without --js, --native and
        // --allow-hid takes the same path (#494) and is checked in run().
        if js {
            try checkJsSizeCap()
        }
        // #396: the native path clicks a field of the page itself, and a ref names an element of the page itself.
        if let frame {
            guard js, !native, !allowHid else { throw ValidationError("--frame works only with --js, and not with --native or --allow-hid") }
            guard !selector.isRef, !frame.isRef else { throw ValidationError("--frame takes CSS selectors; an @eN ref names an element of the page itself") }
            let blank = " \t\n\r\u{0C}".unicodeScalars // what CSS skips; any other character can be a name
            guard ![frame, selector].contains(where: { $0.unicodeScalars.allSatisfy(blank.contains) }) else {
                throw ValidationError("--frame and the file input need a CSS selector that is not empty")
            }
        }
    }

    /// Enforce the 10 MB hard cap on the JS DataTransfer path. Called
    /// from validate() for explicit `--js` and from run() for an upload
    /// that has no `--native` or `--allow-hid`. The note about a file above 5 MB is not written here but when
    /// the file was read (#465).
    internal func checkJsSizeCap() throws {
        let expandedPath = resolvedPath
        // Missing file is a separate error thrown in run(); don't double-error.
        // The size of the file that is read, not of a symbolic link to it (#396). `stat` takes the path as the read
        // does: a file's name with a slash after it names nothing.
        var info = stat()
        guard stat(expandedPath, &info) == 0 else { return }
        _ = try jsSizeNotice(size: Int(info.st_size))
    }

    /// What there is to say about the size of the file on the JS path; fails above the cap.
    func jsSizeNotice(size: Int) throws -> String? {
        if size > UploadCommand.jsHardCapBytes {
            let sizeMB = Double(size) / 1_048_576
            if frame != nil {
                throw ValidationError("""
                    --js mode is capped at 10 MB (file is \(String(format: "%.1f", sizeMB)) MB). \
                    --native cannot reach a field inside a frame, so choose this file by hand in the page.
                    """)
            }
            throw ValidationError("""
                Without --native an upload is capped at 10 MB (file is \(String(format: "%.1f", sizeMB)) MB).
                Reason: it uses JavaScript DataTransfer + base64 chunking which is fundamentally \
                memory-heavy and does not mimic human upload behavior. Previous attempts with large \
                files crashed Safari even on machines with 128 GB RAM (see #24).

                For a larger file run the same command again with --native\(js ? " in the place of --js" : ""), which takes the same \
                targeting flags. --native needs the Accessibility permission. It brings Safari to the front and uses the
                clipboard until the file is chosen, so an agent should ask the person first.
                """)
        }
        guard size > UploadCommand.jsSoftWarnBytes else { return nil }
        return "⚠️  File is \(String(format: "%.1f", Double(size) / 1_048_576)) MB — an upload through JavaScript is slow above 5 MB.\n"
    }

    /// #494: the file goes in through JavaScript, whatever permissions there are. The file dialog brings Safari to the
    /// front and uses the clipboard, so it opens only for `--native` or `--allow-hid`.
    func run() async throws {
        let expandedPath = resolvedPath
        guard FileManager.default.fileExists(atPath: expandedPath) else {
            // The path that was looked at: a relative one counts from the folder of this process. Empty when that is not known.
            throw SafariBrowserError.fileNotFound(expandedPath.isEmpty ? filePath : expandedPath)
        }
        guard !native, !allowHid else {
            return try await runNativeWithResolver(expandedPath: expandedPath)
        }
        // With `--js` the size was checked before the run.
        if !js { try checkJsSizeCap() }
        // #51: scope to --profile via a concrete target; #231: and honour --first-match, once, instead of once per chunk.
        // #354: --window N becomes the window's id once, as the native paths do in `nativeUploadPlan` (#353).
        let scoped = try await target.pinWindowAtStart(for: .changes).resolveFirstMatchOnce()
        try await uploadViaJSDataTransfer(selector: selector, path: expandedPath, target: scoped, firstMatch: target.firstMatch, warnWriter: TargetOptions.stderrWarnWriter)
    }

    /// What a native upload is about to do once its target is resolved and, when needed, switched to.
    struct NativeUploadPlan {
        /// The window the file dialog is opened in. `windowID` is what its script holds on to.
        let window: SafariBridge.ActingWindow
        let windowID: Int
        /// The document the read that checks the target addresses. For a named tab it is that tab
        /// only while it is still its window's current tab (`SafariBridge.clickTarget`).
        let jsTarget: SafariBridge.TargetDocument
        /// The checks that read makes in its own script when `jsTarget` is a named tab of a
        /// window known by its id (`SafariBridge.AnchoredStepChecks`); `nil` otherwise.
        let stepChecks: SafariBridge.AnchoredStepChecks?
        /// The target a miss is worded for.
        let missTarget: SafariBridge.TargetDocument
        let profile: String?
        /// The tab that has to be its window's current tab when the dialog opens; `nil` when no tab was named.
        let tab: Int?
        /// What the page still has to satisfy just before the dialog opens; `nil` for a tab that was not found
        /// by its URL.
        let constraint: NativeUploadTargetConstraint?
    }

    /// Everything a native upload does before System Events is involved (#353): `--window N` becomes the
    /// window's id once (#354), the target is resolved, a tab the resolution named is checked and made current
    /// when it is not, and the read that checks the target exists runs. Every step after the resolution names
    /// the window by its id.
    ///
    /// This is the #26 path that lets `--url` / `--tab` / `--document` reach the native dialog. It is separate
    /// from the part that opens the dialog so a test can drive it against a fake Safari.
    ///
    /// `notice` receives the tab-switch addendum, before the switch. The preflight read comes before any
    /// warning, so a bad `--window 99` surfaces `documentNotFound` with the listing before the user is told
    /// that the clipboard is being used (#23).
    func nativeUploadPlan(
        expandedPath: String,
        notice: (String) -> Void = Self.warnOnStderr
    ) async throws -> NativeUploadPlan {
        let target = try await self.target.pinWindowAtStart(for: .changes)
        let profile = target.resolveProfile()
        try await SafariBridge.requireTabInFront(named: target.hasExplicitTarget || profile != nil)
        let named = target.resolve()
        let resolved = try await SafariBridge.resolveWindowLevelTarget(
            named: named, firstMatch: target.firstMatch, warnWriter: TargetOptions.stderrWarnWriter, profile: profile)
        let window = SafariBridge.actingWindow(for: resolved, named: named, profile: profile)
        let jsTarget = SafariBridge.clickTarget(for: resolved, named: named, profile: profile)
        // A pattern that is too long for the worker fails here, before a tab is switched.
        let constraint = try NativeUploadTargetConstraint.from(
            named, resolved: resolved, firstMatch: target.firstMatch)
        var stepChecks: SafariBridge.AnchoredStepChecks?
        if case .anchoredCurrentTab = jsTarget { stepChecks = SafariBridge.stepChecks(for: resolved, named: named, firstMatch: target.firstMatch) }

        // The dialog's script holds one window from its first statement to its last. Without an id there is
        // nothing to hold on to: a position names another window as soon as one is raised. A window or a page that is
        // not there says so first.
        guard let windowID = window.windowID ?? resolved.windowID, windowID > 0 else {
            _ = try await SafariBridge.getCurrentURL(target: jsTarget, stepChecks: stepChecks)
            throw SafariBrowserError.appleScriptFailed(
                "Safari did not say which window it is, so no file dialog was opened. Try again, or name the window with --window-id (see safari-browser documents).")
        }
        // Nothing was named: a window that is gone is worded by its id, without a list of everybody's tabs (#515).
        let missTarget: SafariBridge.TargetDocument = if case .frontWindow = jsTarget { .windowID(windowID) } else {
            SafariBridge.actedTarget(for: resolved, named: named, profile: profile)
        }

        // Tab switch is a passively interfering side effect transitively
        // authorized by --native / --allow-hid. The warning comes when the dialog is
        // about to open; this addendum says what extra interaction is about to happen.
        if resolved.tabIndexInWindow != nil {
            notice("ℹ️  Target tab will be brought to the front of its window before upload.\n")
        }
        try await SafariBridge.bringResolvedTabForward(resolved, named: named, firstMatch: target.firstMatch, profile: profile)

        // The read that checks the target exists. In a named tab it makes the three checks of such a step in
        // its own script (still there, still current, and the URL check of a tab found by its URL): a tab that
        // closed, lost its place to a neighbour or navigated since the tab script stops the upload here.
        _ = try await SafariBridge.translatingWindowLevelMarkers(
            target: missTarget, profile: profile, translateNotFound: Self.wordsTheMiss(of: jsTarget), stage: .afterTabSwitch
        ) {
            try await SafariBridge.getCurrentURL(target: jsTarget, stepChecks: stepChecks)
        }

        // The worker sends its JavaScript by itself, so the refusal of every other command that runs some is made here: a
        // dialog that is open already would keep the script waiting, with Safari in front, until the time is over (#360).
        try BlockingDialogGate.shared.throwIfBlocked(.id(windowID))

        return NativeUploadPlan(
            window: window, windowID: windowID, jsTarget: jsTarget, stepChecks: stepChecks, missTarget: missTarget,
            profile: profile, tab: resolved.anchorTabIndex, constraint: constraint)
    }

    /// Whether a page that is not there gets the listing of open tabs. The front window of a command that names nothing
    /// has an error of its own (#515).
    private static func wordsTheMiss(of page: SafariBridge.TargetDocument) -> Bool {
        if case .frontWindow = page { return false }
        return true
    }

    /// One native upload at a time: the turn is taken before anything is asked of Safari, so a second upload stops
    /// there, and it is kept until the clipboard has its contents back.
    @MainActor
    private func runNativeWithResolver(expandedPath: String) async throws {
        let file = try NativeUploadFile(path: expandedPath)
        let turn = try FileURLClipboard.reserve(Self.fileDialog.pasteboard())
        defer { turn.release() }
        try Self.fileDialog.allowed()
        try await runNativeUpload(nativeUploadPlan(expandedPath: expandedPath), file: file, turn: turn)
    }

    // MARK: - Native file dialog

    static let dialogAfterTimeout = """
        The time ran out while the file dialog was being used: the file dialog of Safari may be open.
        Before another try, look at Safari and close the dialog (press Esc), or finish it by hand: press Cmd+Shift+G in it
        and paste the file's full path (starting with /). Look at the page as well: it may have the file already.
        The dialog lists the folders above the file too, and one with very many entries can need more than the time that was
        given: use a longer --timeout, or a copy of the file in a place that has no such folder above it.

        """

    /// Open the dialog and choose the file, as one transaction of a worker process (`NativeUploadWorkerCommand`).
    ///
    /// The things that reach outside the process are parameters (the System Events probe, the worker, the
    /// clipboard, stderr), so a test runs this function, wiring included: the order of the warning, the
    /// clipboard and the dialog, and how a failed check is translated, are decided here (#353 verify r1, #101).
    @MainActor
    func runNativeUpload(
        _ plan: NativeUploadPlan,
        file: NativeUploadFile,
        turn: FileURLClipboard.Turn,
        ensureLive: @MainActor () async throws -> Void = { try await Self.fileDialog.prepare() },
        runRequest: @MainActor (NativeUploadRequest) async throws -> Void = { try await Self.fileDialog.run($0) },
        warn: (String) -> Void = Self.warnOnStderr
    ) async throws {
        // Whoever reads stderr can be gone (`exec` that was ended, `| head -1`). Then a line is lost (`StandardError`), and
        // neither the upload nor the clipboard.
        let onBrokenPipe = signal(SIGPIPE, SIG_IGN)
        defer { signal(SIGPIPE, onBrokenPipe) }
        // #20: probe System Events first. A silent hang inside the dialog's script is the worst failure
        // mode of this command, and System Events being down is by far the most common cause.
        try await ensureLive()
        // Before the clipboard changes and before the dialog opens: both are interference.
        warn(Self.nativeInterferenceWarning)
        let clipboard = try FileURLClipboard(fileURL: file.url, turn: turn)
        let failure: (any Error)?
        do {
            let request = NativeUploadRequest(
                selector: selector, path: file.url.path, fileSize: file.size,
                modificationTimeMilliseconds: file.modificationTimeMilliseconds,
                clipboardChangeCount: clipboard.ownedChangeCount,
                timeout: timeout, nonce: UUID().uuidString, windowID: plan.windowID, tabIndex: plan.tab,
                // The rest of the time is for the script to clean up after itself.
                deadlineUptime: ProcessInfo.processInfo.systemUptime + timeout - min(3.0, timeout / 2),
                targetConstraint: plan.constraint)
            // A check that fails with one of these markers is made before the dialog opens.
            try await SafariBridge.translatingWindowLevelMarkers(
                target: plan.missTarget, profile: plan.profile, stage: .afterTabSwitch
            ) {
                try await runRequest(request)
            }
            failure = nil
        } catch {
            failure = error
        }

        // The clipboard goes back whatever happened.
        do {
            if try clipboard.restore() == .preservedNewer {
                warn("ℹ️  The clipboard was changed during the upload; what is in it now was left alone.\n")
            }
        } catch {
            // What became of the upload is what matters: an error keeps its kind, and a file that arrived is no failure.
            warn("⚠️  The clipboard could not be put back: \(error.localizedDescription)\n")
        }
        guard let failure else { return }
        var ranOutOfTime = false
        switch failure {
        case SafariBrowserError.appleScriptFailed(let message) where message.hasSuffix(": execution error: SB_UPLOAD_INPUT_NOT_FOUND (-2700)"):
            throw SafariBrowserError.elementNotFound(selector)
        case SafariBrowserError.processTimedOut: ranOutOfTime = true
        // The worker saw by itself that its time was over.
        case SafariBrowserError.appleScriptFailed(let message): ranOutOfTime = SafariBridge.appleScriptErrorCode(in: message) == NativeUploadScript.deadlineOver
        default: break
        }
        guard ranOutOfTime else { throw failure }
        // What the dialog did is not known then, and the error stays the timeout (#518). It names the step and not the
        // program, which is this one. The field was clicked in there, and
        // that can have opened a dialog of the page as well: one that is seen gets a line of its own (#548).
        SafariBridge.nameDialogAfterNativeUpload(windowID: plan.windowID)
        warn(Self.dialogAfterTimeout)
        throw SafariBrowserError.processTimedOut(command: "native file upload", seconds: Int(timeout.rounded(.up)))
    }

    /// Test seam: what goes to System Events, to the worker and to the clipboard, not through the runner of
    /// the other scripts. Under XCTest nothing of it reaches the Mac unless the test says so (#544).
    struct FileDialog: Sendable {
        let prepare: @Sendable () async throws -> Void
        let run: @Sendable (NativeUploadRequest) async throws -> Void
        let pasteboard: @Sendable @MainActor () -> any UploadPasteboard
        /// Whether macOS lets this run control System Events, looked at before the page or its tab is touched (#400).
        var allowed: @Sendable () throws -> Void = {}

        static func standard(inATest: Bool) -> FileDialog {
            guard inATest else {
                return FileDialog(prepare: { try await SafariBridge.ensureSystemEventsLive() }, run: { try await NativeUploadRunner.run($0) }, pasteboard: { NSPasteboard.general }, allowed: {
                    try AccessibilityTrust.requireFilePanels(hint: " `upload` without --native does without that dialog, for files up to 10 MB.")
                    try OwnGrant.checkSystemEvents()
                })
            }
            return FileDialog(prepare: {}, run: { _ in throw SafariBridge.FileDialogInATest() },
                              pasteboard: { DisabledBoard() })
        }

        // A test that never installed a dialog must not even contact the pasteboard
        // server. In particular, a background process can get a nil name from it.
        @MainActor private final class DisabledBoard: UploadPasteboard {
            let name = NSPasteboard.Name("safari-browser-test-\(ProcessInfo.processInfo.processIdentifier)")
            let changeCount = 0
            var types: [NSPasteboard.PasteboardType]? { [] }
            var pasteboardItems: [NSPasteboardItem]? { [] }
            func clearContents() -> Int { 0 }
            func writeObjects(_ objects: [any NSPasteboardWriting]) -> Bool { false }
        }
    }
    @TaskLocal static var fileDialog = FileDialog.standard(inATest: NSClassFromString("XCTestCase") != nil)

    static let warnOnStderr: @Sendable (String) -> Void = { StandardError.say($0) }

    // MARK: - JS DataTransfer (--js flag)

    /// Upload via JS base64 chunking + DataTransfer injection. Bounded by
    /// a 10 MB hard cap (`validate()`) because the base64 + JS roundtrip
    /// path is fundamentally memory-heavy and **not** a "mimic human"
    /// upload path — it's an accessibility-free fallback only.
    ///
    /// #24 fix: chunking uses `Array.push` + `Array.join` instead of
    /// `String +=`. V8's `string += string` is O(n²) cumulative — for
    /// a 131 MB file (175 MB base64) with 200 KB chunks, the old
    /// pattern allocated ~83 GB of transient garbage strings and
    /// crashed Safari even on machines with 128 GB RAM. Array push is
    /// O(1) amortized and the final join is a single allocation.
    ///
    /// `target` selects which Safari document the upload lands in;
    /// defaults to `.frontWindow` for backward compatibility (#23).
    private func uploadViaJSDataTransfer(
        selector: String,
        path: String,
        target: SafariBridge.TargetDocument = .frontWindow,
        firstMatch: Bool = false,
        warnWriter givenWriter: ((String) -> Void)? = nil
    ) async throws {
        // #233: each step looks a tab that left the pattern up again, and would name the same one each time.
        var said = Set<String>()
        let warnWriter = givenWriter.map { write in { (warning: String) in if said.insert(warning).inserted { write(warning) } } }
        // The file may have grown since its size was checked: never more than one byte past the limit is read.
        let fileData = try UploadFrame.readWhole(path, limit: UploadCommand.jsHardCapBytes)
        // About the file that was read: a link can have been pointed at another one since it was checked (#465).
        if let notice = try jsSizeNotice(size: fileData.count) { FileHandle.standardError.write(Data(notice.utf8)) }
        let base64 = fileData.base64EncodedString()
        let fileName = URL(fileURLWithPath: path).lastPathComponent
        let mimeType = guessMimeType(for: fileName)

        // Each script looks the target up, and the place it ran in is kept: the removal of what the upload left goes
        // there without a lookup, which could wait in a busy daemon for longer than this command does (#496).
        var place = target
        func run(_ script: String) async throws -> String {
            guard !DaemonRequestContext.isCleaningUp else {
                return try await SafariBridge.doJavaScript(script, target: SafariBridge.placeOnly(place), warnWriter: warnWriter)
            }
            var tab = target
            let answer = try await SafariBridge.doJavaScript(script, following: &tab, firstMatch: firstMatch, warnWriter: warnWriter)
            place = tab
            return answer
        }

        // #396: a field inside a frame has a transfer of its own, bound to the document it started in.
        if let frame {
            let upload = UploadFrame(selector: selector, frame: frame, fileName: fileName, mimeType: mimeType)
            try await upload.upload(base64, evaluate: run)
            (warnWriter ?? TargetOptions.stderrWarnWriter)(
                UploadFrame.oneLine("Gave \(fileName) (\(fileData.count) bytes) to \(selector) in the frame \(frame). ")
                    + "Look at the page to see what it did with the file.\n")
            return
        }

        let buffer = UploadBuffer()

        do {
            // #24: Transfer base64 in 200KB chunks into an array (NOT String +=).
            // String += triggers V8 O(n²) string concatenation which allocated
            // ~83 GB of transient garbage strings for a 131 MB file and crashed
            // Safari even on 128 GB RAM. Adding to an array is O(1) amortized; final
            // join is a single contiguous allocation.
            let initialURL = try await run(buffer.start)
            guard !initialURL.isEmpty else {
                throw SafariBrowserError.appleScriptFailed("JS file injection failed: the page did not answer when the upload started")
            }
            let chunks = UploadChunks(base64)
            let totalChunks = chunks.count
            for (index, chunk) in chunks.enumerated() {
                let reply = try await run(buffer.put(chunk, at: index))
                let chunkCount = index + 1
                if chunkCount % 10 == 0 && reply != initialURL {
                    // The slot is gone with the page it was in. The address says which page is there now; when it is
                    // the same one, the page was loaded again, and there is no other address to name.
                    let gone = reply.hasPrefix(UploadBuffer.gone)
                    let currentURL = gone ? String(reply.dropFirst(UploadBuffer.gone.count)) : reply
                    throw SafariBrowserError.appleScriptFailed(
                        gone && (currentURL == initialURL || currentURL.isEmpty)
                            ? "JS file injection failed: \(UploadBuffer.goneReason)"
                            : Self.navigatedAwayMessage(initialURL: initialURL, currentURL: currentURL))
                }

                // Progress indicator for large files
                if totalChunks > 10 && chunkCount % 10 == 0 {
                    FileHandle.standardError.write(Data("  uploading: \(chunkCount)/\(totalChunks) chunks\n".utf8))
                }
            }

            // Inject file via DataTransfer — join chunks once, then decode + wrap.
            let jsResult = try await run("""
                (function(){
                    var s = \(buffer.ref);
                    // The slot, not the address: a page may change its own address and keep the document and the field.
                    if (!s) return '\(UploadBuffer.goneReason)';
                    // Each chunk must be the array's own: a page can have put text at an index of every array.
                    for (var c = 0; c < \(totalChunks); c++) {
                        if (!Object.prototype.hasOwnProperty.call(s.chunks, c)) return 'JS_FAILED:only part of the file reached the page, nothing was put in the field';
                    }
                    var el = \(selector.resolveRefJS);
                    if (!el) return 'NOT_FOUND';
                    try {
                        var full = s.chunks.join('');
                        s.chunks = [];
                        \(buffer.delete);
                        if (full.length !== \(base64.utf8.count)) return 'JS_FAILED:only part of the file reached the page, nothing was put in the field';
                        \(UploadChunks.decodeJS(realm: "window"))
                        var blob = new Blob([bytes], {type: '\(mimeType)'});
                        var file = new File([blob], '\(fileName.escapedForJS)', {type: '\(mimeType)'});
                        var dt = new DataTransfer();
                        dt.items.add(file);
                        el.files = dt.files;
                        el.dispatchEvent(new Event('change', {bubbles: true}));
                        return 'OK';
                    } catch(e) {
                        return 'JS_FAILED:' + e.message;
                    }
                })()
                """)

            if jsResult == "NOT_FOUND" {
                throw SafariBrowserError.elementNotFound(selector)
            }

            if jsResult != "OK" {
                throw SafariBrowserError.appleScriptFailed("JS file injection failed: \(TerminalText.visible(jsResult))")
            }
        } catch {
            // #454: a round trip that failed leaves the slot in the page. After a timeout the page is busy, and the
            // removal would wait for the same time again; a later call reclaims the slot then.
            guard ResultSlot.removalIsWorthTrying(after: error) else { throw error }
            _ = try? await DaemonRequestContext.cleaningUp { try await run(buffer.delete) }
            throw error
        }
    }

    /// Where one upload collects its chunks in the page (#454): a slot of its own, `window.__sbr_<name>`, so that
    /// two uploads on one page do not share it. An upload that was killed leaves its slot behind; like every slot it
    /// is removed by a later call that makes one, once it was not used for ten minutes (`ResultSlot`, #193).
    struct UploadBuffer {
        /// What a chunk answers when the slot is gone, with the address behind it for every tenth one. No address begins
        /// with it: the scheme of one is in small letters.
        static let gone = "GONE:"
        static let goneReason = "JS_FAILED:the data of this upload is not in the page, so nothing was put in the field; the page may have been reloaded or replaced, or the upload may have stood still for more than ten minutes"
        private static let address = "window.location.href.split('#')[0]"

        let ref = "window.\(ResultSlot.make().key)"
        /// Answers the address of the page, without the fragment.
        var start: String { "(\(ResultSlot.sweepExpression), \(ref) = { u: \(ResultSlot.stampExpression), chunks: [] }, \(Self.address))" }
        /// Each chunk goes to its own index, so one that is sent twice is not in the file twice and cannot stand in
        /// for one that is missing. Does nothing when the slot is gone; the next tenth chunk, or the last step, reports it.
        /// Every tenth chunk answers the address, so that it needs no script of its own.
        func put(_ chunk: String, at index: Int) -> String {
            let checkpoint = (index + 1) % 10 == 0 ? Self.address : "'OK'"
            let gone = (index + 1) % 10 == 0 ? "'\(Self.gone)' + \(Self.address)" : "'\(Self.gone)'"
            return "(function(){ var s = \(ref); if (!s) return \(gone); s.chunks[\(index)] = '\(chunk.escapedForJS)'; \(ResultSlot.touchStatement) return \(checkpoint); })()"
        }
        var delete: String { "delete \(ref)" }
    }

    /// #227: the two URLs are shown without their queries, so a page that only changed its query
    /// (or something else that is not shown) would print the same text twice. Say so, instead of
    /// leaving a message that reads as if nothing changed.
    static func navigatedAwayMessage(initialURL: String, currentURL: String) -> String {
        let was = URLText.redactURL(initialURL)
        let now = URLText.redactURL(currentURL)
        let unseen = was == now ? " — they differ in a part that is not shown here" : ""
        return "Page navigated away during upload (was: \(was), now: \(now)\(unseen)). Upload aborted."
    }

    private func guessMimeType(for filename: String) -> String {
        let ext = (filename as NSString).pathExtension.lowercased()
        switch ext {
        case "mp3": return "audio/mpeg"
        case "mp4": return "video/mp4"
        case "wav": return "audio/wav"
        case "pdf": return "application/pdf"
        case "jpg", "jpeg": return "image/jpeg"
        case "png": return "image/png"
        case "gif": return "image/gif"
        case "doc", "docx": return "application/msword"
        case "txt": return "text/plain"
        case "csv": return "text/csv"
        default: return "application/octet-stream"
        }
    }
}
