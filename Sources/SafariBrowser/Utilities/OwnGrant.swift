import ApplicationServices
import ArgumentParser
import Darwin
import Foundation

/// What macOS lets one process do, read without asking for anything.
struct PermissionState: Codable, Equatable {
    /// The right to send Apple events to one application.
    enum Automation: String, Codable {
        case granted, denied
        /// Never answered: the next event to that application would raise a dialog.
        case wouldAsk
        /// The application does not run, or macOS gave another answer.
        case unknown
    }

    var accessibility: Bool
    var screenRecording: Bool
    var fullDiskAccess: Bool
    var safari: Automation
    var systemEvents: Automation
    /// Safari does not run, and the right is the one that was read before (`OwnGrant.remembering`).
    var isSafariRemembered = false
    /// Accessibility also covers the dialogs that choose or save a file, which are not Safari's own.
    var filePanels = true

    static func read() -> PermissionState {
        PermissionState(accessibility: AccessibilityTrust.coversSafari(), screenRecording: CGPreflightScreenCaptureAccess(),
                        fullDiskAccess: readsProtectedFiles(), safari: automation(of: "com.apple.Safari", ask: false),
                        systemEvents: automation(of: systemEventsID, ask: false), filePanels: AccessibilityTrust.coversFilePanels())
    }

    static let systemEventsID = "com.apple.systemevents"

    /// macOS has no question for Full Disk Access, so files that only it opens are tried. One that is not there says
    /// nothing: the list of permissions of the user is gone from its old place on macOS 27.4.
    static func readsProtectedFiles(_ paths: [String] = protectedFiles, open: (String) -> Int32 = PermissionState.openError) -> Bool {
        for path in paths {
            let error = open(path)
            if error != ENOENT { return error == 0 }
        }
        return false
    }

    static let protectedFiles = ["/Library/Application Support/com.apple.TCC/TCC.db",
                                 NSHomeDirectory() + "/Library/Safari/Bookmarks.plist", NSHomeDirectory() + "/Library/Safari"]

    private static func openError(_ path: String) -> Int32 {
        let file = open(path, O_RDONLY | O_CLOEXEC)
        guard file >= 0 else { return errno }
        close(file)
        return 0
    }

    /// With `ask`, macOS raises its dialog when it was never answered, and the call lasts until it is.
    static func automation(of bundleID: String, ask: Bool) -> Automation {
        var target = AEAddressDesc()
        let bytes = Array(bundleID.utf8)
        guard AECreateDesc(DescType(typeApplicationBundleID), bytes, bytes.count, &target) == noErr else { return .unknown }
        defer { AEDisposeDesc(&target) }
        switch AEDeterminePermissionToAutomateTarget(&target, AEEventClass(typeWildCard), AEEventID(typeWildCard), ask) {
        case noErr: return .granted
        case OSStatus(errAEEventNotPermitted): return .denied
        case -1744: return .wouldAsk  // errAEEventWouldRequireUserConsent
        default: return .unknown
        }
    }
}

/// #400: macOS answers a permission check for the process it holds responsible, usually the app that a run was started
/// from. That app can have no Accessibility, and for a background session it can be one that nobody can add to the list.
/// The permission can be given to safari-browser itself, and is used when a run starts anew as its own responsible
/// process. That cannot be taken back in the same process, so a child looks first at what the own grant covers.
enum OwnGrant {
    /// Set by the person to `off`. Set to `active` for the run that was started anew, so that it does not do it again.
    static let key = "SAFARI_BROWSER_OWN_GRANT"
    static let active = "active"
    /// The child that reads the permissions of the program itself.
    static let reader = "__permissions"

    /// Why a run keeps the permissions of what it was started from.
    enum Kept: Equatable {
        case switchedOff, startedAnew, notNeeded, hostIsEnough, alreadyOwn, unsupported, ownUnreadable, ownNotEnough
    }

    enum Decision: Equatable { case keep(Kept), startAnew }

    static func isOff(_ value: String?) -> Bool {
        ["off", "0", "no", "false"].contains(value?.lowercased() ?? "")
    }

    /// `setup` starts itself anew. Workers belong to a run that has decided.
    static func needsNone(_ arguments: [String]) -> Bool {
        guard let first = arguments.first else { return true }
        // This exact timer shape only sleeps. A wait with flags can read
        // Safari or execute JavaScript, so it still needs the usual decision.
        if first == "wait", arguments.count == 2,
           arguments[1].utf8.allSatisfy({ (48...57).contains($0) }),
           let delay = Int(arguments[1]),
           (try? WaitCommand.nanoseconds(forMilliseconds: delay)) != nil {
            return true
        }
        return first.hasPrefix("__") || ["setup", "help", "--version", "--generate-completion-script"].contains(first)
            || arguments.contains("--help") || arguments.contains("-h")
    }

    /// The own grant is used when it has Accessibility, may control Safari, has Full Disk Access, and can record the
    /// screen if the host can. Full Disk Access is needed for another reason than the files of Safari: the right to read
    /// Documents, Downloads, other volumes and the like belongs to the responsible process as well, and without it the
    /// first file from there would raise a dialog.
    static func isEnough(_ own: PermissionState, for host: PermissionState) -> Bool {
        own.accessibility && own.safari == .granted && own.fullDiskAccess && (own.screenRecording || !host.screenRecording)
    }

    static func decide(arguments: [String], environment: [String: String], hostIsTrusted: () -> Bool = { AccessibilityTrust.coversSafari() },
                       isOwn: () -> Bool? = { isOwnResponsibleProcess() }, host: () -> PermissionState = PermissionState.read,
                       own: () -> PermissionState? = { readOwn() }) -> Decision {
        if needsNone(arguments) { return .keep(.notNeeded) }
        if environment[key] == active { return .keep(.startedAnew) }
        if isOff(environment[key]) { return .keep(.switchedOff) }
        if hostIsTrusted() { return .keep(.hostIsEnough) }
        guard let isOwn = isOwn() else { return .keep(.unsupported) }
        if isOwn { return .keep(.alreadyOwn) }
        guard let own = own() else { return .keep(.ownUnreadable) }
        return isEnough(own, for: host()) ? .startAnew : .keep(.ownNotEnough)
    }

    /// Called once, before anything else of a run. Returns when the run goes on as it is.
    static func apply() {
        let arguments = Array(CommandLine.arguments.dropFirst())
        guard decide(arguments: arguments, environment: ProcessInfo.processInfo.environment) == .startAnew else { return }
        startAnew()
    }

    /// The first event to System Events would raise a dialog when the own grant was never given that right.
    static func checkSystemEvents(isUsed: () -> Bool = { isUsed() }, start: () -> Void = { SetupCommand.startSystemEvents() },
                                  read: () -> PermissionState.Automation = { PermissionState.automation(of: PermissionState.systemEventsID, ask: false) },
                                  pause: () -> Void = { usleep(100_000) }) throws {
        guard isUsed() else { return }
        start()
        // It was only just started, and answers a moment later.
        var state = read(), tries = 0
        while state == .unknown, tries < 15 { pause(); state = read(); tries += 1 }
        guard state != .granted else { return }
        let why = state == .unknown ? "System Events did not say whether safari-browser may control it" : "safari-browser itself was not given the right to control System Events"
        throw ValidationError("Nothing was done: \(why), which this needs. `safari-browser setup`, run by a person in a terminal, asks for it.")
    }

    /// The right to control Safari can be read only while Safari runs, and the MCP server and the daemon decide once, when
    /// they start. So it is written down that this very copy of the program had it, one line for each copy. When it was
    /// taken back since, macOS answers the next event with a refusal. Only after `tccutil reset` it asks again.
    static func remembering(_ state: PermissionState, file: URL = rememberedFile, identity: () -> String? = { identity() }) -> PermissionState {
        guard let id = identity() else { return state }
        let known = (try? String(contentsOf: file, encoding: .utf8))?.split(separator: "\n").map(String.init) ?? []
        switch state.safari {
        case .granted: if !known.contains(id) { remember(known + [id], file) }
        case .denied, .wouldAsk: if known.contains(id) { remember(known.filter { $0 != id }, file) }
        case .unknown:
            guard known.contains(id) else { return state }
            var remembered = state
            (remembered.safari, remembered.isSafariRemembered) = (.granted, true)
            return remembered
        }
        return state
    }

    private static func remember(_ lines: [String], _ file: URL) {
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? lines.map { $0 + "\n" }.joined().write(to: file, atomically: true, encoding: .utf8)
    }

    static let rememberedFile = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".config/safari-browser/may-control-safari")

    /// What macOS ties a permission of a program without an app to: its path, and its signer with the identifier, or the
    /// code itself when it is signed ad hoc.
    static func identity(signature: ProcessOrigin.Signature? = ProcessOrigin.signature(), path: String? = ProcessOrigin.path(getpid())) -> String? {
        guard let signature, let path, !path.contains("\n") else { return nil }
        if !signature.isAdHoc, let team = signature.team, let identifier = signature.identifier { return "\(team) \(identifier) \(path)" }
        return signature.codeHash.map { "\($0) \(path)" }
    }

    // MARK: - The interface of macOS

    // Neither function is public, so both are looked up by name. Without them everything stays as it was.
    private typealias SetDisclaim = @convention(c) (UnsafeMutablePointer<posix_spawnattr_t?>, Int32) -> Int32
    private typealias ResponsibleProcess = @convention(c) (pid_t) -> pid_t

    private static func symbol<T>(_ name: String, as type: T.Type) -> T? {
        dlsym(UnsafeMutableRawPointer(bitPattern: -2), name).map { unsafeBitCast($0, to: type) }
    }

    /// The process that macOS holds responsible for `id`, or nil when this macOS does not tell.
    static func responsibleProcess(for id: pid_t = getpid()) -> pid_t? {
        guard let responsible = symbol("responsibility_get_pid_responsible_for_pid", as: ResponsibleProcess.self)?(id), responsible > 0 else { return nil }
        return responsible
    }

    static func isOwnResponsibleProcess() -> Bool? {
        responsibleProcess().map { $0 == getpid() }
    }

    /// Whether this process has the permissions of the program itself: it is responsible for itself, or a run of the same
    /// program is, as the MCP server is for its workers. A test is not a run of the program.
    static func isUsed(responsible: pid_t? = responsibleProcess(), path: (pid_t) -> String? = ProcessOrigin.path,
                       inATest: Bool = NSClassFromString("XCTestCase") != nil) -> Bool {
        guard !inATest, let responsible else { return false }
        guard responsible != getpid(), let own = path(getpid()) else { return responsible == getpid() }
        return path(responsible) == own
    }

    /// Starts this program as its own responsible process: in place of this one, or as a child whose output goes to `output`.
    private static func spawn(_ arguments: [String], inPlace: Bool, output: Int32? = nil) -> pid_t? {
        guard let disclaim = symbol("responsibility_spawnattrs_setdisclaim", as: SetDisclaim.self),
              let program = try? MCPWorkerContext.executableURL().path else { return nil }
        var attributes: posix_spawnattr_t?, actions: posix_spawn_file_actions_t?
        guard posix_spawnattr_init(&attributes) == 0 else { return nil }
        defer { posix_spawnattr_destroy(&attributes) }
        guard posix_spawn_file_actions_init(&actions) == 0 else { return nil }
        defer { posix_spawn_file_actions_destroy(&actions) }
        if let output {
            guard posix_spawn_file_actions_addopen(&actions, STDIN_FILENO, "/dev/null", O_RDONLY, 0) == 0,
                  posix_spawn_file_actions_adddup2(&actions, output, STDOUT_FILENO) == 0,
                  posix_spawn_file_actions_addopen(&actions, STDERR_FILENO, "/dev/null", O_WRONLY, 0) == 0 else { return nil }
        }
        let flags = inPlace ? POSIX_SPAWN_SETEXEC : POSIX_SPAWN_CLOEXEC_DEFAULT
        guard posix_spawnattr_setflags(&attributes, Int16(flags)) == 0, disclaim(&attributes, 1) == 0 else { return nil }
        let words: [UnsafeMutablePointer<CChar>?] = arguments.map { strdup($0) } + [nil]
        defer { words.forEach { free($0) } }
        var id: pid_t = 0
        return posix_spawn(&id, program, &actions, &attributes, words, environ) == 0 ? id : nil
    }

    /// Goes on in a new image with the same process id, arguments, input and output. It returns only when that failed.
    static func startAnew() {
        let before = ProcessInfo.processInfo.environment[key]
        setenv(key, active, 1)
        _ = spawn(CommandLine.arguments, inPlace: true)
        if let before { setenv(key, before, 1) } else { unsetenv(key) }
    }

    /// The permissions of this program itself, or nil when they cannot be read within `limit`.
    static func readOwn(limit: TimeInterval = 2) -> PermissionState? {
        var ends: [Int32] = [0, 0]
        guard pipe(&ends) == 0 else { return nil }
        let reading = ends[0]
        defer { close(reading) }
        let child = spawn([CommandLine.arguments.first ?? "safari-browser", reader], inPlace: false, output: ends[1])
        close(ends[1])
        guard let child else { return nil }
        let end = ProcessInfo.processInfo.systemUptime + limit
        var data = Data(), isComplete = false, buffer = [UInt8](repeating: 0, count: 4096)
        while data.count < 65_536 {
            let left = end - ProcessInfo.processInfo.systemUptime
            guard left > 0 else { break }
            var event = pollfd(fd: reading, events: Int16(POLLIN), revents: 0)
            let ready = poll(&event, 1, Int32((left * 1000).rounded(.up)))
            if ready < 0, errno == EINTR { continue }
            guard ready > 0 else { break }
            let count = Darwin.read(reading, &buffer, buffer.count)
            if count < 0, errno == EINTR { continue }
            if count <= 0 { isComplete = count == 0; break }
            data.append(contentsOf: buffer[..<count])
        }
        if !isComplete { kill(child, SIGKILL) }
        var status: Int32 = 0
        while waitpid(child, &status, 0) < 0, errno == EINTR {}
        guard isComplete, status == 0, let state = try? JSONDecoder().decode(PermissionState.self, from: data) else { return nil }
        return remembering(state)
    }
}

/// Prints the permissions of the process that runs it. `OwnGrant` starts it as its own responsible process.
struct PermissionReaderCommand: ParsableCommand {
    static let configuration = CommandConfiguration(commandName: OwnGrant.reader, shouldDisplay: false)

    /// For the test of the restart: start anew in place first, then print the process id and the responsible one.
    @Flag(name: .long) var startAnew = false

    func run() throws {
        guard startAnew else { return FileHandle.standardOutput.write(try JSONEncoder().encode(PermissionState.read())) }
        if ProcessInfo.processInfo.environment[OwnGrant.key] != OwnGrant.active {
            print(getpid())
            fflush(stdout)
            OwnGrant.startAnew()
        }
        print(getpid(), OwnGrant.responsibleProcess() ?? 0, readLine() ?? "no input")
    }
}
