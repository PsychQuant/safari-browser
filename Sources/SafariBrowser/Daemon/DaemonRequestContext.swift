import Foundation

/// State owned by one incoming request, inherited through async bridge calls.
final class DaemonRequestContext: @unchecked Sendable {
    typealias AppleScriptRunner = @Sendable (String) async throws -> String
    @TaskLocal static var current: DaemonRequestContext?
    @TaskLocal static var appleScriptRunner: AppleScriptRunner?
    /// #355: the in-process runner for scripts whose result is read as AppleScript source form
    /// (`SafariBridge.runAppleScriptSourceForm`). `DaemonDispatch.withInProcessRunners` installs it
    /// together with `appleScriptRunner`. When only `appleScriptRunner` is installed (test fakes),
    /// that runner is asked instead and must answer with source form text itself.
    @TaskLocal static var appleScriptSourceFormRunner: AppleScriptRunner?

    /// Set around what puts a page back as it was (`cleaningUp`).
    @TaskLocal static var isCleaningUp = false

    let id = UUID()
    private let clientIsGone: @Sendable () -> Bool
    private let probe: ((BlockingDialogGate.WindowKey) -> BlockingDialogState)?
    private var probeEnvironment: [String: String]
    init(
        probe: ((BlockingDialogGate.WindowKey) -> BlockingDialogState)? = nil,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        clientIsGone: @escaping @Sendable () -> Bool = { false }
    ) {
        self.clientIsGone = clientIsGone
        self.probe = probe
        self.probeEnvironment = environment
    }

    /// #242: asked at the last moment before something starts, a step or a script that would go to Safari. A request
    /// waits its turn there, and nobody may want it any more when the turn comes. The socket is asked as well, because
    /// the watch of the connection only looks now and then.
    static func checkStillWanted() throws {
        guard !isCleaningUp else { return }
        try Task.checkCancellation()
        if current?.clientIsGone() == true { throw CancellationError() }
    }

    /// Runs what puts a page back as it was: a marked title, a slot with a result or with the file of an upload, the
    /// scroll position of a screenshot.
    /// It is owed to the page, not to the client, so it also runs for a request that nobody waits for. A command that
    /// sends its scripts to the daemon one by one says so in the request (`cleanup`), and the server sets it there.
    static func cleaningUp<T>(_ body: () async throws -> T) async rethrows -> T {
        try await $isCleaningUp.withValue(true, operation: body)
    }

    /// Envelope options must be installed before a command creates its gate.
    /// Absent options intentionally preserve the legacy daemon environment.
    func configureDialogProbe(_ options: DialogProbeOptions?) throws {
        guard let options else { return }
        lock.lock(); defer { lock.unlock() }
        guard storedGate == nil else {
            throw DaemonDispatch.ExecRunScriptError.malformedEnvelope(
                "dialogProbe cannot be configured after probing starts")
        }
        probeEnvironment = options.environment
    }
    private let lock = NSLock()
    private var messages: [String] = []
    private var storedGate: BlockingDialogGate?
    private var storedErrorTiming: PerformanceTrace.Summary?

    /// One bounded, finalized trace owned by this request, including a thrown handler.
    func recordErrorTiming(_ summary: PerformanceTrace.Summary?) {
        lock.lock(); defer { lock.unlock() }
        storedErrorTiming = summary
    }
    var errorTiming: PerformanceTrace.Summary? {
        lock.lock(); defer { lock.unlock() }
        return storedErrorTiming
    }

    func emit(_ message: String) {
        lock.lock(); defer { lock.unlock() }
        messages.append(message)
    }
    var diagnostics: [String] {
        lock.lock(); defer { lock.unlock() }
        return messages
    }
    var dialogProbeDisabled: Bool {
        lock.lock(); defer { lock.unlock() }
        return probeEnvironment[BlockingDialogGate.optOutVariable] == "1"
    }

    var gate: BlockingDialogGate {
        lock.lock(); defer { lock.unlock() }
        if let gate = storedGate { return gate }
        let gate = BlockingDialogGate(probe: probe, stderr: { [weak self] in self?.emit($0) },
                                      environment: probeEnvironment)
        storedGate = gate
        return gate
    }
}
