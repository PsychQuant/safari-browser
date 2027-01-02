import Foundation

/// The compiled scripts that the daemon holds in memory, up to `CompileCache`'s bound (256 sources, least recently used
/// evicted; #170). The daemon gets rendered AppleScript text through `applescript.execute` and compiles it by its
/// source: a request that sends a source again reuses the compiled handle instead of starting `osascript`.
///
/// It once held a catalog of named templates as well, which no command used. It was removed (#266).
enum PreCompiledScripts {

    enum Error: Swift.Error, CustomStringConvertible {
        case compilationFailed(String)
        case executionFailed(String)

        var description: String {
            switch self {
            case .compilationFailed(let m):  return "AppleScript compile failed: \(m)"
            case .executionFailed(let m):    return "AppleScript execute failed: \(m)"
            }
        }
    }

    /// Sendable snapshot of a descriptor's common primitive extractions.
    /// Callers use this instead of the raw `NSAppleEventDescriptor` so the
    /// value can cross the `CompileCache` actor boundary under Swift 6
    /// strict concurrency.
    struct ExecutionResult: Sendable, Equatable {
        let int32Value: Int32
        let stringValue: String?
        /// The descriptor in AppleScript source form (`AppleScriptSourceForm.render`), the text
        /// `osascript -s s` prints. Converted only when the caller asks (#355): the descriptor does
        /// not leave the main actor, so the conversion has to happen here.
        let sourceForm: String?

        init(descriptor: NSAppleEventDescriptor, renderSourceForm: Bool = false) {
            self.int32Value = descriptor.int32Value
            self.stringValue = descriptor.stringValue
            self.sourceForm = renderSourceForm ? AppleScriptSourceForm.render(descriptor) : nil
        }
    }

    /// Main-thread cache of `NSAppleScript` compilations keyed by rendered source.
    /// A regular actor serializes access but may execute on a worker thread:
    /// even `return 42` followed by `delay 0.3` can then hang (#130). Keep
    /// creation, compilation, and execution on the main actor together.
    /// Safe for concurrent use from multiple tasks. Cached script instances
    /// never cross the isolation boundary — callers interact through
    /// `execute(source:)` which returns a `Sendable` `ExecutionResult`, or
    /// through the introspection accessors `cacheCount` / `contains(source:)`.
    @MainActor final class CompileCache {
        /// #170: sources embed window ids, tab indices and JavaScript text,
        /// so distinct sources are unbounded; a long-lived daemon kept every
        /// one. The least recently used handle is evicted past this capacity.
        nonisolated static let defaultCapacity = 256

        // The cache owns each entry. Touching one does not mutate the
        // dictionary or update its independently readable count.
        private final class Entry {
            let script: NSAppleScript
            var lastUse: UInt64
            init(script: NSAppleScript, lastUse: UInt64) {
                self.script = script
                self.lastUse = lastUse
            }
        }
        private let capacity: Int
        /// Keyed by the source's UTF-8 bytes: `String` equality treats canonically equivalent text
        /// (an NFC and an NFD spelling of the same literal) as equal, and the cache would then run one
        /// request's compiled script for another's, though NSAppleScript tells the two apart.
        private var cache: [[UInt8]: Entry] = [:] { didSet { count.set(cache.count) } }

        /// The number of handles, for a reader that must not wait for a script that is running here (`daemon status`).
        nonisolated let count = Count()

        final class Count: @unchecked Sendable {
            private let lock = NSLock()
            private var number = 0, most = 0
            var value: Int { lock.withLock { number } }
            /// The highest that it has been.
            var highest: Int { lock.withLock { most } }
            fileprivate func set(_ new: Int) { lock.withLock { number = new; most = max(most, new) } }
        }

        private var useClock: UInt64 = 0

        // No NSAppleScript work occurs until an isolated method is called.
        nonisolated init(capacity: Int = CompileCache.defaultCapacity) {
            self.capacity = max(1, capacity)
        }

        /// Ensure `source` is compiled and cached. Idempotent: repeated calls
        /// with the same source string re-use the cached `NSAppleScript`.
        /// Throws `.compilationFailed` if AppleScript rejects the source.
        func compile(source: String) throws {
            _ = try compiledLocked(for: source)
        }

        /// Compile (cached) and execute the script, returning a Sendable
        /// snapshot of the result descriptor. With `renderSourceForm`, the snapshot also carries
        /// the result in AppleScript source form (#355).
        func execute(source: String, renderSourceForm: Bool = false) throws -> ExecutionResult {
            let script = try compiledLocked(for: source)
            // Here and not in the callers: they wait for the main thread, and another request's script can hold it.
            // After the compilation, which takes its time too.
            try DaemonRequestContext.checkStillWanted()
            return try PerformanceTrace.span(.daemonExecute) {
                var errorInfo: NSDictionary?
                let descriptor = script.executeAndReturnError(&errorInfo)
                if let info = errorInfo {
                    throw Error.executionFailed(Self.describe(info))
                }
                return ExecutionResult(descriptor: descriptor, renderSourceForm: renderSourceForm)
            }
        }

        /// The error text `osascript` would print: the message, then the
        /// AppleScript error number in parentheses (#218). NSAppleScript keeps
        /// the number in a separate key and localizes the message, so without
        /// it `isTargetDangleError` and the not-found translation cannot
        /// classify a daemon-path error.
        nonisolated static func describe(_ info: NSDictionary) -> String {
            let number = (info["NSAppleScriptErrorNumber"] as? NSNumber)?.intValue
            guard let message = info["NSAppleScriptErrorMessage"] as? String else {
                return number.map { "AppleScript error (\($0))" } ?? String(describing: info)
            }
            return number.map { "\(message) (\($0))" } ?? message
        }

        /// Number of compiled handles currently cached.
        var cacheCount: Int { cache.count }

        /// Whether a given source string has been compiled and cached.
        func contains(source: String) -> Bool {
            cache[Array(source.utf8)] != nil
        }

        /// Before the insertion, so that the count is never above the capacity.
        private func makeRoomForOne() {
            while cache.count >= capacity,
                  let oldest = cache.min(by: { $0.value.lastUse < $1.value.lastUse })?.key {
                cache.removeValue(forKey: oldest)
            }
        }

        // MARK: - Actor-isolated helpers

        private func compiledLocked(for source: String) throws -> NSAppleScript {
            useClock &+= 1
            let key = Array(source.utf8)
            if let existing = cache[key] {
                existing.lastUse = useClock
                return PerformanceTrace.span(.daemonCacheHit) { existing.script }
            }
            return try PerformanceTrace.span(.daemonCompile) {
                guard let script = NSAppleScript(source: source) else {
                    throw Error.compilationFailed("NSAppleScript init returned nil")
                }
                var errorInfo: NSDictionary?
                if !script.compileAndReturnError(&errorInfo) {
                    throw Error.compilationFailed(errorInfo.map(Self.describe) ?? "compilation failed")
                }
                makeRoomForOne()
                cache[key] = Entry(script: script, lastUse: useClock)
                return script
            }
        }
    }
}
