import XCTest
@testable import SafariBrowser

/// #98: the permission-request command.
///
/// The requests themselves raise real system dialogs, so what is testable here
/// is everything around them — the exit contract, the wording, and the one
/// string constant whose corruption would disable prompting without any
/// symptom at all.
final class SetupCommandTests: XCTestCase {

    /// `AXIsProcessTrustedWithOptions` ignores unrecognised keys rather than
    /// rejecting them, so a typo would silently stop the prompt from appearing
    /// while every other line of output stayed identical. Pin the literal.
    /// Reads the SDK's own `kAXTrustedCheckOptionPrompt` at runtime.
    ///
    /// Swift 6 refuses to reference it at compile time — it is a global `var`
    /// in the headers, which strict concurrency treats as shared mutable state.
    /// That is also why the production code carries a string literal. Going
    /// through `dlsym` gets the real value anyway, so this stays a genuine
    /// cross-check rather than a test asserting our own literal back at us.
    private func sdkPromptKey() -> String? {
        guard let handle = dlopen(nil, RTLD_NOW) else { return nil }
        defer { dlclose(handle) }
        guard let symbol = dlsym(handle, "kAXTrustedCheckOptionPrompt") else { return nil }
        guard let value = symbol.assumingMemoryBound(to: CFString?.self).pointee else { return nil }
        return value as String
    }

    func testAXPromptOptionKeyMatchesTheSDKConstant() {
        guard let sdk = sdkPromptKey() else {
            return XCTFail("could not read kAXTrustedCheckOptionPrompt from the SDK — "
                + "the literal in AccessibilityTrust is then unverified, which is the situation this test exists to prevent")
        }
        XCTAssertEqual(
            AccessibilityTrust.promptKey, sdk,
            "the prompt option key must equal the SDK constant — a mismatch disables prompting silently")
    }

    func testExitIsSuccessOnlyWhenBothPermissionsAreGranted() {
        // Callers script this (`setup --check && run-the-automation`), so a
        // partial grant must not read as ready.
        XCTAssertTrue(SetupCommand.allGranted(accessibility: true, screenRecording: true))
        XCTAssertFalse(SetupCommand.allGranted(accessibility: true, screenRecording: false))
        XCTAssertFalse(SetupCommand.allGranted(accessibility: false, screenRecording: true))
        XCTAssertFalse(SetupCommand.allGranted(accessibility: false, screenRecording: false))
    }

    func testStatusLineNeverLetsNotGrantedReadAsGranted() {
        let yes = SetupCommand.statusLine(name: "Accessibility", granted: true, usedFor: "x")
        let no = SetupCommand.statusLine(name: "Accessibility", granted: false, usedFor: "x")
        XCTAssertTrue(yes.contains("✓"))
        XCTAssertTrue(no.contains("✗"))
        XCTAssertTrue(no.contains("NOT granted"),
                      "the negative case must be unmissable when skimming: \(no)")
        XCTAssertNotEqual(yes, no)
    }

    func testAfterNotesCoverTheThreeThingsThatLookLikeBugs() {
        let notes = SetupCommand.afterNotes
        // Granting mid-process does not take effect until the next launch, so
        // the status printed right after a successful grant still says NOT
        // granted. Without this line that reads as the grant having failed.
        XCTAssertTrue(notes.contains("NEXT run"), notes)
        // The grant may land on the terminal rather than this binary, so the
        // path printed above may not be the name to look for in Settings.
        XCTAssertTrue(notes.contains("responsible"), notes)
        XCTAssertTrue(notes.contains("safari-browser itself"), notes)
        // macOS offers the Screen Recording prompt once per app, ever.
        XCTAssertTrue(notes.contains("'+'"), notes)
    }

    /// #401: run by its bare name through `PATH`, `argv[0]` is `safari-browser`, and joining it to the
    /// current directory named a file that does not exist. The executable's own URL decides, symlinks
    /// resolved; `argv[0]` is not consulted when that URL is known.
    func testResolvedBinaryPathComesFromTheExecutableNotFromABareArgv0() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("sb-setup-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let real = dir.appendingPathComponent("real-safari-browser")
        try Data("x".utf8).write(to: real)
        let link = dir.appendingPathComponent("bin-safari-browser")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: real)

        let path = SetupCommand.resolvedBinaryPath(executableURL: link, argv0: "safari-browser")
        XCTAssertEqual(path, real.resolvingSymlinksInPath().path)
        XCTAssertTrue(FileManager.default.fileExists(atPath: path), path)
        XCTAssertNotEqual(path, URL(fileURLWithPath: "safari-browser").path, "the cwd-joined argv[0] came back")
    }

    func testArgv0IsUsedOnlyWhenTheExecutableURLIsUnknown() {
        XCTAssertEqual(SetupCommand.resolvedBinaryPath(executableURL: nil, argv0: "/usr/bin/true"),
                       URL(fileURLWithPath: "/usr/bin/true").resolvingSymlinksInPath().path)
    }

    func testTheRunningBinaryPathNamesAFileThatExists() {
        let path = SetupCommand.resolvedBinaryPath()
        XCTAssertTrue(FileManager.default.fileExists(atPath: path), path)
    }

    /// #401: the System Settings deep link measured to land on the pane on macOS 27 (#400) comes first;
    /// the older link is kept after it.
    func testTheAccessibilityLinkMeasuredOnMacOS27ComesFirst() {
        XCTAssertEqual(SetupCommand.accessibilityPaneLinks, [
            "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_Accessibility",
            "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility",
        ])
    }

    func testOpenSettingsMovesToTheNextLinkOnlyWhenOpenRefusesOne() {
        var tried: [String] = []
        SetupCommand.openFirst(["a", "b"], using: { tried.append($0); return true })
        XCTAssertEqual(tried, ["a"])
        tried = []
        SetupCommand.openFirst(["a", "b"], using: { tried.append($0); return false })
        XCTAssertEqual(tried, ["a", "b"])
    }

    /// #401: macOS 27 shows the Accessibility pane as 覆蓋系統與 App 防護 (zh-Hant, #400); the guidance
    /// names it both ways, in `setup` and in the warning every JavaScript command prints.
    func testThePaneIsNamedBothWays() {
        XCTAssertTrue(SetupCommand.accessibilityPaneName.contains("Accessibility"))
        XCTAssertTrue(SetupCommand.accessibilityPaneName.contains("覆蓋系統與 App 防護"))
        XCTAssertTrue(SetupCommand.afterNotes.contains("覆蓋系統與 App 防護"), SetupCommand.afterNotes)
        let line = BlockingDialogWarning.probeUnavailableLine()
        XCTAssertTrue(line.contains("覆蓋系統與 App 防護"), line)
        XCTAssertTrue(line.contains("safari-browser setup"), line)
    }

    func testResolvedBinaryPathIsAbsolute() {
        // System Settings lists a real file; a relative path or a symlink name
        // sends the reader looking for something that is not in the list.
        let path = SetupCommand.resolvedBinaryPath()
        XCTAssertTrue(path.hasPrefix("/"), "expected an absolute path, got \(path)")
    }

    // spectra-scenario: permission-attribution / Accessibility for one application / the name of Safari
    /// #400: from macOS 27.3 on the question and the request name Safari; before, there is one answer for all.
    func testAccessibilityIsAskedForSafariOnly() {
        XCTAssertEqual(AccessibilityTrust.options(ask: true, targetKey: "T") as NSDictionary, ["AXTrustedCheckOptionPrompt": true, "T": "com.apple.Safari"])
        XCTAssertEqual(AccessibilityTrust.options(ask: false, targetKey: nil) as NSDictionary, ["AXTrustedCheckOptionPrompt": false])
        if #available(macOS 27.3, *) { XCTAssertNotNil(AccessibilityTrust.targetKey, "a yes would be about any application") }
    }

    // spectra-scenario: permission-attribution / setup says where the person gives Accessibility / no dialog
    /// #400: measured on macOS 27.4. The request raises no dialog, and the program is then in the menu of "+".
    func testTheRequestForAccessibilitySaysWhatThePersonSees() {
        let now = SetupCommand.accessibilityRequest(forSafariOnly: true)
        XCTAssertFalse(now.contains("A dialog will appear"), now)
        for part in ["no dialog", "--open-settings", "'+'", "最近要求", "選擇 App", "Safari"] { XCTAssertTrue(now.contains(part), "\(part) is missing in: \(now)") }
        let before = SetupCommand.accessibilityRequest(forSafariOnly: false)
        XCTAssertTrue(before.contains("A dialog will appear"), before)
        XCTAssertFalse(before.contains("最近要求"), before)
    }

    // spectra-scenario: permission-attribution / A dialog that is not Safari's own / Accessibility for Safari alone
    /// #400: measured on macOS 27.4. The dialog that saves a file belongs to another process, and stayed open unread.
    func testACommandOfAFileDialogStopsBeforeItWithAccessibilityForSafariAlone() throws {
        XCTAssertThrowsError(try AccessibilityTrust.requireFilePanels(safari: { true }, filePanels: { false })) {
            let text = String(describing: $0)
            for part in ["Nothing was done", "Safari alone", "setup --check"] { XCTAssertTrue(text.contains(part), "\(part) is missing in: \(text)") }
        }
        XCTAssertThrowsError(try AccessibilityTrust.requireFilePanels(hint: " Another way.", safari: { true }, filePanels: { false })) {
            XCTAssertTrue(String(describing: $0).contains("who has what. Another way."), String(describing: $0))
        }
        XCTAssertNoThrow(try AccessibilityTrust.requireFilePanels(safari: { true }, filePanels: { true }))
        XCTAssertTrue(AccessibilityTrust.unreadPanelNote(isForSafariAlone: true).contains("Safari alone"))
        XCTAssertEqual(AccessibilityTrust.unreadPanelNote(isForSafariAlone: false), "")
        // Without any, the command has an answer of its own.
        XCTAssertNoThrow(try AccessibilityTrust.requireFilePanels(safari: { false }, filePanels: { false }))
        XCTAssertEqual(AccessibilityTrust.options(ask: false, for: AccessibilityTrust.filePanels, targetKey: "T") as NSDictionary,
                       ["AXTrustedCheckOptionPrompt": false, "T": "com.apple.appkit.xpc.openAndSavePanelService"])
    }

    func testTheStatusSaysWhenAccessibilityIsForSafariAlone() {
        var state = PermissionState(accessibility: true, screenRecording: true, fullDiskAccess: true, safari: .granted, systemEvents: .granted)
        XCTAssertFalse(SetupCommand.lines(state)[0].contains("for Safari alone"))
        state.filePanels = false
        XCTAssertTrue(SetupCommand.lines(state)[0].contains("for Safari alone"))
        state.accessibility = false
        XCTAssertFalse(SetupCommand.lines(state)[0].contains("for Safari alone"))
    }

    /// The old question is answered with yes for any application, so nothing but `AccessibilityTrust` may ask.
    func testNothingElseAsksWhetherTheProcessIsTrusted() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let source = root.appendingPathComponent("Sources")
        let files = try FileManager.default.subpathsOfDirectory(atPath: source.path).filter { $0.hasSuffix(".swift") }
        var asking: [String] = []
        for file in files {
            let lines = try String(contentsOf: source.appendingPathComponent(file), encoding: .utf8).split(separator: "\n")
            if lines.contains(where: { $0.contains("AXIsProcessTrusted") && !$0.drop(while: \.isWhitespace).hasPrefix("//") }) { asking.append((file as NSString).lastPathComponent) }
        }
        XCTAssertEqual(asking, ["AccessibilityTrust.swift"])
        // The three commands of a file dialog look before they start.
        for file in ["PdfCommand", "UploadCommand", "DialogSavePDFCommand"] {
            let text = try String(contentsOf: source.appendingPathComponent("SafariBrowser/Commands/\(file).swift"), encoding: .utf8)
            XCTAssertTrue(text.contains("AccessibilityTrust.requireFilePanels("), file)
        }
    }
}
