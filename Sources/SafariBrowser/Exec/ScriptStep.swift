import Foundation

/// A single step in an exec-script document.
///
/// Strict Codable: unknown keys are rejected at decode time so typos like
/// `"command"` for `"cmd"` fail loudly per Requirement: Step object schema.
struct ScriptStep: Equatable {
    var cmd: String
    var args: [String]
    var varName: String?
    var ifExpression: String?
    var onError: OnErrorMode
    /// The pacing of this step (#289); nil for that of the run.
    var pacing: CommandPacing.Mode?
    /// #493: what has to be true before the step runs, and after it ran.
    var before: StepCheck?
    var after: StepCheck?
    /// #493: the native dialog that the step may answer.
    var dialog: StepDialog?

    enum OnErrorMode: String, Equatable {
        case abort
        case `continue`
    }

    init(
        cmd: String,
        args: [String] = [],
        varName: String? = nil,
        ifExpression: String? = nil,
        onError: OnErrorMode = .abort,
        pacing: CommandPacing.Mode? = nil
    ) {
        self.cmd = cmd
        self.args = args
        self.varName = varName
        self.ifExpression = ifExpression
        self.onError = onError
        self.pacing = pacing
    }
}

extension ScriptStep {
    /// Serialize back to a JSON-compatible dictionary using the same
    /// key shape the Decodable path consumes. Used by the daemon
    /// `exec.runScript` envelope to ship parsed steps to the daemon.
    func toDictionary() -> [String: Any] {
        var dict: [String: Any] = [
            "cmd": cmd,
            "args": args,
            "onError": onError.rawValue,
        ]
        if let varName = varName { dict["var"] = varName }
        if let ifExpression = ifExpression { dict["if"] = ifExpression }
        // "off" is what a daemon does anyway, and one from before #289 refuses a key that it does not know.
        if pacing == .cauchy { dict["pacing"] = CommandPacing.Mode.cauchy.rawValue }
        if let before { dict["before"] = before.dictionary(isAfter: false) }
        if let after { dict["after"] = after.dictionary(isAfter: true) }
        if let dialog { dict["dialog"] = dialog.dictionary }
        return dict
    }
}

extension ScriptStep: Decodable {
    private enum CodingKeys: String, CodingKey, CaseIterable {
        case cmd
        case args
        case varName = "var"
        case ifExpression = "if"
        case onError
        case pacing
        case before, after, dialog
    }

    private static let allowed = Set(CodingKeys.allCases.map(\.rawValue))

    init(from decoder: Decoder) throws {
        try self.init(fields: decoder.singleValueContainer().decode([String: AnyCodable].self))
    }

    /// The outer JSON parser has already decoded the simple fields. Keep the
    /// original decoder for nested checks, dialogs and non-text values.
    init(parsedObject object: [String: Any]) throws {
        var fields: [String: AnyCodable] = [:]
        fields.reserveCapacity(object.count)
        for (key, value) in object {
            if let text = value as? String {
                fields[key] = AnyCodable(text: text)
            } else if let strings = value as? [String] {
                fields[key] = AnyCodable(strings: strings)
            } else {
                let data = try JSONSerialization.data(withJSONObject: object)
                self = try JSONDecoder().decode(ScriptStep.self, from: data)
                return
            }
        }
        try self.init(fields: fields)
    }

    private init(fields raw: [String: AnyCodable]) throws {
        let unknown = raw.keys.filter { !Self.allowed.contains($0) }.sorted()
        if !unknown.isEmpty {
            throw ScriptParseError.invalidStepSchema(
                "unknown key(s) \(unknown.map { "'\($0)'" }.joined(separator: ", "))"
            )
        }

        guard let cmdValue = raw["cmd"]?.stringValue else {
            throw ScriptParseError.invalidStepSchema("missing required key 'cmd'")
        }
        self.cmd = cmdValue

        if let argsRaw = raw["args"] {
            guard let arr = argsRaw.arrayValue else {
                throw ScriptParseError.invalidStepSchema("'args' must be an array of strings")
            }
            var collected: [String] = []
            collected.reserveCapacity(arr.count)
            for item in arr {
                guard let s = item.stringValue else {
                    throw ScriptParseError.invalidStepSchema("'args' must be an array of strings")
                }
                collected.append(s)
            }
            self.args = collected
        } else {
            self.args = []
        }

        self.varName = raw["var"]?.stringValue
        self.ifExpression = raw["if"]?.stringValue
        self.before = try raw["before"].map { try StepCheck($0, key: "before") }
        self.after = try raw["after"].map { try StepCheck($0, key: "after") }
        self.dialog = try raw["dialog"].map { try StepDialog($0, of: cmdValue) }

        if let given = raw["pacing"] {
            guard let mode = given.stringValue.flatMap(CommandPacing.Mode.init(rawValue:)) else {
                throw ScriptParseError.invalidStepSchema("'pacing' must be 'cauchy' or 'off'")
            }
            self.pacing = mode
        }

        if let onErrRaw = raw["onError"]?.stringValue {
            guard let mode = OnErrorMode(rawValue: onErrRaw) else {
                throw ScriptParseError.invalidStepSchema(
                    "'onError' must be 'abort' or 'continue'"
                )
            }
            self.onError = mode
        } else {
            self.onError = .abort
        }
    }
}

/// A minimal JSON value wrapper that preserves enough type information to
/// validate step schemas without committing to a specific Swift type per key.
struct AnyCodable: Decodable {
    let raw: Any

    fileprivate init(text: String) { raw = text }
    fileprivate init(strings: [String]) { raw = strings.map(AnyCodable.init(text:)) }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self.raw = NSNull()
        } else if let s = try? container.decode(String.self) {
            self.raw = s
        } else if let b = try? container.decode(Bool.self) {
            self.raw = b
        } else if let i = try? container.decode(Int.self) {
            self.raw = i
        } else if let d = try? container.decode(Double.self) {
            self.raw = d
        } else if let arr = try? container.decode([AnyCodable].self) {
            self.raw = arr
        } else if let obj = try? container.decode([String: AnyCodable].self) {
            self.raw = obj
        } else {
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "unsupported JSON value"
            )
        }
    }

    var stringValue: String? { raw as? String }
    var arrayValue: [AnyCodable]? { raw as? [AnyCodable] }
}

/// Errors emitted during script parsing. Mirror the top-level error shape so
/// CLI output stays consistent with other commands.
enum ScriptParseError: Error, Equatable {
    case invalidScriptFormat(String)
    case invalidStepSchema(String)
    case maxStepsExceeded(actual: Int, cap: Int)

    var code: String {
        switch self {
        case .invalidScriptFormat: return "invalidScriptFormat"
        case .invalidStepSchema: return "invalidStepSchema"
        case .maxStepsExceeded: return "maxStepsExceeded"
        }
    }

    var message: String {
        switch self {
        case .invalidScriptFormat(let msg): return msg
        case .invalidStepSchema(let msg): return msg
        case .maxStepsExceeded(let actual, let cap):
            return "\(actual) steps exceeds cap of \(cap)"
        }
    }
}
