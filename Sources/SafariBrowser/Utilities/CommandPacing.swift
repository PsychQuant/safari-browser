import ArgumentParser
import Foundation

/// Opt-in spacing for a single command, not a cross-process rate limiter.
struct CommandPacing {
    @TaskLocal static var currentEnabled: Bool? = nil
    /// What the flags in front of the command, or the `pacing` of a script step, say for this run (#289), as the
    /// variables they stand for. They win over the environment, also in the process of a step.
    @TaskLocal static var variables: [String: String] = [:]
    static let key = "SAFARI_BROWSER_PACING"

    private static let numberFlags = "--pacing-min-ms, --pacing-max-ms, --pacing-median-ms and --pacing-scale-ms"

    /// The pacing of one step of an `exec` script.
    enum Mode: String { case cauchy, off }

    /// Takes the pacing flags from the front of the arguments. Only there: behind the command the same text can be
    /// something that the command was given, the code of a `js` for example.
    static func takeFlags(_ arguments: [String], environment: [String: String]) throws -> (variables: [String: String], rest: [String]) {
        let names = ["--pacing": key].merging(["MIN", "MAX", "MEDIAN", "SCALE"].map { ("--pacing-\($0.lowercased())-ms", key + "_\($0)_MS") },
                                              uniquingKeysWith: { first, _ in first })
        var variables: [String: String] = [:], rest = arguments[...], numbers: [String] = []
        while let first = rest.first {
            let parts = first.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
            guard let variable = names[parts[0]] else { break }
            let flag = parts[0]
            rest = rest.dropFirst()
            guard let value = parts.count == 2 ? parts[1] : rest.popFirst() else { throw ValidationError("\(flag) needs a value.") }
            if variable == key {
                guard Mode(rawValue: value) != nil else { throw ValidationError("--pacing must be cauchy or off.") }
            } else {
                guard let number = Double(value), number.isFinite else { throw ValidationError("\(flag) must be a finite number of milliseconds.") }
                numbers.append(flag)
            }
            variables[variable] = value
        }
        // Nothing else that begins like this can stand here: a mistyped name, or a flag and its value in one argument.
        if let first = rest.first, first.hasPrefix("--pacing") {
            throw ValidationError("'\(first)' is not a pacing flag. They are --pacing cauchy|off, \(numberFlags), each with its value behind it: --pacing cauchy, or --pacing=cauchy.")
        }
        if let flag = numbers.first, (variables[key] ?? environment[key]) != Mode.cauchy.rawValue {
            throw ValidationError("\(flag) needs --pacing cauchy.")
        }
        return (variables, Array(rest))
    }

    /// For an unknown option of a command that is one of the flags above. In front of the command `takeFlags` has
    /// already refused every other option that begins with `--pacing`, so this one stands behind it.
    static func placeHint(forErrorMessage message: String) -> String? {
        guard message.contains("Unknown option '--pacing") else { return nil }
        return "Hint: --pacing goes before the command: safari-browser --pacing cauchy click \"#next\"; a step of a script has \"pacing\": \"cauchy\" instead"
    }

    private let enabled: (distribution: TruncatedCauchy, range: WaitCommand.JitterNanosecondRange)?
    var isEnabled: Bool { enabled != nil }

    struct Prepared {
        let nanoseconds: UInt64
        let warning: String?
    }

    struct InterruptedAfterExecution: LocalizedError {
        var errorDescription: String? {
            "Command pacing interrupted after execution; earlier effects are not undone."
        }
    }

    init(environment: [String: String]) throws {
        let mode = environment[Self.key] ?? "off"
        guard mode != "off", !mode.isEmpty else { enabled = nil; return }
        guard mode == "cauchy" else {
            throw ValidationError("SAFARI_BROWSER_PACING must be cauchy or off.")
        }
        func number(_ suffix: String, default fallback: Double?) throws -> Double? {
            let key = Self.key + "_" + suffix + "_MS"
            guard let text = environment[key] else { return fallback }
            guard let value = Double(text), value.isFinite else {
                throw ValidationError("\(key) must be a finite number of milliseconds.")
            }
            return value
        }
        let minimum = try number("MIN", default: TruncatedCauchy.defaultMin)!
        let maximum = try number("MAX", default: TruncatedCauchy.defaultMax)!
        let median = try number("MEDIAN", default: TruncatedCauchy.defaultMedian)!
        let scale = try number("SCALE", default: nil)
        guard maximum <= WaitCommand.longJitterMaxMilliseconds else {
            throw ValidationError("SAFARI_BROWSER_PACING_MAX_MS must not exceed 3600000 milliseconds. With --pacing cauchy, --pacing-max-ms sets it for one run.")
        }
        do {
            let distribution = try TruncatedCauchy(min: minimum, max: maximum, median: median, scale: scale)
            let range = try WaitCommand.JitterNanosecondRange(min: minimum, max: maximum)
            enabled = (distribution, range)
        } catch {
            throw ValidationError("Invalid SAFARI_BROWSER_PACING settings: \(Self.environmentTerms(String(describing: error))). The numbers are in \(Self.key)_MIN_MS, _MAX_MS, _MEDIAN_MS and _SCALE_MS; with --pacing cauchy, \(Self.numberFlags) set them for one run.")
        }
    }

    /// Reuse the sampler's guidance, but name the knobs available here rather
    /// than suggesting wait-only flags on unrelated commands.
    private static func environmentTerms(_ message: String) -> String {
        ["min", "max", "median", "scale"].reduce(message) { text, name in
            text.replacingOccurrences(of: "--" + name, with: key + "_" + name.uppercased() + "_MS")
        }
    }

    private static func draw(_ distribution: TruncatedCauchy) throws -> Double {
        var generator = SystemRandomNumberGenerator()
        return try distribution.sample(using: &generator)
    }

    func prepare(draw: (TruncatedCauchy) throws -> Double = Self.draw) throws -> Prepared? {
        guard let enabled else { return nil }
        return try Prepared(nanoseconds: enabled.range.nanoseconds(for: draw(enabled.distribution)),
                            warning: enabled.distribution.nearlyFixedWarning.map(Self.environmentTerms))
    }

    func perform<Value>(
        draw: (TruncatedCauchy) throws -> Double = Self.draw,
        sleep: (UInt64) async throws -> Void = { try await Task.sleep(nanoseconds: $0) },
        warning: (String) -> Void = { FileHandle.standardError.write(Data(($0 + "\n").utf8)) },
        operation: () async throws -> Value
    ) async throws -> Value {
        guard let prepared = try prepare(draw: draw) else { return try await operation() }
        try Task.checkCancellation()
        if let text = prepared.warning { warning(text) }
        let outcome: Result<Value, Error>
        do { outcome = .success(try await operation()) }
        catch {
            if error is CancellationError || Task.isCancelled { throw error }
            outcome = .failure(error)
        }
        do {
            try Task.checkCancellation()
            try await sleep(prepared.nanoseconds)
        } catch {
            if case .failure(let original) = outcome { throw original }
            throw InterruptedAfterExecution()
        }
        return try outcome.get()
    }
}
