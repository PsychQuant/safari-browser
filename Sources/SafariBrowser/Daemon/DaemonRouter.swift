import Foundation

/// Task 5.1 / 5.2 — opt-in detection and silent-fallback router that sits
/// between individual SafariBridge operations and the low-level stateless
/// AppleScript path. This file adds extensions to `SafariBridge`; it does
/// NOT yet wire them into any command. Command routing lands in task 7.1.
///
/// The router is intentionally dependency-injected (daemonFn / statelessFn
/// are closures) so it can be tested without a real daemon or Safari.

extension SafariBridge {

    /// Auto-detection convenience that reads the three signals from the
    /// current process state: `CommandLine.arguments` for `--daemon`, the
    /// real environment, and real filesystem. Production entry point used
    /// by `runAppleScript` — tests call `shouldUseDaemon(flag:env:socketExists:)`
    /// directly so they can inject specific combinations without depending
    /// on ambient state.
    static func shouldUseDaemonAuto() -> Bool {
        let flag = CommandLine.arguments.contains("--daemon")
        return shouldUseDaemon(
            flag: flag,
            env: ProcessInfo.processInfo.environment,
            socketExists: { FileManager.default.fileExists(atPath: $0) }
        )
    }

    /// Send an AppleScript source to the daemon's `applescript.execute`
    /// method and surface the result in the same shape as the stateless
    /// osascript path: a plain string on success, or a thrown
    /// `SafariBrowserError.appleScriptFailed(message)` on compile/execute
    /// error. Transport failures before any request bytes are sent permit
    /// stateless fallback. Lost responses after transmission instead report
    /// an unknown outcome, because repeating the script could repeat effects.
    static func executeAppleScriptViaDaemon(
        source: String,
        timeout: TimeInterval,
        sourceForm: Bool = false
    ) async throws -> String {
        let name = DaemonClient.resolveName(flag: nil)
        var parameters: [String: Any] = ["source": source]
        // #355: ask the daemon for the result in AppleScript source form (what `osascript -s s`
        // prints) instead of its string value.
        if sourceForm { parameters["resultForm"] = sourceFormResultForm }
        if PerformanceTrace.isActive { parameters["timing"] = true }
        // #242: owed to the page, so the daemon runs it also when this process no longer waits. An older one ignores it.
        if DaemonRequestContext.isCleaningUp { parameters["cleanup"] = true }
        let paramsData = try JSONSerialization.data(withJSONObject: parameters, options: [])
        // The caller's shorter budget applies; ordinary bridge requests never
        // wait beyond the 15-second daemon contract.
        let resultData = try await DaemonClient.sendRequest(
            name: name,
            method: "applescript.execute",
            params: paramsData,
            requestId: Int.random(in: 1...Int.max),
            timeout: min(timeout, DaemonClient.defaultTimeoutSeconds),
            // #355: a daemon that does not announce source form would ignore `resultForm`.
            requiredCapability: sourceForm ? .sourceForm : nil
        )
        guard let result = try? JSONSerialization.jsonObject(with: resultData) as? [String: Any],
              let status = result["status"] as? String else {
            throw DaemonClient.Error.requestOutcomeUnknown("invalid AppleScript result payload")
        }
        switch status {
        case "ok":
            guard let output = result["output"] as? String else {
                throw DaemonClient.Error.requestOutcomeUnknown("missing AppleScript output")
            }
            return output.trimmingCharacters(in: .whitespacesAndNewlines)
        case "error":
            guard let message = result["message"] as? String else {
                throw DaemonClient.Error.requestOutcomeUnknown("missing AppleScript error message")
            }
            throw SafariBrowserError.appleScriptFailed(message)
        default:
            throw DaemonClient.Error.requestOutcomeUnknown("invalid AppleScript status")
        }
    }

    /// The `applescript.execute` `resultForm` value that asks for AppleScript source form (#355).
    static let sourceFormResultForm = "sourceForm"

    /// Three-signal opt-in detection per the `Daemon mode is opt-in` spec
    /// requirement. Any one of (flag / env / live socket) returns `true`.
    /// The default (all three false) preserves the stateless CLI contract.
    ///
    /// - Parameters:
    ///   - flag: the `--daemon` CLI flag value from the command invocation.
    ///   - env: process environment (defaults to `ProcessInfo`). `SAFARI_BROWSER_DAEMON`
    ///     must equal literal `"1"` to count — other truthy strings do not,
    ///     matching the spec's "set to 1" wording.
    ///   - socketExists: injectable for tests; in production this is
    ///     `FileManager.default.fileExists(atPath:)`. The path checked is
    ///     derived from `DaemonClient.resolveName(flag:env:)` and
    ///     `DaemonClient.socketPath(name:)`, so NAME namespace isolation
    ///     extends to detection — a socket for NAME `beta` does not opt in
    ///     an invocation that resolves to NAME `alpha`.
    static func shouldUseDaemon(
        flag: Bool,
        env: [String: String] = ProcessInfo.processInfo.environment,
        socketExists: (String) -> Bool = { FileManager.default.fileExists(atPath: $0) }
    ) -> Bool {
        if env[MCPWorkerContext.directKey] == "1" { return false }
        if flag { return true }
        if env["SAFARI_BROWSER_DAEMON"] == "1" { return true }
        let name = DaemonClient.resolveName(flag: nil, env: env)
        let path = DaemonClient.socketPath(name: name)
        if socketExists(path) { return true }
        return false
    }

    /// Silent-fallback router. When `daemonOptIn` is false, behaves exactly
    /// like `statelessFn` — zero-overhead passthrough. When `daemonOptIn` is
    /// true, tries `daemonFn` first; on a fallback-worthy `DaemonClient.Error`
    /// emits a single-line `[daemon fallback: <reason>]` warning via
    /// `warnWriter` and retries through `statelessFn`. Safari domain errors
    /// (e.g. `ambiguousWindowMatch`) propagate without fallback because they
    /// would produce the same result via the stateless path anyway.
    ///
    /// Non-`DaemonClient.Error` throws propagate as-is — the router assumes
    /// arbitrary Swift errors from `daemonFn` represent programmer bugs, not
    /// daemon failures, and should not silently retry.
    static func runViaRouter(
        source: String,
        daemonOptIn: Bool,
        daemonFn: (String) async throws -> String,
        statelessFn: (String) async throws -> String,
        warnWriter: ((String) -> Void)? = nil
    ) async throws -> String {
        guard daemonOptIn else {
            return try await PerformanceTrace.spanAsync(.appleScriptDirect) { try await statelessFn(source) }
        }
        do {
            return try await PerformanceTrace.spanAsync(.appleScriptDaemon) { try await daemonFn(source) }
        } catch let err as DaemonClient.Error {
            guard let reason = err.fallbackReason else {
                // Domain error: propagate untouched.
                throw err
            }
            warnWriter?("[daemon fallback: \(reason)]\n")
            return try await PerformanceTrace.spanAsync(.appleScriptDirect) { try await statelessFn(source) }
        }
    }
}
