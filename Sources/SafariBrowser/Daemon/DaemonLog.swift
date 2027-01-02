import Foundation

/// Section 3 of `daemon-security-hardening` — log-formatting helpers that
/// satisfy `Requirement: Daemon log redaction` from the persistent-daemon
/// spec. The functions here are pure: they consume / emit `Data` (or
/// strings) and never touch the filesystem. Wiring into the actual log
/// file is the caller's responsibility. DaemonServer captures the writer at
/// admission; prepared payload and fixed outcome events share a request UUID.
///
/// The four-rule contract this module enforces:
///
/// 1. `params.source` (for `applescript.execute`) and `params.code`
///    (for prospective `Safari.js` family) SHALL be replaced with the
///    literal string `<redacted N bytes>` where N is the original byte
///    length. Raw payload SHALL NEVER appear in the log.
/// 2. An address in a result, or in what is left of the params, loses its
///    query, fragment, credentials and path parameters (#230). After that a
///    result string longer than 256 bytes SHALL be truncated to 256 bytes
///    with a trailing `…(truncated)` marker. The `error` field of a line is
///    not touched; a message inside a result (`errorKind`, `message`) loses
///    the same parts of an address as any other result.
/// 3. Method name, requestId, timestamp, duration, error code SHALL
///    NEVER be redacted because they are the primary debugging surface.
/// 4. `SAFARI_BROWSER_DAEMON_LOG_FULL=1` MAY disable redaction entirely
///    for local-debugging sessions; the daemon SHALL emit a single
///    stderr warning at startup when that opt-out is active.
enum DaemonLog {
    private final class Timestamp: @unchecked Sendable {
        private let lock = NSLock()
        private let formatter: ISO8601DateFormatter
        init() {
            formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        }
        func string(from time: Date) -> String { lock.withLock { formatter.string(from: time) } }
    }
    private static let formatter = Timestamp()

    enum ResponseOutcome: String, Sendable, CaseIterable {
        case result, cancelled
        case parseError = "parse_error"
        case methodNotFound = "method_not_found"
        case handlerError = "handler_error"
    }

    enum CandidateSelection: String, Sendable, CaseIterable {
        case selected
        case notSelected = "not_selected"
        case notOffered = "not_offered"
    }

    enum ShutdownHandoff: String, Sendable, CaseIterable {
        case rejected
        case hookReturned = "hook_returned"
        case instanceStopped = "instance_stopped"
    }

    /// Metadata only: these APIs cannot receive source, results, paths, or
    /// client-controlled identifiers. A selected candidate is not delivery.
    static func formatResponseCandidate(
        timestamp: Date, requestToken: UUID, outcome: ResponseOutcome, selection: CandidateSelection
    ) -> String {
        formatOutcome(timestamp: timestamp, requestToken: requestToken,
            event: "request_response_candidate", outcome: outcome.rawValue, selection: selection.rawValue)
    }

    static func formatShutdownHandoff(timestamp: Date, requestToken: UUID, outcome: ShutdownHandoff) -> String {
        formatOutcome(timestamp: timestamp, requestToken: requestToken,
            event: "request_shutdown_handoff", outcome: outcome.rawValue, selection: nil)
    }

    private static func formatOutcome(
        timestamp: Date, requestToken: UUID, event: String, outcome: String, selection: String?
    ) -> String {
        var envelope: [String: Any] = [
            "ts": formatter.string(from: timestamp), "event": event,
            "requestToken": requestToken.uuidString, "peerReceipt": "unconfirmed", "outcome": outcome,
        ]
        if let selection { envelope["selection"] = selection }
        let data = (try? JSONSerialization.data(withJSONObject: envelope)) ?? Data("{}".utf8)
        return String(decoding: data, as: UTF8.self) + "\n"
    }

    /// How much of a result is searched for addresses. What a longer one loses here is far behind the cap.
    private static let scannedScalars = 65_536

    /// Per-spec truncation cap. Public so tests can assert on the value.
    static let truncationLimit = 256

    /// The opt-out env variable name. Hardcoded — no wildcard / alias.
    static let logFullEnvVar = "SAFARI_BROWSER_DAEMON_LOG_FULL"

    // MARK: - Redaction

    /// Methods that carry user-supplied AppleScript / JS source in params.
    /// Each entry maps method-name → list of param keys whose values
    /// SHALL be redacted. The list of keys is intentionally short:
    /// adding a new sensitive method here is the gate any future
    /// contributor must pass through.
    private static let sensitiveParamKeys: [String: [String]] = [
        "applescript.execute": ["source"],
        // Defensive: future Safari.js family. The exact method name
        // hasn't shipped yet, but redaction is keyed on key-name
        // anyway so any method whose params include `code` gets
        // covered without spec drift.
        "Safari.js": ["code"],
        "Safari.js.code": ["code"],
    ]

    /// All keys that trigger redaction regardless of method. Defensive
    /// belt — if a future caller forgets to register the method in the
    /// table above, the key-based fallback still scrubs the payload.
    private static let unconditionallySensitiveKeys: Set<String> = ["source", "code"]

    /// Return a logger-safe rendering of the params payload. When
    /// `logFull` is true, the input is returned unchanged (operator
    /// opt-out). When false, sensitive fields are replaced with the
    /// `<redacted N bytes>` placeholder. Malformed JSON produces a
    /// safe placeholder rather than leaking the raw bytes.
    static func redactParams(method: String, paramsJSON: Data, logFull: Bool) -> Data {
        if logFull { return paramsJSON }
        return (try? JSONSerialization.data(withJSONObject: safeParams(method: method, paramsJSON: paramsJSON)))
            ?? Data(#"{"_log":"<redacted; serialization failed>"}"#.utf8)
    }

    private static func safeParams(method: String, paramsJSON: Data) -> [String: Any] {

        // Parse first; if it's not a JSON object we cannot redact
        // structurally, so emit a safe placeholder.
        guard let parsed = try? JSONSerialization.jsonObject(with: paramsJSON, options: [.fragmentsAllowed]),
              var dict = parsed as? [String: Any] else {
            let placeholder: [String: Any] = [
                "_log": "<redacted \(paramsJSON.count) bytes; malformed params>",
            ]
            return placeholder
        }

        let methodKeys = sensitiveParamKeys[method] ?? []
        let keysToRedact = Set(methodKeys).union(unconditionallySensitiveKeys)

        for key in keysToRedact {
            if let value = dict[key] as? String {
                dict[key] = "<redacted \(value.utf8.count) bytes>"
            }
        }

        // #219: an exec script's steps carry what the person typed (`fill`, `type`, `storage set`), the code
        // of a `js` step and the literals of an `if:` expression, none of which is a top-level `source` or
        // `code`. The command names, the variable names and the target arguments stay: they are what a
        // reader of the log needs to see which step failed.
        // The request is logged whether or not the handler accepts it, so a step the handler will reject
        // (a typo'd key, `args` that is not an array, a number where text was expected, a step that is not
        // an object) is redacted too: every value under a key other than `cmd`, `var` and `onError` is
        // replaced, whatever its type, and a `steps` value that is not an array of objects is replaced whole.
        if method == "exec.runScript", let steps = dict["steps"] {
            dict["steps"] = redactedSteps(steps)
        }

        // #66: neutralize control chars / ANSI escapes in any remaining
        // (non-redacted) param value — defense-in-depth for future loggers
        // that surface params such as exec.runScript's targetArgs. #230: a target can be a whole address.
        let sanitized = (sanitizeAny(dict) as? [String: Any]) ?? dict

        return sanitized
    }

    /// A value replaced by a placeholder that keeps only its size: a string by its byte count, a number,
    /// a bool or null by the bare marker, a collection element by element.
    private static func redactedValue(_ value: Any) -> Any {
        switch value {
        case let text as String: return "<redacted \(text.utf8.count) bytes>"
        case let list as [Any]: return list.map(redactedValue)
        case let object as [String: Any]: return object.mapValues(redactedValue)
        default: return "<redacted>"
        }
    }

    private static let keptStepKeys: Set<String> = ["cmd", "var", "onError"]

    private static func redactedSteps(_ steps: Any) -> Any {
        guard let list = steps as? [Any] else { return redactedValue(steps) }
        return list.map { element -> Any in
            guard let step = element as? [String: Any] else { return redactedValue(element) }
            var out: [String: Any] = [:]
            for (key, value) in step {
                out[key] = keptStepKeys.contains(key) && value is String ? value : redactedValue(value)
            }
            return out
        }
    }

    // MARK: - Truncation

    /// Return a logger-safe rendering of the result payload. When
    /// `logFull` is true, the input is returned unchanged. When false,
    /// each address in a string value is shortened (#230), and what is then
    /// longer than `truncationLimit` bytes is truncated with a trailing
    /// `…(truncated)` marker.
    static func truncateResult(resultJSON: Data, logFull: Bool, method: String = "") -> Data {
        if logFull { return resultJSON }
        if method == "exec.runScript" {
            return (try? JSONSerialization.data(withJSONObject: redactedExecResult(resultJSON))) ?? Data("{}".utf8)
        }

        guard let parsed = try? JSONSerialization.jsonObject(with: resultJSON, options: [.fragmentsAllowed]) else {
            return resultJSON
        }

        let truncated = truncateAny(parsed)
        return (try? JSONSerialization.data(withJSONObject: truncated, options: [.fragmentsAllowed]))
            ?? resultJSON
    }

    /// An `exec.runScript` result is `{"results": "<a JSON array as text>"}`; each step's `value` is what the
    /// step returned (a stored token, the page's text) and its error message can quote the selector or the
    /// typed text. Both are replaced by their size; the step number, status, variable name, skip reason and
    /// error code stay, since they say which step failed and why. A result that is not that shape is
    /// replaced whole.
    private static func redactedExecResult(_ resultJSON: Data) -> [String: String] {
        func placeholder(_ count: Int) -> [String: String] { ["results": "<redacted \(count) bytes>"] }
        guard let object = try? JSONSerialization.jsonObject(with: resultJSON) as? [String: Any],
              let text = object["results"] as? String,
              let rows = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [[String: Any]]
        else { return placeholder(resultJSON.count) }
        let redactedRows = rows.map { row -> [String: Any] in
            var out = row
            if let value = row["value"] { out["value"] = redactedValue(value) }
            if var error = row["error"] as? [String: Any] {
                if let message = error["message"] { error["message"] = redactedValue(message) }
                out["error"] = error
            }
            return out
        }
        guard let data = try? JSONSerialization.data(withJSONObject: redactedRows, options: [.sortedKeys]),
              let encoded = String(data: data, encoding: .utf8)
        else { return placeholder(resultJSON.count) }
        return ["results": encoded]
    }

    /// Recursive helper: walks dicts / arrays, truncates long strings.
    /// Non-string scalars (numbers, bool, null) pass through.
    private static func truncateAny(_ value: Any) -> Any {
        if let s = value as? String {
            return truncateString(s)
        }
        if let arr = value as? [Any] {
            return arr.map(truncateAny)
        }
        if let dict = value as? [String: Any] {
            var out: [String: Any] = [:]
            for (k, v) in dict {
                out[k] = truncateAny(v)
            }
            return out
        }
        return value
    }

    /// UTF-8-safe truncation. Returns the original string when its byte
    /// length is at or below `truncationLimit`. Otherwise, slices the
    /// underlying UTF-8 bytes at a valid character boundary at or below
    /// the cap and appends the truncation marker.
    private static func truncateString(_ s: String) -> String {
        if isLaterPiece(s) { return "<redacted \(s.utf8.count) bytes>" }
        // Of a long result only the start can end up in the log, so only that is looked at, to the end of an address in it.
        let start = s.unicodeScalars.index(s.startIndex, offsetBy: scannedScalars, limitedBy: s.endIndex) ?? s.endIndex
        let head = s.unicodeScalars[start...].firstIndex(where: URLText.endsAddress) ?? s.endIndex
        // #230: addresses first, while they are whole: cut at the limit, `user:password@` is no longer known for what it is.
        // #66: neutralize control chars / ANSI escapes before truncation so
        // raw sequences can't reach the log file via a result payload.
        let safe = sanitizeForLog(URLText.redactingURLs(in: String(s.unicodeScalars[..<head])))
        let bytes = Array(safe.utf8)
        if bytes.count <= truncationLimit { return head == s.endIndex ? safe : safe + "…(truncated)" }
        // Walk back from the cap to a UTF-8 leading-byte position so we
        // never split a multi-byte sequence. Continuation bytes have the
        // top two bits as `10`; leading bytes for ASCII or multi-byte
        // sequences do not.
        var cut = truncationLimit
        while cut > 0 && (bytes[cut] & 0xC0) == 0x80 {
            cut -= 1
        }
        let prefix = Array(bytes[0..<cut])
        let prefixString = String(decoding: prefix, as: UTF8.self)
        return prefixString + "…(truncated)"
    }

    /// Whether this is a piece of a large result that the client reads back in several (`ResultSlot.readScript`:
    /// `<end>:<text>` and U+001E), and not the first one. It can begin in the middle of an address, which is then not known
    /// for one (#230). The visibility of the current tabs (`PageVisibility.script`: `<window id>:visible` or `:hidden`, U+001D
    /// and an address) has the same form, and a window can have a large id. What it holds is known, so it is no piece.
    private static func isLaterPiece(_ s: String) -> Bool {
        let scalars = s.unicodeScalars
        guard scalars.last == "\u{1E}", let colon = scalars.firstIndex(of: ":"), let end = Int(String(scalars[..<colon])) else { return false }
        let text = scalars[scalars.index(after: colon)...]
        return end > ResultSlot.chunkSize && !["visible\u{1D}", "hidden\u{1D}"].contains { text.starts(with: $0.unicodeScalars) }
    }

    // MARK: - Control-char sanitization (#66)

    /// Replace C0 control characters (`0x00`–`0x1F`, except `\n`/`\t`) and
    /// `DEL` (`0x7F`) with a readable `\xNN` token so ANSI / CSI escape
    /// sequences embedded in any logged value cannot hijack a terminal that
    /// later `cat`s the daemon log, nor confuse a downstream log relay.
    ///
    /// `JSONSerialization` already escapes control chars (`0x1B` → `\u001b`)
    /// for values that flow through the JSON envelope, so this is primarily
    /// (a) a more readable, format-independent rendering and (b) the reusable
    /// boundary helper any *future* plain-text log path (e.g. a prospective
    /// `exec.runScript` `targetArgs` debug line) SHALL route through. `\n`
    /// and `\t` are preserved — the JSON line encoder neutralizes them.
    static func sanitizeForLog(_ s: String) -> String {
        var out = ""
        out.unicodeScalars.reserveCapacity(s.unicodeScalars.count)
        for scalar in s.unicodeScalars {
            let v = scalar.value
            if (v < 0x20 && scalar != "\n" && scalar != "\t") || v == 0x7F {
                out += String(format: "\\x%02X", v)
            } else {
                out.unicodeScalars.append(scalar)
            }
        }
        return out
    }

    /// Recursively shorten the addresses in, and apply `sanitizeForLog` to, every string value in a JSON
    /// tree (dicts / arrays), leaving keys and non-string scalars untouched.
    private static func sanitizeAny(_ value: Any) -> Any {
        if let s = value as? String { return sanitizeForLog(URLText.redactingURLs(in: s)) }
        if let arr = value as? [Any] { return arr.map(sanitizeAny) }
        if let dict = value as? [String: Any] {
            var out: [String: Any] = [:]
            for (k, v) in dict { out[k] = sanitizeAny(v) }
            return out
        }
        return value
    }

    // MARK: - Opt-out

    /// Pure decision: is `SAFARI_BROWSER_DAEMON_LOG_FULL` set to literal
    /// `"1"`? Other truthy strings (`"true"`, `"yes"`) do NOT enable —
    /// matching the spec's exact-value wording and avoiding accidental
    /// bypass via shell scripts that pass arbitrary truthy values.
    static func isFullLoggingEnabled(env: [String: String]) -> Bool {
        env[logFullEnvVar] == "1"
    }

    /// If `LOG_FULL=1`, write a single warning line through `writer`
    /// (typically `FileHandle.standardError.write`). Otherwise no-op.
    /// Idempotent at the call-site level: callers SHOULD invoke once
    /// at daemon startup; calling twice prints twice.
    static func emitFullLogWarningIfNeeded(env: [String: String], writer: (String) -> Void) {
        guard isFullLoggingEnabled(env: env) else { return }
        writer("[daemon] WARNING: \(logFullEnvVar)=1 — logs contain raw AppleScript and JS source\n")
    }

    // MARK: - Format

    static func formatDiagnostic(timestamp: Date, emission: DaemonDiagnosticBudget.Emission) -> String {
        func fields(_ event: DaemonDiagnosticBudget.Event) -> [String: Any] {
            ["event": event.kind.rawValue, "errno": Int(event.errno),
             "disposition": event.disposition.rawValue, "count": event.count]
        }
        var object: [String: Any] = emission.event.map(fields) ?? [
            "event": "diagnostics_suppressed", "errno": 0,
            "disposition": "suppressed", "count": emission.suppressed?.total ?? 0
        ]
        object["timestamp"] = formatter.string(from: timestamp)
        if let summary = emission.suppressed {
            var value: [String: Any] = [
                "total": summary.total,
                "byEvent": Dictionary(uniqueKeysWithValues: summary.byEvent.map { ($0.key.rawValue, $0.value) }),
                "byDisposition": Dictionary(uniqueKeysWithValues: summary.byDisposition.map { ($0.key.rawValue, $0.value) })
            ]
            if let first = summary.first { value["first"] = fields(first) }
            if let recovery = summary.lastRecovery { value["lastRecovery"] = fields(recovery) }
            if let terminal = summary.lastTerminal { value["lastTerminal"] = fields(terminal) }
            object["suppressed"] = value
        }
        guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]),
              let line = String(data: data, encoding: .utf8) else { return "{}\n" }
        return line + "\n"
    }

    /// Compose a prepared-response payload record. This preserves existing
    /// payload fields; consumers filter event and join outcome records by
    /// requestToken. It does not prove arbitration, transmission, or delivery.
    ///
    /// Schema:
    /// ```
    /// {"event":"request_response_prepared","requestToken":"<UUID>",
    ///  "peerReceipt":"unconfirmed","ts":"<ISO8601>","method":"...",
    ///  "requestId":<any>,"durationMs":<int>,
    ///  "params":<redacted JSON or null>,"result":<truncated JSON or null>,
    ///  "error":"<message or null>"}
    /// ```
    static func formatEntry(
        timestamp: Date,
        requestToken: UUID,
        method: String,
        requestId: Any?,
        durationMs: Int,
        paramsLog: String,
        resultLog: String?,
        errorLog: String?
    ) -> String {

        // Re-parse the redacted params/result strings so they appear
        // as nested JSON in the log line, not as escaped string blobs.
        let paramsAny: Any = (try? JSONSerialization.jsonObject(
            with: Data(paramsLog.utf8), options: [.fragmentsAllowed]
        )) ?? paramsLog

        let resultAny: Any = {
            guard let r = resultLog else { return NSNull() }
            return (try? JSONSerialization.jsonObject(
                with: Data(r.utf8), options: [.fragmentsAllowed]
            )) ?? r
        }()

        return render(timestamp:timestamp, requestToken:requestToken, method:method, requestId:requestId,
                      durationMs:durationMs, paramsAny:paramsAny, resultAny:resultAny, errorLog:errorLog)
    }

    /// Keep sanitization here so no caller can pass an unredacted object by mistake.
    static func formatRequest(timestamp: Date, requestToken: UUID, method: String, requestId: Any?,
                              durationMs: Int, params: Data, result: Data?, logFull: Bool, errorLog: String?) -> String {
        func parsed(_ data: Data) -> Any {
            if let object = try? JSONSerialization.jsonObject(with:data, options:[.fragmentsAllowed]) { return object }
            if let text = String(data:data, encoding:.utf8) { return text }
            return NSNull()
        }
        let paramsAny: Any = logFull ? parsed(params) : safeParams(method: method, paramsJSON: params)
        let resultAny: Any
        if let result {
            if logFull { resultAny = parsed(result) }
            else if method == "exec.runScript" { resultAny = redactedExecResult(result) }
            else if let object = try? JSONSerialization.jsonObject(with:result, options:[.fragmentsAllowed]) {
                resultAny = truncateAny(object)
            } else {
                resultAny = "<redacted \(result.count) bytes; malformed result>"
            }
        } else { resultAny = NSNull() }
        return render(timestamp:timestamp, requestToken:requestToken, method:method, requestId:requestId,
                      durationMs:durationMs, paramsAny:paramsAny, resultAny:resultAny, errorLog:errorLog)
    }

    private static func render(timestamp: Date, requestToken: UUID, method: String, requestId: Any?,
                               durationMs: Int, paramsAny: Any, resultAny: Any, errorLog: String?) -> String {
        let envelope: [String: Any] = [
            "ts": formatter.string(from: timestamp),
            "event": "request_response_prepared",
            "requestToken": requestToken.uuidString,
            "peerReceipt": "unconfirmed",
            "method": method,
            "requestId": requestId ?? NSNull(),
            "durationMs": durationMs,
            "params": paramsAny,
            "result": resultAny,
            "error": errorLog ?? NSNull(),
        ]

        let data = (try? JSONSerialization.data(withJSONObject: envelope, options: []))
            ?? Data("{}".utf8)
        return (String(data: data, encoding: .utf8) ?? "{}") + "\n"
    }
}
