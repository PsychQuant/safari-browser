import ApplicationServices
import ArgumentParser
import CoreGraphics
import Foundation

/// #98: the one place safari-browser is allowed to raise a system dialog.
///
/// Every other command detects permissions and refuses with guidance, because
/// the Non-Interference contract forbids interrupting the user — a background
/// automation run must never pop an alert. That left no way to *get* the
/// permissions: the guidance says "add it in System Settings", but a CLI binary
/// is usually absent from those lists, and adding it by hand means locating a
/// path buried in `~/bin` or `.build/release`.
///
/// A dialog the user asked for by typing this command is not an interruption,
/// so the request calls live here and nowhere else. Nothing about the other
/// commands' behavior changes.
struct SetupCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "setup",
        abstract: "Show and request the macOS permissions safari-browser needs"
    )

    @Flag(name: .long, help: "Report status only; never raise a permission dialog")
    var check = false

    @Flag(name: .long, help: "Open the relevant System Settings panes as well")
    var openSettings = false

    /// Whether the current permission state is complete enough to be worth a
    /// zero exit. Pure so the exit-code contract is testable.
    static func allGranted(accessibility: Bool, screenRecording: Bool) -> Bool {
        accessibility && screenRecording
    }

    /// Description of a permission's state, worded so "granted" and "we cannot
    /// tell" never read the same. Several of this tool's past bugs came from
    /// treating an unreadable state as a good one.
    static func statusLine(name: String, granted: Bool, usedFor: String) -> String {
        "\(granted ? "✓" : "✗") \(name): \(granted ? "granted" : "NOT granted") — \(usedFor)"
    }

    func run() async throws {
        let isOwn = OwnGrant.isOwnResponsibleProcess(), environment = ProcessInfo.processInfo.environment
        let isOff = OwnGrant.isOff(environment[OwnGrant.key])
        // The right to control System Events can be read, and asked for, only while it runs.
        if !check, SetupCommand.isInteractive() { SetupCommand.startSystemEvents() }
        let current = PermissionState.read()
        let own = isOwn == true ? OwnGrant.remembering(current) : isOff || isOwn == nil ? nil : OwnGrant.readOwn()
        // Without an answer about the program itself, the new run reads it.
        if !check, isOwn == false, !isOff, SetupCommand.isInteractive(), own.map({ !SetupCommand.missing(in: $0).isEmpty }) ?? true, environment[OwnGrant.key] != OwnGrant.active {
            OwnGrant.startAnew()
        }
        // Here this process asks for itself. When it could not start anew, macOS gives the answers to what started it.
        let isForItself = isOwn == true, target = isForItself ? own ?? current : current

        print("safari-browser setup")
        print("")
        // che-ical-mcp surfaces this because the grant attaches to a specific
        // file, and users routinely authorize the wrong copy — a stale ~/bin
        // build instead of the one they just made, or vice versa.
        print("This program:")
        print("  \(SetupCommand.resolvedBinaryPath())")
        print("")
        print(SetupCommand.status(current: current, own: own, isOwn: isOwn, isOff: isOff,
                                  host: OwnGrant.responsibleProcess().flatMap { ProcessOrigin.process($0)?.name }))
        print("")

        if check {
            print(ProcessOrigin.report(signature: ProcessOrigin.signature(), chain: ProcessOrigin.chain()))
            print("")
            print("(--check: no dialogs raised)")
            let used = SetupCommand.usesOwn(current: current, own: own) ? own ?? current : current
            throw ExitCode(SetupCommand.allGranted(
                accessibility: used.accessibility, screenRecording: used.screenRecording) ? 0 : 1)
        }

        let asked = isOwn == false ? own ?? current : target
        // Without a terminal nothing can be asked for, and System Events is not part of the exit status.
        if SetupCommand.missing(in: asked).allSatisfy({ $0 == "System Events" && !SetupCommand.isInteractive() }) {
            print("Everything that can be asked for is granted — nothing to request.")
            let isReady = SetupCommand.isReady(asked, forItself: own != nil)
            if !isReady { print(SetupCommand.fullDiskAccessNote(path: SetupCommand.resolvedBinaryPath())) }
            if openSettings, SetupCommand.isInteractive() { SetupCommand.openSettingsPanes(missingIn: asked, forItself: own != nil) }
            throw ExitCode(isReady ? 0 : 1)
        }

        if !SetupCommand.isInteractive() {
            // The prompts are useless without someone to click them, and a
            // background run that silently spawns dialogs is exactly what the
            // Non-Interference contract exists to prevent.
            print("WARNING: this does not look like an interactive terminal.")
            print("A permission dialog needs someone present to answer it.")
            print("Run `safari-browser setup` yourself in Terminal, or use --check to only report status.")
            throw ExitCode(1)
        }

        request(missingIn: target)
        if openSettings { SetupCommand.openSettingsPanes(missingIn: target, forItself: isForItself) }

        // Re-read: Accessibility in particular does not flip within the process
        // that requested it, so report what is actually true now rather than
        // implying the request succeeded.
        let after = isForItself ? OwnGrant.remembering(PermissionState.read()) : PermissionState.read()
        print("Status after requesting:")
        print(SetupCommand.lines(after).joined(separator: "\n"))
        print("")
        if !isForItself { print(SetupCommand.notForItselfNote) }
        else if !after.fullDiskAccess { print(SetupCommand.fullDiskAccessNote(path: SetupCommand.resolvedBinaryPath())) }
        print(SetupCommand.afterNotes)
        throw ExitCode(SetupCommand.isReady(after, forItself: isForItself) ? 0 : 1)
    }

    static let notForItselfNote = "These permissions belong to what started this run, not to safari-browser itself.\n"

    static func fullDiskAccessNote(path: String) -> String {
        """
        Full Disk Access is missing. macOS has no request for it: add \(path)
        in System Settings > Privacy & Security > Full Disk Access (--open-settings opens it).
        Until then a run uses the permissions of what started it. Without it, a file in Documents or
        Downloads could raise a dialog of macOS in the middle of a run.

        """
    }

    /// The only place of the program that asks macOS for a permission.
    private func request(missingIn state: PermissionState) {
        // Each of these two waits for the answer, so they come before the ones that only open a window.
        if state.safari != .granted { SetupCommand.requestAutomation(of: "Safari", id: "com.apple.Safari") }
        if state.systemEvents != .granted { SetupCommand.requestAutomation(of: "System Events", id: PermissionState.systemEventsID) }
        if !state.accessibility {
            print(SetupCommand.accessibilityRequest(forSafariOnly: AccessibilityTrust.targetKey != nil))
            AccessibilityTrust.request()
            print("")
        }
        if !state.screenRecording {
            print("Requesting Screen Recording…")
            // Unlike Accessibility, this one returns the post-request state
            // directly rather than requiring a re-check.
            let granted = CGRequestScreenCaptureAccess()
            print("  \(granted ? "granted" : "not granted — see the note below")")
            print("")
        }
    }

    /// From macOS 27.3 on the request raises no dialog; it only puts the program in the menu of "+" (measured on 27.4).
    static func accessibilityRequest(forSafariOnly: Bool) -> String {
        guard forSafariOnly else {
            return """
                Requesting Accessibility…
                  A dialog will appear. If it does not, the binary may already be
                  listed but switched off — use --open-settings and enable it there.
                """
        }
        return """
            Requesting Accessibility…
              This macOS shows no dialog for it. Give it in System Settings (--open-settings opens the page):
                1. Press '+' below the list, and choose safari-browser under "Recently Requested" (最近要求).
                2. Press "Choose Apps" (選擇 App), then '+', and add Safari. That covers Safari's own windows.
                   The dialogs that choose or save a file are not Safari's own: `upload --native`, `pdf`,
                   `dialog save-pdf`, and reading or cancelling such a dialog with `dialog` need the other button,
                   which lets safari-browser control the whole Mac.
                3. Confirm with Touch ID or your password, and press Done.
              The English names here are translated, so yours may differ a little.
            """
    }

    private static func requestAutomation(of name: String, id: String) {
        print("Requesting the right to control \(name)…")
        switch PermissionState.automation(of: id, ask: true) {
        case .granted: print("  granted")
        case .denied: print("  refused. Change it in System Settings > Privacy & Security > Automation.")
        case .wouldAsk, .unknown: print("  \(name) gave no answer. Open \(name) and run setup again.")
        }
        print("")
    }

    /// What `setup` can ask for and is not given. One that cannot be read counts as missing.
    static func missing(in state: PermissionState) -> [String] {
        [(state.accessibility, "Accessibility"), (state.screenRecording, "Screen Recording"), (state.safari == .granted, "Safari"),
         (state.systemEvents == .granted, "System Events")].filter { !$0.0 }.map(\.1)
    }

    /// What nearly every command needs is given. System Events is left out: two commands use it, each with a flag of its own.
    static func isReady(_ state: PermissionState, forItself: Bool) -> Bool {
        state.accessibility && state.screenRecording && state.safari == .granted && (state.fullDiskAccess || !forItself)
    }

    /// Whether the other commands, started as this run was, use the own grant.
    static func usesOwn(current: PermissionState, own: PermissionState?) -> Bool {
        guard let own, !current.accessibility else { return false }
        return OwnGrant.isEnough(own, for: current)
    }

    static func lines(_ state: PermissionState) -> [String] {
        func right(_ name: String, _ state: PermissionState.Automation, _ usedFor: String) -> String {
            switch state {
            case .granted: return statusLine(name: name, granted: true, usedFor: usedFor)
            case .denied, .wouldAsk: return statusLine(name: name, granted: false, usedFor: usedFor)
            case .unknown: return "? \(name): cannot be read while it does not run — \(usedFor)"
            }
        }
        return [
            statusLine(name: accessibilityPaneName, granted: state.accessibility,
                       usedFor: state.accessibility && !state.filePanels
                           ? "for Safari alone; the dialogs that choose or save a file (upload --native, pdf, dialog save-pdf, and dialog on such a dialog) need it for the whole Mac"
                           : "window resolution for screenshot/pdf/upload --native, and blocked-dialog detection"),
            statusLine(name: "Screen Recording", granted: state.screenRecording, usedFor: "the actual pixel capture in screenshot"),
            right("Automation of Safari", state.safari, "every command that asks Safari for something" + (state.isSafariRemembered ? " (as it was read before; Safari does not run)" : "")),
            right("Automation of System Events", state.systemEvents, "upload --native, and open --new-window --allow-hid with a profile"),
            statusLine(name: "Full Disk Access", granted: state.fullDiskAccess,
                       usedFor: "history, bookmarks, cloud-tabs, downloads, pdf-cache, and files in Documents and the like; setup cannot ask for it"),
        ].map { "  " + $0 }
    }

    static func status(current: PermissionState, own: PermissionState?, isOwn: Bool?, isOff: Bool, host: String?) -> String {
        if isOwn == true { return (["safari-browser itself has:"] + lines(current)).joined(separator: "\n") }
        var text = ["What started this run\(host.map { " (\(TerminalText.escaped($0)))" } ?? "") has:"] + lines(current) + [""]
        if let own {
            text += ["safari-browser itself has:"] + lines(own) + [""]
            text.append(usesOwn(current: current, own: own)
                ? "Commands started this way use what safari-browser itself has."
                : current.accessibility ? "Commands started this way use what the run was started from has."
                : "Commands started this way use what the run was started from has, until safari-browser itself has Accessibility, Automation of Safari, Full Disk Access, and Screen Recording if the other has it.")
        } else {
            text.append(isOff ? "\(OwnGrant.key) is off: what safari-browser itself has is not used."
                : "What safari-browser itself has could not be read, so it is not used.")
        }
        return text.joined(separator: "\n")
    }

    /// What a user needs to know when the status did not flip. Kept as one
    /// string so the wording is pinned by a test — this is the text people read
    /// at the exact moment the tool looks broken.
    static let afterNotes = """
        Notes:
          • macOS applies both grants at process start, so a permission granted just now
            takes effect on the NEXT run, not this one. Re-run to confirm.
          • After setup the entry in System Settings is safari-browser itself, unless the status says
            otherwise. It is used when the process that
            macOS holds responsible for a run, usually the app it was started from, has no
            Accessibility. `setup --check` shows both.
          • Screen Recording cannot be granted from a dialog if the app was never listed:
            macOS only offers the prompt once. Use --open-settings and add it with '+'.
          • On macOS 27 the Accessibility pane has a new name (in Traditional Chinese:
            覆蓋系統與 App 防護). --open-settings opens it directly, whatever it is called.
        """

    /// Absolute path of the running binary — symlinks resolved, since System
    /// Settings shows the real file and a `~/bin` symlink would send the reader
    /// looking for a name that is not in the list.
    static func resolvedBinaryPath() -> String {
        resolvedBinaryPath(executableURL: Bundle.main.executableURL, argv0: CommandLine.arguments.first)
    }

    /// #401: the path comes from the running executable, not from `argv[0]`. Run by its bare name
    /// through `PATH`, `argv[0]` is just `safari-browser`, and `URL(fileURLWithPath:)` joined it to the
    /// current directory: a file that does not exist. `argv[0]` is used only when the executable's URL
    /// is unknown.
    static func resolvedBinaryPath(executableURL: URL?, argv0: String?) -> String {
        let url = executableURL ?? URL(fileURLWithPath: argv0 ?? "safari-browser")
        return url.resolvingSymlinksInPath().path
    }

    /// stdin AND stdout both attached to a terminal. Either one alone is
    /// satisfied by a pipe on the other side, which is how automation runs.
    static func isInteractive() -> Bool {
        isatty(FileHandle.standardInput.fileDescriptor) == 1
            && isatty(FileHandle.standardOutput.fileDescriptor) == 1
    }

    /// #401: how the Accessibility pane is named. macOS 27 shows it under a new name (in Traditional
    /// Chinese, 覆蓋系統與 App 防護, as reported in #400); its English name there is not known here, so
    /// the old English name stays beside it.
    static let accessibilityPaneName = "Accessibility / 覆蓋系統與 App 防護"

    /// #401: deep links to the Accessibility pane, tried in order until `open` accepts one. The first is
    /// the System Settings form, measured to land on the pane on macOS 27 (#400); the second is the
    /// older form this command used before.
    static let accessibilityPaneLinks = [
        "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_Accessibility",
        "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility",
    ]

    static func openSettingsPanes(missingIn state: PermissionState, forItself: Bool) {
        if !state.accessibility { openFirst(accessibilityPaneLinks, using: openURL) }
        if !state.screenRecording { _ = openURL("x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") }
        if state.safari == .denied { _ = openURL("x-apple.systempreferences:com.apple.preference.security?Privacy_Automation") }
        if forItself, !state.fullDiskAccess { _ = openURL("x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") }
    }

    /// Opens the first link `open` accepts. `open` accepting a link does not prove the pane it shows,
    /// only that the link was handed over; a link `open` refuses moves on to the next one.
    static func openFirst(_ links: [String], using open: (String) -> Bool) {
        for link in links where open(link) { return }
    }

    private static func openURL(_ string: String) -> Bool { runOpen([string]) }

    /// It has no window and stays behind. Its permission can be read and asked for only while it runs.
    static func startSystemEvents() { _ = runOpen(["-g", "-j", "-b", PermissionState.systemEventsID]) }

    private static func runOpen(_ arguments: [String]) -> Bool {
        let proc = MCPCommandProcess()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        proc.arguments = arguments
        do { try proc.run() } catch { return false }
        proc.waitUntilExit()
        return proc.terminationStatus == 0
    }
}
