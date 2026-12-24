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

    @Flag(name: .long, help: "Use JS DataTransfer injection instead of native file dialog (no Accessibility permission needed, but slow for large files)")
    var js = false

    @Flag(name: .long, help: "Use native file dialog (default behavior, kept for backward compatibility)")
    var native = false

    @Flag(name: .long, help: "Allow keyboard/mouse simulation (kept for backward compatibility)")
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
            Default 60 accommodates the inner AppleScript's three 10-second maxWait loops \
            (dialog-open, Go-to-Folder-open, Go-to-Folder-close).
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

    /// The stderr warning emitted before the native path takes the keyboard.
    ///
    /// Extracted from the call site and pinned by a test (#104) because of what
    /// it is load-bearing for. The `non-interference` spec normally requires an
    /// explicit opt-in flag before any interference; `upload` is the one command
    /// allowed to substitute a macOS Accessibility grant for that flag, and the
    /// exception holds only while this warning is still emitted. Soften it or
    /// drop it and the exception becomes what the spec exists to forbid —
    /// interference the user was never told about.
    ///
    /// The spec asks the warning to say two things: which kind of interference,
    /// and that the user's input is unavailable meanwhile. Both are asserted.
    static let keyboardControlWarning =
        "⚠️  Controlling keyboard for file dialog (~1s). Do not type in Safari until complete.\n"

    /// Whether a run takes the native file-dialog path (keystrokes) or the JS
    /// DataTransfer path (no interference).
    ///
    /// The probe is a parameter rather than a `Bool` for two reasons. It keeps
    /// the routing testable without a TCC grant, and it makes the short-circuit
    /// *observable*: an explicit flag decides on its own, so the permission API
    /// is never consulted in that case. Passing a pre-computed `Bool` would have
    /// hidden an eager probe behind an identical truth table.
    ///
    /// Note the direction, which surprises people: holding the grant moves you
    /// *onto* the interfering path, not off it. A caller without it gets the JS
    /// path — which is the only reason the spec's `upload` exemption is
    /// defensible, and the reason it stops being defensible above the 10 MB cap.
    static func resolveNativeRouting(
        native: Bool, allowHid: Bool, accessibilityProbe: () -> Bool
    ) -> Bool {
        if native || allowHid { return true }
        return accessibilityProbe()
    }
    private static let jsSoftWarnBytes = 5 * 1_048_576   // 5 MB

    /// The path every step of the command uses: `~` expanded, then made absolute
    /// against the working directory (#395).
    ///
    /// The native path pastes this value into the file dialog's Go to Folder panel,
    /// which resolves a relative path against the folder the dialog shows, not
    /// against the working directory the existence check used. Making it absolute
    /// here keeps the check and the dialog on the same folder.
    ///
    /// Only `.` and empty components are dropped. `..` is kept as given, because
    /// removing it as text would change the meaning of a path that goes through a
    /// symbolic link; how the Go to Folder panel reads a `..` after a symbolic link
    /// written in the argument (`link/../b.txt`) has not been measured.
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
        // runtime and performs tab-switch + raise before keystroke dispatch.
        // The previous #23 R5 reject was removed here; see proposal #26.

        // #24: hard cap --js at 10 MB. The cap fires for explicit --js
        // (where the user has definitely chosen the JS path) and for the
        // fallback JS path in run() when Accessibility permission is
        // absent. Smart-default routing with targeting flags can no
        // longer be assumed to force JS at validate time — under #26,
        // smart default with targeting routes through native when AX is
        // available. The runtime fallback check in run() handles the
        // no-AX-perm case; see checkJsSizeCapIfNeeded().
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
    /// from validate() for explicit `--js` and from run() when falling
    /// back to JS without Accessibility permission.
    internal func checkJsSizeCap() throws {
        let expandedPath = resolvedPath
        // Missing file is a separate error thrown in run(); don't double-error.
        // The size of the file that is read, not of a symbolic link to it (#396). `stat` takes the path as the read
        // does: a file's name with a slash after it names nothing.
        var info = stat()
        guard stat(expandedPath, &info) == 0 else { return }
        if let notice = try jsSizeNotice(size: Int(info.st_size)) { FileHandle.standardError.write(Data(notice.utf8)) }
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
                --js mode is capped at 10 MB (file is \(String(format: "%.1f", sizeMB)) MB).
                Reason: --js uses JavaScript DataTransfer + base64 chunking which is fundamentally \
                memory-heavy and does not mimic human upload behavior. Previous attempts with large \
                files crashed Safari even on machines with 128 GB RAM (see #24).

                For larger files use --native (which now accepts --url / --tab / --document via the \
                native-path resolver, #26):
                  safari-browser upload --native "\(selector)" "\(filePath)" --url <pattern>

                --native requires Accessibility permission but is the canonical large-file path
                (mimics human "choose file" dialog exactly). Small files (<10 MB) can still use --js.
                """)
        }
        guard size > UploadCommand.jsSoftWarnBytes else { return nil }
        // `--native` cannot reach a field inside a frame, so it is no advice there (#396).
        return "⚠️  File is \(String(format: "%.1f", Double(size) / 1_048_576)) MB — --js is slow for files >5 MB.\(frame != nil ? "" : " Consider --native.")\n"
    }

    func run() async throws {
        try await run(accessibilityProbe: SafariBridge.isAccessibilityPermitted)
    }

    /// `accessibilityProbe` is a seam: without permission and without `--native` the command
    /// falls back to the JS path, which a test cannot otherwise reach (#231).
    func run(accessibilityProbe: () -> Bool) async throws {
        let expandedPath = resolvedPath
        guard FileManager.default.fileExists(atPath: expandedPath) else {
            throw SafariBrowserError.fileNotFound(filePath)
        }

        // --js explicitly selects JS DataTransfer path. Size cap already
        // enforced at validate() time.
        if js {
            // #51: scope to --profile via a concrete target (10 MB JS path); #231: and honour
            // --first-match, once, instead of once per chunk.
            // #354: the JavaScript path resolves --window N to the window's id once; the native paths are #353.
            let scoped = try await target.pinWindowAtStart().resolveFirstMatchOnce()
            try await uploadViaJSDataTransfer(selector: selector, path: expandedPath, target: scoped, firstMatch: target.firstMatch, warnWriter: TargetOptions.stderrWarnWriter)
            return
        }

        // Decide whether to go native. Conditions:
        //   - Explicit --native / --allow-hid (user chose)
        //   - OR Accessibility permission is granted (smart default)
        // In both cases, #26 routes through the resolver so --url /
        // --tab / --document all land on a concrete (window, tab) pair
        // before keystroke dispatch.
        let wantNative = UploadCommand.resolveNativeRouting(
            native: native,
            allowHid: allowHid,
            accessibilityProbe: accessibilityProbe)
        if wantNative {
            try await runNativeWithResolver(expandedPath: expandedPath)
            return
        }

        // No AX permission and no explicit --native → fall back to JS
        // with an informational stderr note. The size cap must be
        // enforced here because the validate-time check only fires for
        // explicit --js (we don't know at validate time which path the
        // runtime will pick).
        try checkJsSizeCap()
        FileHandle.standardError.write(Data("""
            ℹ️  Using JS DataTransfer (slower for large files).
                Grant Accessibility permission in System Settings → Privacy & Security → Accessibility
                to enable fast native file dialog upload.\n
            """.utf8))
        // #354: as for --js above.
        let scoped = try await target.pinWindowAtStart().resolveFirstMatchOnce()
        try await uploadViaJSDataTransfer(selector: selector, path: expandedPath, target: scoped, firstMatch: target.firstMatch, warnWriter: TargetOptions.stderrWarnWriter)
    }

    /// Resolve the target to a (windowIndex, tabIndexInWindow) pair via
    /// `SafariBridge.resolveNativeTarget`, perform the tab switch if
    /// needed, then dispatch the native file-dialog keystroke path to
    /// the resolved window.
    ///
    /// This is the #26 replacement for the old "native only accepts
    /// --window" path. `--url` / `--tab` / `--document` flags all flow
    /// through the resolver, eliminating the shell `documents | grep`
    /// workaround and restoring AI-agent autonomy in multi-window
    /// Safari sessions.
    private func runNativeWithResolver(expandedPath: String) async throws {
        try await SafariBridge.requireTabInFront(named: target.hasExplicitTarget || target.resolveProfile() != nil)
        let scoped = try await target.resolveProfileScoped()
        let resolved = try await SafariBridge.resolveNativeTarget(from: scoped, firstMatch: target.firstMatch, warnWriter: TargetOptions.stderrWarnWriter)

        // Tab switch is a passively interfering side effect transitively
        // authorized by --native / --allow-hid. The stderr warning in
        // uploadViaNativeDialog covers keyboard control; here we add a
        // tab-switch addendum when applicable so the user knows what
        // extra interaction is about to happen.
        if resolved.tabIndexInWindow != nil {
            FileHandle.standardError.write(Data(
                "ℹ️  Target tab will be brought to the front of its window before upload.\n".utf8
            ))
        }
        try await SafariBridge.performTabSwitchIfNeeded(
            window: resolved.windowIndex,
            tab: resolved.tabIndexInWindow
        )

        try await uploadViaNativeDialog(
            selector: selector,
            path: expandedPath,
            timeout: timeout,
            window: resolved.windowIndex
        )
    }

    /// Says what to do about a file dialog that a failed step can have left open. `when` begins the line for a timeout.
    private static func withDialogGuidance<T>(_ when: String, warn: (String) -> Void, _ step: () async throws -> T) async throws -> T {
        do {
            return try await step()
        } catch let error as DaemonClient.Error where error.isTimeout {
            warn(when + dialogAfterTimeout)
            throw error
        } catch let error as SafariBrowserError {
            // #518: the error of a timeout holds no script, so nothing of it matches below. What the dialog did is not
            // known then, and the error stays the timeout.
            if case .processTimedOut = error { warn(when + dialogAfterTimeout) }
            // #67: the native file dialog can enter a stale state after a
            // prior aborted attempt (focus race / expired user gesture) where
            // it's visible but no longer accepts keystrokes — the Cmd+Shift+G
            // "Go to Folder" panel never appears, and bare retries loop. Rewrap
            // that opaque AppleScript timeout with actionable recovery guidance.
            if let guidance = Self.staleDialogGuidance(forErrorText: "\(error)") {
                throw SafariBrowserError.appleScriptFailed("\(error)\n\n\(guidance)")
            }
            throw error
        }
    }

    static let dialogAfterTimeout = """
         the file dialog of Safari may be open.
        Before another try, look at Safari and close the dialog (press Esc), or finish it by hand: press Cmd+Shift+G in it
        and paste the file's full path (starting with /).

        """

    /// #67: detect the stale-file-dialog signature (the native dialog is
    /// visible but rejecting keystrokes, typically after a prior aborted
    /// attempt) and return actionable recovery guidance. Returns nil for
    /// unrelated errors so they propagate unchanged. Pure — unit-tested.
    static func staleDialogGuidance(forErrorText text: String) -> String? {
        let signatures = [
            "Go to Folder panel did not appear",
            "File dialog did not appear",
            "Go to Folder did not close",
        ]
        guard signatures.contains(where: { text.contains($0) }) else { return nil }
        return """
        The native file dialog opened but stopped accepting keystrokes — most likely a prior
        aborted attempt left it in a non-interactive state (focus race / expired user gesture, #67).
        Recover by either:
          • Dismiss any open file dialog (press Esc), then retry from a clean state.
          • Complete it manually: drag-and-drop the file into the upload area, OR switch to an
            English input source, press Cmd+Shift+G, and paste the file's full path (starting with /).
        Note: --js (DataTransfer) is capped at 10 MB (#24), so it is not a fallback for large files.
        """
    }

    // MARK: - Native file dialog

    /// Click file input to open dialog, then navigate via a single combined osascript.
    /// Merges activate + wait + keystroke navigation into one osascript invocation
    /// to prevent focus-stealing race conditions between separate calls (fixes #15).
    ///
    /// `window` selects which Safari window the keystrokes target. `nil`
    /// preserves the legacy front-window behavior; an explicit index
    /// raises `window N` to the front before activating Safari (#23).
    private func uploadViaNativeDialog(selector: String, path: String, timeout: Double, window: Int? = nil) async throws {
        // #23 verify R1: preflight the window so a bad `--window 99`
        // surfaces `documentNotFound` with the available-docs listing
        // before we touch System Events. The subsequent doJavaScript call
        // on `.windowIndex(window)` would already error, but we want the
        // error BEFORE we warn the user about keyboard takeover below.
        if let window {
            _ = try await SafariBridge.getCurrentURL(target: .windowIndex(window))
        }

        // #20: probe System Events before sending any keystrokes. A silent hang
        // inside the combined osascript is the single worst failure mode of this
        // command, and System Events being down is by far the most common cause.
        try await SafariBridge.ensureSystemEventsLive()

        // Everything below is the injectable interpreter, wired to its real
        // implementations. The wiring is the only part a test cannot reach.
        try await UploadCommand.runNativeUploadEffects(
            UploadCommand.nativeUploadEffects(selector: selector, path: path, window: window),
            // `.forWindow` enforces `--window N` → `.windowIndex(N)`, never
            // `.documentIndex(N)` (#23 verify R1→R2).
            jsTarget: SafariBridge.TargetDocument.forWindow(window),
            warn: { FileHandle.standardError.write(Data($0.utf8)) },
            runJS: { js, target in try await SafariBridge.doJavaScript(js, target: target) },
            // Subprocess-level timeout (#19) bounds the whole invocation in case
            // System Events or Safari's Apple Event dispatcher is blocked and
            // the inner `maxWait to 10` loops never progress.
            runScript: { script in
                try await SafariBridge.runFileDialogScript(script, timeout: timeout)
            })
    }

    /// Executes the native path's effects in order.
    ///
    /// #104 round 2. The previous cut described the sequence as data and tested
    /// the description — which could not see the interpreter drifting away from
    /// it. An interpreter that skipped the warning, ran it after the chooser, or
    /// ignored the plan entirely would have left every test green. Injecting the
    /// three side effects lets a test run *this* function and watch what it
    /// actually does.
    ///
    /// What remains beyond reach is the wiring in `uploadViaNativeDialog` that
    /// binds `warn` to stderr and the runners to `SafariBridge` — three closure
    /// literals with no branching.
    static func runNativeUploadEffects(
        _ effects: [NativeUploadEffect],
        jsTarget: SafariBridge.TargetDocument,
        warn: (String) -> Void,
        runJS: (String, SafariBridge.TargetDocument) async throws -> String,
        runScript: (String) async throws -> Void
    ) async throws {
        for effect in effects {
            switch effect {
            case .warnOnStderr(let text):
                warn(text)

            case .openDialogByClickingFileInput(let sel, let js):
                // The click can have been carried out, although its answer did not come.
                let answer = try await withDialogGuidance("Safari did not answer in time when the file field was clicked:", warn: warn) {
                    try await runJS(js, jsTarget)
                }
                if answer == "NOT_FOUND" {
                    throw SafariBrowserError.elementNotFound(sel)
                }

            case .runCombinedScript(let script):
                try await withDialogGuidance("The time ran out while the file dialog was being used:", warn: warn) { try await runScript(script) }
            }
        }
    }

    /// What the native path does, in order, as data.
    ///
    /// #104. The spec's `upload` exemption rests on the user being warned
    /// *before* the interference starts — and interference here begins when the
    /// file chooser opens, not when the first keystroke lands. A test that only
    /// asserts on the warning's wording cannot see whether it is emitted at all,
    /// or when. Describing the sequence as a value puts both under test and
    /// leaves only a mechanical interpreter above.
    enum NativeUploadEffect: Equatable {
        /// Text that MUST go to stderr — never stdout — before anything below.
        case warnOnStderr(String)
        /// Opening the chooser. Interference in its own right, per the spec's
        /// "Display system dialogs, file choosers, or modal windows".
        case openDialogByClickingFileInput(selector: String, js: String)
        /// The one combined osascript. Must stay one (#15).
        case runCombinedScript(String)
    }

    static func nativeUploadEffects(
        selector: String, path: String, window: Int?
    ) -> [NativeUploadEffect] {
        [
            .warnOnStderr(keyboardControlWarning),
            .openDialogByClickingFileInput(
                selector: selector,
                js: "(function(){ var el = \(selector.resolveRefJS); "
                    + "if (!el) return 'NOT_FOUND'; el.click(); return 'OK'; })()"),
            .runCombinedScript(nativeDialogScript(path: path, window: window)),
        ]
    }

    /// The single combined script the native path runs. Pure, so both its
    /// atomicity and its use of the shared navigation fragment are testable
    /// without a Safari or a file dialog (#105).
    ///
    /// `window` raises that window first: keystrokes only ever reach the front
    /// window, so an explicit target has to be brought forward before the
    /// activate (#23).
    static func nativeDialogScript(path: String, window: Int?) -> String {
        let raisePrelude = window.map { idx in
            "tell application \"Safari\" to set index of window \(idx) to 1\n"
        } ?? ""

        return """
            \(raisePrelude)tell application "Safari" to activate
            tell application "System Events"
                tell process "Safari"
                    -- Verify Safari is frontmost before sending any keystrokes
                    if not frontmost then
                        error "Safari lost focus after activate — aborting to avoid sending keystrokes to wrong application"
                    end if

                    -- Wait for file dialog sheet to appear
                    set maxWait to 10
                    set waited to 0
                    repeat until exists sheet 1 of front window
                        delay 0.3
                        set waited to waited + 0.3
                        if waited >= maxWait then
                            error "File dialog did not appear within " & maxWait & " seconds"
                        end if
                    end repeat

            \(SafariBridge.fileDialogNavigationScript(path: path))
                end tell
            end tell
            """
    }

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
        let base64 = fileData.base64EncodedString()
        let fileName = URL(fileURLWithPath: path).lastPathComponent
        let mimeType = guessMimeType(for: fileName)

        // #396: a field inside a frame has a transfer of its own, bound to the document it started in.
        if let frame {
            let upload = UploadFrame(selector: selector, frame: frame, fileName: fileName, mimeType: mimeType)
            try await upload.upload(base64) {
                try await SafariBridge.doJavaScript($0, target: target, firstMatch: firstMatch, warnWriter: warnWriter)
            }
            (warnWriter ?? TargetOptions.stderrWarnWriter)(
                UploadFrame.oneLine("Gave \(fileName) (\(fileData.count) bytes) to \(selector) in the frame \(frame). ")
                    + "Look at the page to see what it did with the file.\n")
            return
        }

        let buffer = UploadBuffer()
        // Record initial URL (strip fragment) to detect page navigation during chunking
        let initialURL = try await SafariBridge.doJavaScript(
            "window.location.href.split('#')[0]",
            target: target, firstMatch: firstMatch, warnWriter: warnWriter
        )

        do {
            // #24: Transfer base64 in 200KB chunks into an array (NOT String +=).
            // String += triggers V8 O(n²) string concatenation which allocated
            // ~83 GB of transient garbage strings for a 131 MB file and crashed
            // Safari even on 128 GB RAM. Adding to an array is O(1) amortized; final
            // join is a single contiguous allocation.
            guard try await SafariBridge.doJavaScript(buffer.start, target: target, firstMatch: firstMatch, warnWriter: warnWriter) == "OK" else {
                throw SafariBrowserError.appleScriptFailed("JS file injection failed: the page did not answer when the upload started")
            }
            let chunkSize = 200_000
            var offset = base64.startIndex
            var chunkCount = 0
            let totalChunks = (base64.count + chunkSize - 1) / chunkSize
            while offset < base64.endIndex {
                let end = base64.index(offset, offsetBy: chunkSize, limitedBy: base64.endIndex) ?? base64.endIndex
                let chunk = String(base64[offset..<end])
                _ = try await SafariBridge.doJavaScript(buffer.put(chunk, at: chunkCount), target: target, firstMatch: firstMatch, warnWriter: warnWriter)
                offset = end
                chunkCount += 1

                // Check URL every 10 chunks (strip fragment for comparison)
                if chunkCount % 10 == 0 {
                    let currentURL = try await SafariBridge.doJavaScript(
                        "window.location.href.split('#')[0]",
                        target: target, firstMatch: firstMatch, warnWriter: warnWriter
                    )
                    if currentURL != initialURL {
                        throw SafariBrowserError.appleScriptFailed(
                            Self.navigatedAwayMessage(initialURL: initialURL, currentURL: currentURL)
                        )
                    }
                }

                // Progress indicator for large files
                if totalChunks > 10 && chunkCount % 10 == 0 {
                    FileHandle.standardError.write(Data("  uploading: \(chunkCount)/\(totalChunks) chunks\n".utf8))
                }
            }

            // Inject file via DataTransfer — join chunks once, then decode + wrap.
            let jsResult = try await SafariBridge.doJavaScript("""
                (function(){
                    var s = \(buffer.ref);
                    if (!s) return 'JS_FAILED:the data of this upload is not in the page, so nothing was put in the field; the page may have been reloaded or replaced, or the upload may have stood still for more than ten minutes';
                    // Each chunk must be the array's own: a page can have put text at an index of every array.
                    for (var c = 0; c < \(chunkCount); c++) {
                        if (!Object.prototype.hasOwnProperty.call(s.chunks, c)) return 'JS_FAILED:only part of the file reached the page, nothing was put in the field';
                    }
                    var el = \(selector.resolveRefJS);
                    if (!el) return 'NOT_FOUND';
                    try {
                        var full = s.chunks.join('');
                        s.chunks = [];
                        \(buffer.delete);
                        if (full.length !== \(base64.utf8.count)) return 'JS_FAILED:only part of the file reached the page, nothing was put in the field';
                        var bin = atob(full);
                        full = null;
                        var bytes = new Uint8Array(bin.length);
                        for (var i = 0; i < bin.length; i++) bytes[i] = bin.charCodeAt(i);
                        bin = null;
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
                """, target: target, firstMatch: firstMatch, warnWriter: warnWriter)

            if jsResult == "NOT_FOUND" {
                throw SafariBrowserError.elementNotFound(selector)
            }

            if jsResult != "OK" {
                throw SafariBrowserError.appleScriptFailed("JS file injection failed: \(jsResult)")
            }
        } catch {
            // #454: a round trip that failed leaves the slot in the page. After a timeout the page is busy, and the
            // removal would wait for the same time again; a later call reclaims the slot then.
            guard ResultSlot.removalIsWorthTrying(after: error) else { throw error }
            _ = try? await SafariBridge.doJavaScript(buffer.delete, target: target, firstMatch: firstMatch, warnWriter: warnWriter)
            throw error
        }
    }

    /// Where one upload collects its chunks in the page (#454): a slot of its own, `window.__sbr_<name>`, so that
    /// two uploads on one page do not share it. An upload that was killed leaves its slot behind; like every slot it
    /// is removed by a later call that makes one, once it was not used for ten minutes (`ResultSlot`, #193).
    struct UploadBuffer {
        let ref = "window.\(ResultSlot.make().key)"
        var start: String { "(\(ResultSlot.sweepExpression), \(ref) = { u: \(ResultSlot.stampExpression), chunks: [] }, 'OK')" }
        /// Each chunk goes to its own index, so one that is sent twice is not in the file twice and cannot stand in
        /// for one that is missing. Does nothing when the slot is gone; the last step then reports it.
        func put(_ chunk: String, at index: Int) -> String {
            "(function(){ var s = \(ref); if (!s) { return; } s.chunks[\(index)] = '\(chunk.escapedForJS)'; \(ResultSlot.touchStatement) })()"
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
