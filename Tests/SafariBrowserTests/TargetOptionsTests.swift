import XCTest
import ArgumentParser
@testable import SafariBrowser

/// Tests for `TargetOptions` validation and resolution logic. Covers:
/// - Composite targeting flag --tab-in-window (issue #28 gap #2 escape hatch)
/// - Mutual exclusivity rules between --url / --window / --tab / --document / --tab-in-window
/// - Positive-value guards for all index flags
/// - resolve() precedence mapping to TargetDocument cases
final class TargetOptionsTests: XCTestCase {

    // MARK: - Helpers

    /// `TargetOptions` is an `@OptionGroup`-ready ParsableArguments with
    /// all fields Optional-default-nil, so a zero-arg initializer works
    /// for direct property mutation in tests.
    private func makeOptions(
        url: String? = nil,
        urlExact: String? = nil,
        urlEndswith: String? = nil,
        urlRegex: String? = nil,
        profile: String? = nil,
        window: Int? = nil,
        windowID: Int? = nil,
        tab: Int? = nil,
        document: Int? = nil,
        tabInWindow: Int? = nil,
        firstMatch: Bool = false,
        markTab: Bool = false,
        markTabPersist: Bool = false
    ) -> TargetOptions {
        var opts = TargetOptions()
        opts.url = url
        opts.urlExact = urlExact
        opts.urlEndswith = urlEndswith
        opts.urlRegex = urlRegex
        // Initialize profile so validate() (which now reads it for the
        // #65/#63/#61/#55 hardening) doesn't trap on the uninitialized
        // ArgumentParser @Option storage. Production always populates this
        // via parse(); only the zero-arg test path needs the explicit init.
        opts.profile = profile
        opts.window = window
        // #352: same reason as profile above — validate() reads it.
        opts.windowID = windowID
        // #354: and the private --pinned-from-window, which validate() reads too.
        opts.pinnedFromWindow = nil
        opts.tab = tab
        opts.document = document
        opts.tabInWindow = tabInWindow
        opts.firstMatch = firstMatch
        opts.markTab = markTab
        opts.markTabPersist = markTabPersist
        return opts
    }

    // MARK: - --tab-in-window validation

    func testTabInWindowRequiresWindow() {
        // --tab-in-window without --window must fail validation with a
        // message mentioning the required --window flag.
        let opts = makeOptions(tabInWindow: 2)
        XCTAssertThrowsError(try opts.validate()) { error in
            let msg = "\(error)"
            XCTAssertTrue(msg.contains("--tab-in-window"))
            XCTAssertTrue(msg.contains("--window"),
                          "Error must mention that --window is required")
        }
    }

    func testTabInWindowPairedWithWindowValidates() throws {
        let opts = makeOptions(window: 1, tabInWindow: 2)
        try opts.validate()  // expect no throw
    }

    func testTabInWindowZeroRejected() {
        let opts = makeOptions(window: 1, tabInWindow: 0)
        XCTAssertThrowsError(try opts.validate())
    }

    func testTabInWindowNegativeRejected() {
        let opts = makeOptions(window: 1, tabInWindow: -1)
        XCTAssertThrowsError(try opts.validate())
    }

    // MARK: - Mutual exclusivity

    func testWindowCannotCombineWithUrl() {
        // --window + --url should error because --window already provides
        // a target and --url asks for a different disambiguation mechanism.
        let opts = makeOptions(url: "plaud", window: 1)
        XCTAssertThrowsError(try opts.validate()) { error in
            let msg = "\(error)"
            XCTAssertTrue(msg.contains("mutually exclusive") || msg.contains("--window"))
        }
    }

    func testWindowCannotCombineWithDocument() {
        let opts = makeOptions(window: 1, document: 2)
        XCTAssertThrowsError(try opts.validate())
    }

    func testUrlAndDocumentMutuallyExclusive() {
        let opts = makeOptions(url: "plaud", document: 2)
        XCTAssertThrowsError(try opts.validate())
    }

    func testTabAndDocumentMutuallyExclusive() {
        let opts = makeOptions(tab: 1, document: 2)
        XCTAssertThrowsError(try opts.validate())
    }

    func testWindowTabInWindowNotConsideredMutuallyExclusive() throws {
        // The (--window, --tab-in-window) pair is a composite mode, not
        // a conflict. Regression guard against over-eager exclusivity.
        let opts = makeOptions(window: 2, tabInWindow: 3)
        try opts.validate()
    }

    // MARK: - resolve() precedence

    func testResolveCompositeWindowTab() {
        let opts = makeOptions(window: 1, tabInWindow: 2)
        let target = opts.resolve()
        guard case .windowTab(let w, let m) = target else {
            return XCTFail("Expected .windowTab, got \(target)")
        }
        XCTAssertEqual(w, 1)
        XCTAssertEqual(m, 2)
    }

    func testResolveUrl() {
        let opts = makeOptions(url: "plaud")
        if case .urlMatch(.contains(let p)) = opts.resolve() {
            XCTAssertEqual(p, "plaud")
        } else {
            XCTFail("Expected .urlMatch(.contains)")
        }
    }

    func testResolveWindowOnly() {
        let opts = makeOptions(window: 3)
        if case .windowIndex(let n) = opts.resolve() {
            XCTAssertEqual(n, 3)
        } else {
            XCTFail("Expected .windowIndex(3)")
        }
    }

    func testResolveTabAliasesDocumentIndex() {
        let opts = makeOptions(tab: 4)
        if case .documentIndex(let n) = opts.resolve() {
            XCTAssertEqual(n, 4)
        } else {
            XCTFail("Expected .documentIndex(4)")
        }
    }

    func testResolveDocument() {
        let opts = makeOptions(document: 5)
        if case .documentIndex(let n) = opts.resolve() {
            XCTAssertEqual(n, 5)
        } else {
            XCTFail("Expected .documentIndex(5)")
        }
    }

    func testResolveNoFlagFallsToFrontWindow() {
        let opts = makeOptions()
        if case .frontWindow = opts.resolve() {
            // expected
        } else {
            XCTFail("Expected .frontWindow")
        }
    }

    // MARK: - Precise URL matching (#34)

    func testResolveUrlExactMapsToExactMatcher() {
        let opts = makeOptions(urlExact: "https://web.plaud.ai/")
        guard case .urlMatch(.exact(let u)) = opts.resolve() else {
            return XCTFail("Expected .urlMatch(.exact)")
        }
        XCTAssertEqual(u, "https://web.plaud.ai/")
    }

    func testResolveUrlEndswithMapsToEndsWithMatcher() {
        let opts = makeOptions(urlEndswith: "/play")
        guard case .urlMatch(.endsWith(let s)) = opts.resolve() else {
            return XCTFail("Expected .urlMatch(.endsWith)")
        }
        XCTAssertEqual(s, "/play")
    }

    func testResolveUrlRegexMapsToRegexMatcher() {
        let opts = makeOptions(urlRegex: "lesson/[a-f0-9-]+$")
        guard case .urlMatch(.regex(let r)) = opts.resolve() else {
            return XCTFail("Expected .urlMatch(.regex)")
        }
        XCTAssertEqual(r.pattern, "lesson/[a-f0-9-]+$")
    }

    // MARK: - URL-matching flag mutual exclusion (#34)

    func testMultipleUrlFlagsMutuallyExclusive() {
        let opts = makeOptions(url: "plaud", urlEndswith: "/play")
        XCTAssertThrowsError(try opts.validate()) { error in
            let msg = "\(error)"
            XCTAssertTrue(msg.contains("--url"))
            XCTAssertTrue(msg.contains("--url-endswith"))
            XCTAssertTrue(msg.contains("mutually exclusive"),
                          "Error must identify the conflicting flags as mutually exclusive")
        }
    }

    func testUrlExactConflictsWithUrlRegex() {
        let opts = makeOptions(urlExact: "https://x/", urlRegex: "^.*$")
        XCTAssertThrowsError(try opts.validate())
    }

    func testUrlFlagConflictsWithWindow() {
        let opts = makeOptions(urlEndswith: "/play", window: 2)
        XCTAssertThrowsError(try opts.validate()) { error in
            let msg = "\(error)"
            XCTAssertTrue(msg.contains("--window"))
        }
    }

    // MARK: - Validation edge cases (#34)

    func testEmptyUrlEndswithRejected() {
        let opts = makeOptions(urlEndswith: "")
        XCTAssertThrowsError(try opts.validate()) { error in
            let msg = "\(error)"
            XCTAssertTrue(msg.contains("--url-endswith"))
            XCTAssertTrue(msg.contains("non-empty"),
                          "Error must explain that empty suffix is rejected")
        }
    }

    func testInvalidUrlRegexRejectedAtValidateTime() {
        let opts = makeOptions(urlRegex: "[")
        XCTAssertThrowsError(try opts.validate()) { error in
            let msg = "\(error)"
            XCTAssertTrue(msg.contains("--url-regex"),
                          "Error must identify which flag failed to compile")
        }
    }

    func testValidUrlRegexCompiles() throws {
        let opts = makeOptions(urlRegex: "^https://x/[a-z]+$")
        try opts.validate()  // expect no throw
    }

    // MARK: - resolveWithFirstMatch helper (#33)

    func testResolveWithFirstMatchBundlesTargetFirstMatchAndWriter() {
        let opts = makeOptions(url: "plaud", firstMatch: true)
        let bundle = opts.resolveWithFirstMatch()
        if case .urlMatch(.contains(let p)) = bundle.target {
            XCTAssertEqual(p, "plaud")
        } else {
            XCTFail("Expected .urlMatch(.contains)")
        }
        XCTAssertTrue(bundle.firstMatch)
        // warnWriter is non-nil and callable — concrete stderr behavior
        // is outside the unit boundary (would couple test to FileHandle).
        bundle.warnWriter("test message\n")  // should not crash
    }

    func testResolveWithFirstMatchDefaultsFirstMatchFalse() {
        let opts = makeOptions(url: "plaud")
        XCTAssertFalse(opts.resolveWithFirstMatch().firstMatch)
    }

    // MARK: - Parse-level integration via OpenCommand (hosts TargetOptions via @OptionGroup)

    func testCLIParseAcceptsWindowAndTabInWindow() throws {
        let cmd = try OpenCommand.parse([
            "https://example.com",
            "--window", "1",
            "--tab-in-window", "2",
        ])
        XCTAssertEqual(cmd.target.window, 1)
        XCTAssertEqual(cmd.target.tabInWindow, 2)
    }

    func testCLIValidateRejectsSoloTabInWindow() {
        // ParsableCommand.parse() automatically calls validate() on the
        // command and its @OptionGroup members, so a solo --tab-in-window
        // fails at the parse boundary rather than later at run-time.
        XCTAssertThrowsError(try OpenCommand.parse([
            "https://example.com",
            "--tab-in-window", "2",
        ])) { error in
            let msg = "\(error)"
            XCTAssertTrue(msg.contains("--tab-in-window"),
                          "Error must mention the offending flag, got: \(msg)")
        }
    }

    // MARK: - --profile flag (Issue #47)

    func testProfileFlagParsesValue() throws {
        let cmd = try OpenCommand.parse([
            "https://example.com",
            "--profile", "個人",
        ])
        XCTAssertEqual(cmd.target.profile, "個人")
        XCTAssertEqual(cmd.target.resolveProfile(), "個人")
    }

    func testProfileFlagDefaultIsNil() throws {
        let cmd = try OpenCommand.parse(["https://example.com"])
        XCTAssertNil(cmd.target.profile)
        XCTAssertNil(cmd.target.resolveProfile())
    }

    func testProfileFlagCombinesWithUrl() throws {
        // --profile is orthogonal to the URL-matching flags;
        // combining them is the primary use case.
        let cmd = try OpenCommand.parse([
            "https://example.com",
            "--profile", "工作",
            "--url", "plaud",
        ])
        XCTAssertEqual(cmd.target.profile, "工作")
        XCTAssertEqual(cmd.target.url, "plaud")
        XCTAssertEqual(cmd.target.resolveProfile(), "工作")
        switch cmd.target.resolve() {
        case .urlMatch(.contains(let s)):
            XCTAssertEqual(s, "plaud")
        default:
            XCTFail("Expected urlMatch(.contains)")
        }
    }

    func testProfileFlagSoloIsValid() throws {
        // --profile alone (no URL match, no --window) is allowed:
        // filtering happens at SafariBridge.pickNativeTarget;resolution
        // falls back to .frontWindow within that profile.
        let cmd = try OpenCommand.parse([
            "https://example.com",
            "--profile", "X",
        ])
        XCTAssertNoThrow(try cmd.target.validate())
        XCTAssertEqual(cmd.target.resolveProfile(), "X")
    }

    // MARK: - warnIfProfileUnsupported (Issue #54)
    //
    // Most commands accept `--profile` via the shared @OptionGroup but
    // do NOT plumb the filter to SafariBridge — the flag is parsed and
    // silently dropped. Issue #51 tracks the per-command plumb rollout;
    // until then, Issue #54 adds a stderr warning so users aren't lied
    // to when they pass `--profile work` to `click "#delete"` and the
    // flag is ignored. Tests use an injected writer so they don't
    // depend on FileHandle plumbing.

    func testWarnIfProfileUnsupportedEmitsWhenProfileSet() {
        var captured: [String] = []
        var opts = makeOptions()
        opts.profile = "work"
        opts.warnIfProfileUnsupported(commandName: "click") { captured.append($0) }
        XCTAssertEqual(captured.count, 1, "Helper should emit exactly one warning when profile is set")
        XCTAssertTrue(captured[0].hasPrefix("warning: --profile"),
                      "Warning should start with 'warning: --profile', got: \(captured[0])")
    }

    func testWarnIfProfileUnsupportedSilentWhenProfileNil() {
        // makeOptions() does not initialize the profile field — that
        // helper predates Issue #47. Set profile = nil explicitly so
        // ArgumentParser's storage is allocated and the read is legal.
        var captured: [String] = []
        var opts = makeOptions()
        opts.profile = nil
        opts.warnIfProfileUnsupported(commandName: "click") { captured.append($0) }
        XCTAssertTrue(captured.isEmpty,
                      "Helper must stay silent when --profile is not passed")
    }

    func testWarnIfProfileUnsupportedMessageStructure() {
        // The warning text is part of the user-visible CLI contract per
        // Issue #54 D1 — commandName + profile value + #51 issue
        // reference + an explicit fallback statement so users know what
        // happens next.
        var captured: [String] = []
        var opts = makeOptions()
        opts.profile = "work"
        opts.warnIfProfileUnsupported(commandName: "click") { captured.append($0) }
        let msg = captured.joined()
        XCTAssertTrue(msg.contains("'work'"),
                      "Warning must surface the actual profile value the user passed")
        XCTAssertTrue(msg.contains("'click'"),
                      "Warning must name the command being invoked")
        XCTAssertTrue(msg.contains("#51"),
                      "Warning must reference Issue #51 (plumb tracker) so users can follow up")
        XCTAssertTrue(msg.contains("Falling back"),
                      "Warning must state the fallback action explicitly")
    }

    func testWarnIfProfileUnsupportedRespectsCustomCommandName() {
        // Get subcommands like `get text` exist as nested commands —
        // `Self.configuration.commandName` returns only the leaf
        // ("text"), so callers must pass the user-facing two-word name
        // ("get text") explicitly. Verify that arbitrary commandName
        // strings flow through to the message verbatim.
        var captured: [String] = []
        var opts = makeOptions()
        opts.profile = "X"
        opts.warnIfProfileUnsupported(commandName: "get text") { captured.append($0) }
        XCTAssertTrue(captured.joined().contains("'get text'"),
                      "Helper should pass commandName through to the warning verbatim")
    }

    func testHonoredProfileCommandsHelpStringStable() {
        // The help text constant feeds into `--profile` discussion. If
        // someone renames a honored command, this test forces the
        // rename to surface in `--profile --help` discussion at the
        // same time. Acts as a typo-regression guard.
        let help = TargetOptions.honoredProfileCommandsHelp
        for token in ["js", "get url", "get title", "screenshot", "documents"] {
            XCTAssertTrue(help.contains(token),
                          "honoredProfileCommandsHelp should advertise '\(token)' as honored, got: \(help)")
        }
    }

    // MARK: - --profile validation hardening (#65 + #63 + #61 + #55)

    func testProfileEmptyRejected() {
        // #61: empty --profile expresses no intent — mirror --url-endswith "".
        var opts = makeOptions(); opts.profile = ""
        XCTAssertThrowsError(try opts.validate()) { error in
            XCTAssertTrue("\(error)".contains("--profile"),
                          "Error must name the offending flag, got: \(error)")
        }
    }

    func testProfileTooLongRejected() {
        // #65: cap length so a typo'd profile can't produce a 1MB stderr line.
        var opts = makeOptions(); opts.profile = String(repeating: "a", count: 257)
        XCTAssertThrowsError(try opts.validate()) { error in
            XCTAssertTrue("\(error)".contains("too long"),
                          "Error must explain the length cap, got: \(error)")
        }
    }

    func testProfileMaxLengthAccepted() throws {
        // 256 is the inclusive boundary — must NOT throw.
        var opts = makeOptions(); opts.profile = String(repeating: "a", count: 256)
        try opts.validate()
    }

    func testProfileControlCharRejected() {
        // #63 + #65: reject control chars (ESC) so ANSI escapes can't reach
        // stderr / shared logs via the profile value.
        var opts = makeOptions(); opts.profile = "work\u{1B}[2J"
        XCTAssertThrowsError(try opts.validate()) { error in
            XCTAssertTrue("\(error)".contains("control"),
                          "Error must explain control chars are disallowed, got: \(error)")
        }
    }

    func testProfileDelCharRejected() {
        // 0x7F (DEL) is the upper boundary of the control-char check.
        var opts = makeOptions(); opts.profile = "work\u{7F}"
        XCTAssertThrowsError(try opts.validate())
    }

    // spectra-scenario: window-enumeration / A title does not decide the profile / a profile with a dash in its name
    /// #55 refused a name with the ` — ` separator, because the profile ended at the first one. Since #364 it is what the
    /// window name has in front of the title, so such a name is found.
    func testAProfileWithTheSeparatorInItsNameIsFound() async throws {
        let options = try TargetOptions.parse(["--profile", "R&D — Lab", "--url", "page.example"])
        let windows = FakeEnumeration.sourceForm([
            .init(id: 1, name: "R&D — Inbox", tabs: [(url: "https://page.example/a", title: "Inbox")]),
            .init(id: 2, name: "R&D — Lab — Inbox", tabs: [(url: "https://page.example/b", title: "Inbox")]),
        ])
        let resolved = try await DaemonRequestContext.$appleScriptRunner.withValue({ _ in windows }) {
            try await SafariBridge.resolveNativeTarget(from: options.resolve(), profile: options.resolveProfile(), probeDialog: false)
        }
        XCTAssertEqual(resolved.windowID, 2)
    }

    func testProfileOrdinaryValuesStillValidate() throws {
        // Regression guard: CJK, ampersand, hyphen, spaces are all fine —
        // the hardening must not over-reject legitimate profile names.
        for name in ["個人", "工作", "R&D Lab", "Personal-2", "a"] {
            var opts = makeOptions(); opts.profile = name
            try opts.validate()
        }
    }

    func testHonoredCommandsDoNotCallWarnHelper() throws {
        // #64: bidirectional mirror guard. testHonoredProfileCommandsHelpStringStable
        // verifies honored tokens are ADVERTISED; this verifies none of those
        // commands ALSO call warnIfProfileUnsupported — which would emit a
        // self-contradictory "honored by … X" + "not yet enforced for X" pair.
        // Tokens are derived from the constant so the guard auto-covers each
        // command as #51 graduates it to honored.
        let tokens = TargetOptions.honoredProfileCommandsHelp
            .components(separatedBy: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        XCTAssertFalse(tokens.isEmpty, "Expected at least one honored token to check")
        // Locate the repo root by walking up to the Package.swift marker.
        // #filePath (not #file) is always an absolute path — #file is the
        // concise Module/File.swift form under the Swift 6 language mode, which
        // resolves relative to CWD and made level-counting flaky.
        var root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        while root.path != "/"
            && !FileManager.default.fileExists(
                atPath: root.appendingPathComponent("Package.swift").path) {
            root = root.deletingLastPathComponent()
        }
        let cmdsDir = root.appendingPathComponent("Sources/SafariBrowser/Commands")
        let files = try FileManager.default.contentsOfDirectory(
            at: cmdsDir, includingPropertiesForKeys: nil
        ).filter { $0.pathExtension == "swift" }
        // Guard against a silent vacuous pass if path resolution ever breaks.
        XCTAssertFalse(files.isEmpty, "Should find command sources at \(cmdsDir.path)")
        for token in tokens {
            for file in files {
                let content = try String(contentsOf: file, encoding: .utf8)
                let pattern = "warnIfProfileUnsupported(commandName: \"\(token)\")"
                XCTAssertFalse(
                    content.contains(pattern),
                    "\(file.lastPathComponent) calls the warn helper for honored token "
                        + "'\(token)' — drop that call when a command graduates to honored (#51 mirror)."
                )
            }
        }
    }

    func testResolveProfileScopedReturnsResolveWhenNoProfile() async throws {
        // #51: with no --profile the helper returns resolve() unchanged (no
        // Safari resolution), so the no-profile path of every command using it
        // (get text/html, save-image, upload, open) is byte-identical.
        var opts = makeOptions(url: "plaud")
        opts.profile = nil
        let scoped = try await opts.resolveProfileScoped()
        guard case .urlMatch(.contains(let p)) = scoped else {
            return XCTFail("Expected unchanged .urlMatch(.contains), got \(scoped)")
        }
        XCTAssertEqual(p, "plaud")
    }

    func testWarnIfProfileUnsupportedSilentWhenProfileEmpty() {
        // #61: even if validate() is bypassed, the warn helper must not emit
        // the quirky "'' is parsed but not enforced" warning for empty input.
        var captured: [String] = []
        var opts = makeOptions(); opts.profile = ""
        opts.warnIfProfileUnsupported(commandName: "click") { captured.append($0) }
        XCTAssertTrue(captured.isEmpty,
                      "Helper must stay silent for an empty --profile, got: \(captured)")
    }
}
