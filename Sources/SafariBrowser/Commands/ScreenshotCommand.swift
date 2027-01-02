import ApplicationServices
import ArgumentParser
import CoreGraphics
import Foundation

struct ScreenshotCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "screenshot",
        abstract: "Take a screenshot of the Safari window"
    )

    @Argument(help: "Output file path (default: screenshot.png)")
    var path: String = "screenshot.png"

    @Flag(name: .long, help: "Capture full scrollable page")
    var full = false

    /// #29: crop Safari chrome (URL bar, tab bar, toolbar) so the
    /// output PNG contains only the web content area. Requires
    /// Accessibility permission — see `SafariBrowserError
    /// .accessibilityRequired` for why JavaScript fallback is
    /// intentionally rejected.
    @Flag(name: .long, help: "Crop Safari chrome, keep only web content area (requires Accessibility)")
    var contentOnly = false

    /// #30: crop to the bounding rectangle of a DOM element matched by
    /// CSS selector. Uses `querySelectorAll` + `getBoundingClientRect`;
    /// light DOM only (Shadow DOM / iframe content is out of scope).
    /// Requires Accessibility permission for the AXWebArea origin
    /// lookup. Multi-match is fail-closed by default — see
    /// `--element-index` for deterministic disambiguation.
    @Option(name: .long, help: "CSS selector for element-scoped crop (requires Accessibility)")
    var element: String?

    /// #30: 1-indexed disambiguator for multi-match `--element`.
    /// Requires `--element`. Picks the Nth match in document order
    /// (the order returned by `querySelectorAll`).
    @Option(name: .customLong("element-index"), help: "1-indexed match picker for --element (disambiguates multi-match)")
    var elementIndex: Int?

    func validate() throws {
        // #30: --element-index requires --element (can't pick Nth of
        // nothing) and must be positive (document order is 1-indexed).
        if elementIndex != nil && element == nil {
            throw ValidationError("--element-index requires --element")
        }
        if let idx = elementIndex, idx < 1 {
            throw ValidationError("--element-index must be >= 1 (got \(idx))")
        }
    }

    /// #26: screenshot now accepts the full TargetOptions (`--url`,
    /// `--tab`, `--document`, `--window`). The native-path resolver
    /// maps each targeting flag to a window index. Unlike upload / pdf
    /// / close, screenshot **does NOT** tab-switch — per the #26
    /// non-interference spec, screenshot observes without interfering.
    /// A target that is a background tab is refused: a capture shows the tab in front, not that one.
    @OptionGroup var target: TargetOptions

    /// #75: `SAFARI_BROWSER_SKIP_SR_PREFLIGHT=1` skips the Screen Recording
    /// preflight. Diagnostic escape hatch for a preflight that misreports —
    /// not a way to run without permission, since the capture itself still
    /// fails, only with a hedged message instead of a precise one.
    static var screenRecordingPreflightDisabled: Bool {
        isTruthyEnvFlag(ProcessInfo.processInfo.environment["SAFARI_BROWSER_SKIP_SR_PREFLIGHT"])
    }

    /// Pure parser so the accepted spellings are testable without mutating the
    /// process environment. Accepts the shapes people actually type; anything
    /// else — including the empty string a bare `export VAR=` leaves behind —
    /// reads as off, because an accidentally-cleared variable must not silently
    /// disable a safety check.
    static func isTruthyEnvFlag(_ raw: String?) -> Bool {
        guard let raw = raw?.trimmingCharacters(in: .whitespaces).lowercased(), !raw.isEmpty else {
            return false
        }
        return ["1", "true", "yes", "on"].contains(raw)
    }

    // A no-op scroll needs no settling period. Never infer readiness
    // from missing page APIs or a still loading / animated document.
    static let scrollForCapture = """
        (function(){
            try {
                if (window.scrollX === 0 && window.scrollY === 0 &&
                    document.readyState === 'complete' && document.fonts.status === 'loaded' &&
                    document.getAnimations().length === 0 &&
                    Array.prototype.every.call(document.images, function(i){ return i.complete; })) return 'ready';
            } catch (_) {}
            window.scrollTo(0,0);
            return 'wait';
        })()
        """

    static func unneededResize(_ rect: CGRect?, width: Int, height: Int, ready: Bool) -> Bool {
        ready && rect == CGRect(x: 0, y: 0, width: width, height: height)
    }

    /// The window a targeted screenshot captures, as its AppleScript reads name it.
    struct CaptureTarget {
        let window: SafariBridge.ActingWindow
        let missTarget: SafariBridge.TargetDocument
        let profile: String?
        /// The document the page steps of `--full` / `--element` run in (`SafariBridge.pageTarget`). It comes from the
        /// one resolution, so `--first-match` applies to them and warns once (#233).
        let pageTarget: SafariBridge.TargetDocument
        /// The checks each page step makes before it runs, when `pageTarget` names a tab
        /// (`SafariBridge.AnchoredStepChecks`); `nil` for a window target and by position.
        let pageChecks: SafariBridge.AnchoredStepChecks?
        /// What the resolution read of the window and the tab; the page steps of a window named by its position need it
        /// once the window that is captured is known (`settled(on:)`).
        var found: SafariBridge.ResolvedWindowTarget?

        /// The same capture with its page steps in the window that Accessibility found, whose number is Safari's id (#391).
        /// A position is looked up anew by every step, so a window raised in between would be measured and scrolled in the
        /// place of the one that is captured. A window for which Safari gives no id stays a position.
        func settled(on number: Int?) -> CaptureTarget {
            guard case .position = window, let number, let found, (found.windowID ?? 0) > 0 else { return self }
            let page: SafariBridge.TargetDocument = found.anchorTabIndex
                .map { .anchoredCurrentTab(windowID: number, tabInWindow: $0, profile: profile) } ?? .windowID(number)
            return CaptureTarget(window: window, missTarget: missTarget, profile: profile, pageTarget: page, pageChecks: pageChecks, found: found)
        }
    }

    /// Resolve an explicit target to the window to capture; `nil` when no targeting flag was given.
    ///
    /// Preserves the #23 legacy fallback: with no targeting flag and no Accessibility permission,
    /// `resolveWindowForCapture(window: nil)` takes the CG name-match path, which does not need AX. Only an
    /// explicit target is resolved here. Every targeting flag counts, `--profile` given alone included
    /// (#353 verify r2; this is safari-browser#233 item 2 for this command): a flag that names nothing, or
    /// several tabs, fails here, before anything is captured, and the window captured is the one it names.
    ///
    /// #26 verify P1-2: a target that is a background tab is refused. Screenshot captures the window's visible
    /// pixels, so it would silently produce the current (wrong) tab; switching tabs would break the
    /// non-interference contract.
    ///
    /// #353: the result names the window by the id the resolution read, so the bounds and title are read from
    /// that window and not from whatever sits in its position by then.
    ///
    /// The pin (`--window N` to the window's id, #354) is made here, after the checks in `run()` that contact no
    /// Safari. `--full` scrolls the page and resizes its window, so it counts as a command that changes one (#494).
    func resolveCaptureTarget() async throws -> CaptureTarget? {
        let target = try await self.target.pinWindowAtStart(for: full ? .changes : .reads)
        let profile = target.resolveProfile()
        guard target.hasExplicitTarget || !(profile ?? "").isEmpty else { return nil }
        let named = target.resolve()
        let resolved = try await SafariBridge.resolveWindowLevelTarget(
            named: named, firstMatch: target.firstMatch, warnWriter: TargetOptions.stderrWarnWriter, profile: profile)
        if resolved.tabIndexInWindow != nil {
            throw SafariBrowserError.backgroundTabNotCapturable(
                windowIndex: resolved.windowIndex,
                tabIndex: resolved.tabIndexInWindow ?? -1
            )
        }
        return CaptureTarget(
            window: SafariBridge.actingWindow(for: resolved, named: named, profile: profile),
            missTarget: SafariBridge.actedTarget(for: resolved, named: named, profile: profile),
            profile: profile,
            pageTarget: SafariBridge.pageTarget(for: resolved, named: named, profile: profile),
            pageChecks: resolved.anchorTabIndex == nil ? nil : SafariBridge.stepChecks(for: resolved, named: named, firstMatch: target.firstMatch),
            found: resolved)
    }

    /// The window that is captured, and what the page steps need. The only place that finds either: which window reaches
    /// the capture resolver is decided here, and nothing is captured before it returns. A test runs it with `resolve`
    /// standing in for Accessibility (#353 verify r1).
    func captureWindow(
        session: GUISession = .live, trusted: Bool = AccessibilityTrust.coversSafari(),
        resolve: ((SafariBridge.ActingWindow?) async throws -> (cgID: String, axWindow: AXUIElement?))? = nil
    ) async throws -> (capture: CaptureTarget?, cgID: String, axWindow: AXUIElement?) {
        // #29 / #30: --content-only and --element both hard-fail
        // without Accessibility. Check BEFORE the window is resolved
        // so useless AX resolution doesn't run. --element flag takes
        // precedence in the error message (most specific flag first).
        if element != nil && !trusted {
            throw SafariBrowserError.accessibilityRequired(flag: "--element")
        }
        if contentOnly && !trusted {
            throw SafariBrowserError.accessibilityRequired(flag: "--content-only")
        }

        let capture = try await resolveCaptureTarget()

        // #23 verify R7: resolve both CG ID AND AX element so --full mode
        // can do bounds operations on the SAME window we're about to
        // capture. This eliminates the R6 F42 cross-API mismatch where
        // CG ID came from AX but bounds resize went through AS `window N`
        // (could be a different window).
        let (cgID, axWindow) = try await SafariBridge.resolveWindowForCapture(
            window: capture?.window, missTarget: capture?.missTarget, profile: capture?.profile,
            session: session, trusted: trusted, resolve: resolve)
        return (capture?.settled(on: Int(cgID)), cgID, axWindow)
    }

    /// Runs one page step. A step in a named tab fails in one of two ways, told apart by the number the
    /// AppleScript error ends with, never by its text: the tab is no longer current, or no longer passes the
    /// URL check it was found by (9001), is an error that names the tab; the window is gone, or has no tab at
    /// that position (9003, -1728, -1719), is the document-not-found error the rest of the command gives for
    /// `capture`'s target.
    ///
    /// A step on a window target takes no profile (so that the windows are not enumerated to check it again),
    /// and its miss comes back worded without one. Under `--profile` that miss is worded again with the
    /// profile, as the command's other steps word it: one command, one wording for a window that closed.
    static func pageStep<T>(
        _ target: SafariBridge.TargetDocument, capture: CaptureTarget?, _ body: () async throws -> T
    ) async throws -> T {
        do {
            return try await body()
        } catch SafariBrowserError.appleScriptFailed(let message) {
            guard case .anchoredCurrentTab(let windowID, let tab, _) = target, !message.contains("JavaScript error:") else {
                throw SafariBrowserError.appleScriptFailed(message)
            }
            switch SafariBridge.appleScriptErrorCode(in: message) {
            case SafariBridge.WindowLevelMarker.targetChanged?:
                throw SafariBrowserError.anchoredTargetChanged(
                    target: "tab \(tab) of window id \(windowID) (the window's current tab when the screenshot started). The tab now at that position is not the window's current tab, or no longer passes the URL check; a tab closed or moved to its left also changes its position")
            case let code? where code == -1719 || code == -1728 || code == SafariBridge.WindowLevelMarker.tabGone:
                throw try await SafariBridge.notFoundError(
                    for: capture?.missTarget ?? target, profile: capture?.profile, windowLevel: true)
            default:
                throw SafariBrowserError.appleScriptFailed(message)
            }
        } catch SafariBrowserError.documentNotFound
            where capture.map({ SafariBridge.rewordsMissUnderProfile($0.missTarget, profile: $0.profile) }) == true {
            throw try await SafariBridge.notFoundError(
                for: capture?.missTarget ?? target, profile: capture?.profile, windowLevel: true)
        }
    }

    /// One JavaScript page step of `--full`: the size read, the scroll to the top. `run()` sends these through
    /// here, so the wrapper, the document and the checks are what a test runs.
    static func runPageJS(
        _ js: String, docTarget: SafariBridge.TargetDocument, capture: CaptureTarget?
    ) async throws -> String {
        try await pageStep(docTarget, capture: capture) {
            try await SafariBridge.doJavaScript(js, target: docTarget, stepChecks: capture?.pageChecks)
        }
    }

    /// The element-bounds read of `--element`: a page step like the others, in the document and with the
    /// checks of the capture. `applyElementCrop` reads through here, so this is what a test runs.
    static func readElementBounds(
        selector: String, elementIndex: Int?, docTarget: SafariBridge.TargetDocument, capture: CaptureTarget?
    ) async throws -> SafariBridge.ElementBoundsResult {
        try await pageStep(docTarget, capture: capture) {
            try await SafariBridge.getElementBoundsInViewport(
                selector: selector, target: docTarget, elementIndex: elementIndex, stepChecks: capture?.pageChecks)
        }
    }

    /// The last look before the picture is taken: a target that names a tab is captured only while that tab is the
    /// current one of its window, with the checks of the page steps. The capture shows whichever tab is current, and a
    /// tab can be switched after the resolution, or while `--full` waits for the page to be laid out. The look and the
    /// capture are separate, so a switch between them is not seen. A target that names a window has nothing to look at.
    static func checkBeforeCapture(_ capture: CaptureTarget?) async throws {
        guard let capture, case .anchoredCurrentTab = capture.pageTarget else { return }
        _ = try await pageStep(capture.pageTarget, capture: capture) {
            try await SafariBridge.getCurrentURL(target: capture.pageTarget, stepChecks: capture.pageChecks)
        }
    }

    /// Puts the page back where it was scrolled before a `--full` capture. A restore that fails does not fail the
    /// command; it is said on stderr, because the page is then left scrolled to the top (the checks of the step refused:
    /// the tab is no longer current, or is gone). `wasCaptured`: there is a picture that the line can speak of.
    static func restoreScroll(
        x: Int, y: Int, docTarget: SafariBridge.TargetDocument, capture: CaptureTarget?, wasCaptured: Bool,
        warn: (String) -> Void = { FileHandle.standardError.write(Data($0.utf8)) }
    ) async {
        do {
            _ = try await DaemonRequestContext.cleaningUp {
                try await runPageJS("window.scrollTo(\(x),\(y))", docTarget: docTarget, capture: capture)
            }
        } catch {
            warn("⚠️  The page's scroll position was not restored; the page may be left scrolled to the top."
                + (wasCaptured ? " If the tab stopped being its window's current tab, check that the capture shows the page you meant." : "") + "\n")
        }
    }

    func run() async throws {
        // Session state precedes both permission and target resolution: a
        // locked desktop can return AX placeholders that look like no window.
        try GUISession.live.requireAvailable()
        // #70: every screenshot path ends in /usr/sbin/screencapture, whose
        // pixel capture requires Screen Recording permission on the
        // CONTROLLING app. Preflight (read-only, never prompts — preserves
        // Non-Interference) so the failure is a named permission error with
        // guidance instead of screencapture's raw stderr surfacing as a
        // misleading "AppleScript error". DELIBERATE ordering: this runs
        // before target/AX validation because the permission is a universal
        // precondition of every screenshot path — in an unauthorized
        // environment the permission error outranks more specific
        // diagnostics (verify #70 round 2 reviewed and accepted this
        // precedence change).
        // #75: the preflight fails closed, so a false negative would make
        // screenshot unusable with no way around it. No such misreport has
        // been observed — this exists because the cost of the escape hatch is
        // one env var and the cost of being wrong without one is total. A
        // bypassed capture that genuinely lacks permission still fails, just
        // via the reactive `isScreenRecordingDenial` rewrap further down, so
        // skipping the preflight trades a precise error for a hedged one
        // rather than trading it for silence.
        if !ScreenshotCommand.screenRecordingPreflightDisabled {
            guard CGPreflightScreenCaptureAccess() else {
                throw SafariBrowserError.screenRecordingRequired(postPreflight: false, underlying: nil)
            }
        }

        let found = try await captureWindow()
        try await capture(windowID: found.cgID, axWindow: found.axWindow, capture: found.capture)
    }

    private func capture(windowID: String, axWindow: AXUIElement?, capture: CaptureTarget?) async throws {
        // Without a flag the capture is Safari's front window, and the page steps read and scroll that same window.
        let docTarget = capture?.pageTarget ?? .frontWindow
        // Default captures bypass the document resolver to preserve their CG
        // fallback. Probe the exact capture window after that resolution too.
        let probeKey: BlockingDialogGate.WindowKey
        if let id = Int(windowID), id > 0 { probeKey = .id(id) }
        else { probeKey = .front }
        BlockingDialogGate.shared.check(probeKey)

        if !full {
            // Simple path: capture whatever CG ID resolved. Always silent (-x).
            try await Self.checkBeforeCapture(capture)
            try await Self.runCapture(windowID: windowID, path: path)
            // Post-capture crop: --element takes precedence over
            // --content-only because element coords are already
            // viewport-relative (chrome-excluded). Combining both is
            // legal per design; --content-only becomes a no-op here.
            // axWindow is guaranteed non-nil — AX hard-fail at top
            // of run() enforces AX for both flags.
            if let element {
                guard let axWindow else {
                    throw SafariBrowserError.imageCroppingFailed(
                        reason: "internal: AX window handle missing despite --element hard-fail check passing"
                    )
                }
                try await applyElementCrop(
                    selector: element,
                    elementIndex: elementIndex,
                    axWindow: axWindow,
                    path: path,
                    docTarget: docTarget,
                    capture: capture
                )
            } else if contentOnly {
                guard let axWindow else {
                    throw SafariBrowserError.imageCroppingFailed(
                        reason: "internal: AX window handle missing despite --content-only hard-fail check passing"
                    )
                }
                try applyContentOnlyCrop(axWindow: axWindow, path: path)
            }
            return
        }

        // --full path: resize, capture, restore. R7 prefers AX bounds ops
        // when axWindow is available (AXIsProcessTrusted + targeted or
        // default-with-permission path). Falls back to AS bounds for the
        // legacy default path (no Accessibility + no --window).

        // Read page dimensions via JS (same window we're capturing).
        let dims = try await Self.runPageJS(
            "JSON.stringify({sw:document.documentElement.scrollWidth,sh:document.documentElement.scrollHeight,cw:document.documentElement.clientWidth,ch:document.documentElement.clientHeight,sx:window.scrollX,sy:window.scrollY})",
            docTarget: docTarget, capture: capture)

        var savedRect: CGRect? = nil
        var asBoundsRaw: String? = nil

        if let axWindow {
            savedRect = try SafariBridge.getAXWindowBounds(axWindow)
        } else {
            // Legacy default-no-AX path — AS `front window` is coherent here
            // because the nil case used `getFrontWindowID` which matches
            // whatever Safari's AS front window is.
            asBoundsRaw = try await SafariBridge.runShell("/usr/bin/osascript", ["-e", """
                tell application "Safari"
                    get bounds of front window
                end tell
                """])
        }

        // Parse dims JSON once.
        var targetW: Int? = nil
        var targetH: Int? = nil
        var scrollX: Int? = nil
        var scrollY: Int? = nil
        if let data = dims.data(using: .utf8),
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            if let sw = json["sw"] as? Int, let sh = json["sh"] as? Int {
                targetW = min(sw + 50, 3000)
                targetH = min(sh + 150, 10000)
            }
            scrollX = json["sx"] as? Int
            scrollY = json["sy"] as? Int
        }

        // #23 verify R7 F55: R8 wraps resize in a do-catch and tracks
        // the error separately. If resize throws, we still run the
        // restore block below (which may be a no-op if save also
        // failed). This avoids leaving the window half-resized when
        // the new strict `setAXWindowBounds` (R8 F54) throws on
        // fullscreen / minimized targets.
        var resizeError: Error?
        var changedBounds = false
        if let targetW, let targetH {
            do {
                let state = try await Self.runPageJS(Self.scrollForCapture, docTarget: docTarget, capture: capture)
                let ready = state == "ready" && scrollX == 0 && scrollY == 0
                if !ready { try await Task.sleep(nanoseconds: 300_000_000) }
                try Task.checkCancellation()
                var unchanged = false
                if let axWindow, Self.unneededResize(savedRect, width: targetW, height: targetH, ready: ready) {
                    // A move since the initial measurement invalidates the no-op decision.
                    unchanged = (try? SafariBridge.getAXWindowBounds(axWindow)) == savedRect
                }
                if !unchanged {
                    // Set this before the first mutation: a resize can fail halfway.
                    changedBounds = true
                    if let axWindow {
                        try SafariBridge.setAXWindowBounds(axWindow, x: 0, y: 0, width: Double(targetW), height: Double(targetH))
                    } else {
                        try await SafariBridge.runShell("/usr/bin/osascript", ["-e", """
                            tell application "Safari"
                                set bounds of front window to {0, 0, \(targetW), \(targetH)}
                            end tell
                            """])
                    }
                    try await Task.sleep(nanoseconds: 500_000_000)
                }
            } catch {
                resizeError = error
            }
        }

        // Capture — skipped if resize failed (nothing to capture at
        // the expected size). Still fall through to restore so the
        // save path can undo any partial mutation.
        var captureError: Error?
        var cropError: Error?
        if resizeError == nil {
            do {
                try await Self.checkBeforeCapture(capture)
                try await Self.runCapture(windowID: windowID, path: path)
            } catch {
                captureError = error
            }
            // #29 / #30: post-capture crop. Both --element and
            // --content-only are measured AFTER resize (AXWebArea
            // origin + element's getBoundingClientRect both change
            // with viewport size) and BEFORE restore.
            //
            // Pre-measured bounds sidestep the #29 post-resize AX race
            // (kAXPositionAttribute intermittently returns noValue
            // within ~500ms of setAXWindowBounds). We just set the
            // window to (0, 0, targetW, targetH) via AX, so pass those
            // directly. getAXWebAreaBounds + getElementBoundsInViewport
            // are still called — those are the post-resize measurements
            // the design requires.
            //
            // --element takes precedence over --content-only in the
            // combined case per design (element crop is strictly more
            // specific).
            if let element, captureError == nil, let axWindow, let targetW, let targetH {
                let postResizeBounds = CGRect(
                    x: 0,
                    y: 0,
                    width: Double(targetW),
                    height: Double(targetH)
                )
                do {
                    try await applyElementCrop(
                        selector: element,
                        elementIndex: elementIndex,
                        axWindow: axWindow,
                        path: path,
                        docTarget: docTarget,
                        capture: capture,
                        preMeasuredWindowBounds: postResizeBounds
                    )
                } catch {
                    cropError = error
                }
            } else if contentOnly, captureError == nil, let axWindow, let targetW, let targetH {
                let postResizeBounds = CGRect(
                    x: 0,
                    y: 0,
                    width: Double(targetW),
                    height: Double(targetH)
                )
                do {
                    try applyContentOnlyCrop(
                        axWindow: axWindow,
                        path: path,
                        preMeasuredWindowBounds: postResizeBounds
                    )
                } catch {
                    cropError = error
                }
            }
        }

        // Restore bounds. Always run, even on capture failure. R9 F58:
        // capture restoreError separately so we can warn the user when
        // the window is left in a non-original state.
        var restoreError: Error?
        if changedBounds, let axWindow, let rect = savedRect {
            do {
                try SafariBridge.setAXWindowBounds(
                    axWindow,
                    x: Double(rect.origin.x),
                    y: Double(rect.origin.y),
                    width: Double(rect.size.width),
                    height: Double(rect.size.height)
                )
            } catch {
                restoreError = error
            }
        } else if changedBounds, let asBoundsRaw {
            do {
                _ = try await SafariBridge.runShell("/usr/bin/osascript", ["-e", """
                    tell application "Safari"
                        set bounds of front window to {\(asBoundsRaw)}
                    end tell
                    """])
            } catch {
                restoreError = error
            }
        }

        // Restore scroll position. Less critical (page state) so still
        // best-effort; a failure is said on stderr (#353 verify r2).
        if let sx = scrollX, let sy = scrollY {
            await Self.restoreScroll(
                x: sx, y: sy, docTarget: docTarget, capture: capture,
                wasCaptured: resizeError == nil && captureError == nil && cropError == nil)
        }

        // R9 F58: if restore failed, warn on stderr regardless of
        // whether resize/capture also failed. The user needs to know
        // their window may be left at the resize dimensions.
        if let restoreError {
            FileHandle.standardError.write(Data(
                "⚠️  Window bounds restore failed: \(restoreError.localizedDescription) — window state may be modified.\n".utf8
            ))
        }

        // R8 F55: propagate resize error first (command never ran the
        // actual capture in that case), then capture error. User sees
        // the root cause, not a downstream symptom. #29: crop error
        // propagates last — it only happens when resize+capture both
        // succeeded, so showing it as the final error is meaningful.
        if let resizeError { throw resizeError }
        if let captureError { throw captureError }
        if let cropError { throw cropError }
    }

    /// #70: shared capture wrapper for both the plain and `--full` paths.
    /// Rewraps a screencapture denial-signature failure (detected via
    /// `isScreenRecordingDenial`) as `screenRecordingRequired(
    /// postPreflight: true, underlying:)`. The preflight at the top of
    /// run() already passed by the time we get here, so the failure is
    /// EITHER a stale TCC grant OR a window-lifecycle race — the same
    /// stderr fires for vanished/invalid window IDs in a fully-granted
    /// environment (verify #70 round 1, empirically confirmed with
    /// `screencapture -l 999999999`). The error message presents both
    /// hypotheses and carries the original stderr so the user can
    /// disambiguate. Unrelated failures propagate unchanged.
    static func runCapture(
        windowID: String, path: String,
        run: (_ executable: String, _ arguments: [String]) async throws -> Void = { _ = try await SafariBridge.runShell($0, $1) }
    ) async throws {
        do {
            // By its number (`-l`) and without a sound (`-x`). A rectangle (`-R`) would show what lies over the window.
            try await run("/usr/sbin/screencapture", ["-x", "-l", windowID, path])
        } catch {
            if isScreenRecordingDenial(errorText: "\(error)") {
                throw SafariBrowserError.screenRecordingRequired(
                    postPreflight: true, underlying: underlyingText(from: error))
            }
            throw error
        }
        // #99: screencapture exits 0 when it cannot write the file — measured
        // against a missing directory and against SIP-protected /System, both
        // of which produced exit 0, no stderr, and no file. Nothing above can
        // catch that, so the only evidence of success is the file itself.
        // A caller doing `screenshot "$OUT" && process "$OUT"` would otherwise
        // proceed to a path that does not exist.
        try verifyCaptureLanded(at: path)
    }

    /// Throws unless `path` now holds a non-empty file. Zero bytes counts as a
    /// failure: a truncated capture is not a screenshot, and passing one
    /// downstream fails somewhere less obvious than here.
    static func verifyCaptureLanded(at path: String) throws {
        let attrs = try? FileManager.default.attributesOfItem(atPath: path)
        let size = (attrs?[.size] as? NSNumber)?.intValue
        guard let size, size > 0 else {
            throw SafariBrowserError.captureNotWritten(
                path: path, reason: attrs == nil ? .noFile : .emptyFile)
        }
    }

    /// #70: extract the raw stderr from a runShell failure for display.
    /// Unwraps runShell's generic appleScriptFailed shell-wrapper so the
    /// message doesn't echo its misleading "AppleScript error" prefix
    /// (that mislabel is #73's scope); any other error falls back to its
    /// interpolated description. Pure — unit-tested.
    static func underlyingText(from error: Error) -> String {
        if case .appleScriptFailed(let stderrText)? = error as? SafariBrowserError {
            return stderrText
        }
        return "\(error)"
    }

    /// #70: detect screencapture's capture-denial stderr signatures —
    /// exactly "could not create image from window" / "... from display"
    /// (case-insensitive). Verify round 2 narrowed this from the bare
    /// "could not create image" prefix: the full signatures are what
    /// screencapture actually emits for capture denial, and a broader
    /// prefix would rewrap unrelated future messages (e.g. "could not
    /// create image file") as permission errors, violating the
    /// "unrelated failures propagate unchanged" contract. Deliberately
    /// NARROWER than the e2e matcher it pairs with (`is_capture_denied`,
    /// Tests/e2e-test.sh — also greps not authorized / kCGError / ...):
    /// under-matching just lets the raw error propagate, while
    /// over-matching misdirects users into TCC remediation. NOTE the
    /// signature is NOT unique to permission denial — it also fires for
    /// vanished/invalid window IDs, which is why the rewrapped message
    /// presents both hypotheses. Pure — unit-tested.
    static func isScreenRecordingDenial(errorText: String) -> Bool {
        let lowered = errorText.lowercased()
        return lowered.contains("could not create image from window")
            || lowered.contains("could not create image from display")
    }

    /// #29: crop the captured PNG so it contains only the Safari web
    /// content area (AXWebArea), excluding URL bar, tab bar, and
    /// toolbar. Called from both the simple path and the --full path;
    /// the caller is responsible for ordering w.r.t. resize/restore.
    ///
    /// **No-op threshold** (design.md §"No-op threshold"): when the
    /// AXWebArea width matches the window width and the height delta
    /// is under 4 points, the window has effectively no chrome
    /// (fullscreen / Reader Mode) and we skip the crop — writing the
    /// captured PNG unchanged. Tolerance is absolute, not
    /// percentage, to avoid false positives on near-fullscreen windows
    /// with small toolbars.
    /// - Parameters:
    ///   - axWindow: resolved Safari AX window element
    ///   - path: PNG file to crop in place
    ///   - preMeasuredWindowBounds: when the caller already knows the
    ///     window's bounds (e.g. the --full path just called
    ///     `setAXWindowBounds` to place the window at a known rect),
    ///     pass them here to skip a redundant AX query. Avoiding the
    ///     extra query sidesteps a race where `kAXPositionAttribute`
    ///     briefly returns `noValue` during the resize settle phase.
    private func applyContentOnlyCrop(
        axWindow: AXUIElement,
        path: String,
        preMeasuredWindowBounds: CGRect? = nil
    ) throws {
        do {
            let windowBounds: CGRect
            if let preMeasuredWindowBounds {
                windowBounds = preMeasuredWindowBounds
            } else {
                windowBounds = try SafariBridge.getAXWindowBounds(axWindow)
            }
            let webAreaScreen = try SafariBridge.getAXWebAreaBounds(axWindow)

            // No-op: viewport effectively fills window (fullscreen, Reader
            // Mode). Threshold logic is in ImageCropping so unit tests can
            // exercise it without spinning up an AX window. The un-cropped
            // capture IS the desired output here, so return WITHOUT removing.
            if ImageCropping.isNoOpCrop(windowBounds: windowBounds, webAreaBounds: webAreaScreen) {
                return
            }

            // Window-relative rect: AX returns screen-absolute coords; the
            // captured PNG's image-space origin (0,0) corresponds to the
            // window's top-left. Subtract to translate.
            let rectInWindow = CGRect(
                x: webAreaScreen.origin.x - windowBounds.origin.x,
                y: webAreaScreen.origin.y - windowBounds.origin.y,
                width: webAreaScreen.width,
                height: webAreaScreen.height
            )
            try ImageCropping.cropPNG(
                at: path,
                rectPoints: rectInWindow,
                windowWidthPoints: windowBounds.width
            )
        } catch {
            // #44: on ANY crop failure (AX frame read or cropPNG), remove the
            // un-cropped capture so callers don't find a misleading
            // chrome-included file at the path (mirrors applyElementCrop) — the
            // error message promises no file is left behind.
            try? FileManager.default.removeItem(atPath: path)
            throw error
        }
    }

    /// #30: crop the captured PNG to the bounding rectangle of a DOM
    /// element selected via CSS selector. Called from both the simple
    /// path and the --full path; the caller supplies pre-measured
    /// window bounds in --full mode to avoid the post-resize AX race.
    ///
    /// Coordinate translation: the JS `getBoundingClientRect` returns
    /// viewport-relative points. Window-relative coords = viewport
    /// coords + (AXWebArea.origin − window.origin). Then cropPNG
    /// applies the HiDPI scale conversion.
    ///
    /// **On any error**, the un-cropped captured PNG at `path` is
    /// removed so the spec's "no file written on element error"
    /// contract holds. The original error is then re-thrown.
    private func applyElementCrop(
        selector: String,
        elementIndex: Int?,
        axWindow: AXUIElement,
        path: String,
        docTarget: SafariBridge.TargetDocument,
        capture: CaptureTarget?,
        preMeasuredWindowBounds: CGRect? = nil
    ) async throws {
        do {
            let windowBounds: CGRect
            if let preMeasuredWindowBounds {
                windowBounds = preMeasuredWindowBounds
            } else {
                windowBounds = try SafariBridge.getAXWindowBounds(axWindow)
            }
            let webAreaScreen = try SafariBridge.getAXWebAreaBounds(axWindow)

            let result = try await Self.readElementBounds(
                selector: selector, elementIndex: elementIndex, docTarget: docTarget, capture: capture)

            // viewport-relative + (webArea.origin − window.origin) = window-relative
            let elementRectInWindow = CGRect(
                x: (webAreaScreen.origin.x - windowBounds.origin.x) + result.rectInViewport.origin.x,
                y: (webAreaScreen.origin.y - windowBounds.origin.y) + result.rectInViewport.origin.y,
                width: result.rectInViewport.size.width,
                height: result.rectInViewport.size.height
            )

            try ImageCropping.cropPNG(
                at: path,
                rectPoints: elementRectInWindow,
                windowWidthPoints: windowBounds.width
            )
        } catch {
            // Remove the un-cropped capture so the user doesn't see a
            // misleading chrome-included file on element failure.
            // Best-effort: ignore removal errors (file may not exist
            // if capture itself failed upstream).
            try? FileManager.default.removeItem(atPath: path)
            throw error
        }
    }
}
