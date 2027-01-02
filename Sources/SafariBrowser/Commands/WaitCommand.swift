import ArgumentParser
import Foundation

struct WaitCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "wait",
        abstract: "Wait for a duration, URL pattern, or JS condition"
    )

    @Argument(help: "Milliseconds to wait (when no --for-url or --js is used)")
    var milliseconds: Int?

    // #23: renamed from --url to --for-url. The old `--url` now belongs to
    // TargetOptions and means "target the document whose URL contains <x>",
    // not "wait until the URL contains <x>". Breaking change — see CHANGELOG.
    @Option(name: .long, help: "Wait until the URL contains this pattern")
    var forUrl: String?

    @Option(name: .long, help: "Wait until this JS expression is truthy")
    var js: String?

    @Option(name: .long, help: ArgumentHelp("Timeout in milliseconds (default: 30000)",
        discussion: "Bounds when a poll after the first may start, not how long the command takes: resolving the target and a poll that has started are not cut short by --timeout, and the first poll runs even when resolution used up the timeout, so the command can end later than --timeout. For a hard limit, run the command under an external timeout."))
    var timeout: Int = 30000

    @Option(name: .long, help: "Interval in milliseconds for --for-url only (100...500, default 500). Shorter intervals increase Safari traffic.")
    var pollMs: Int?

    // #182: randomized wait. One duration is drawn from a Cauchy distribution
    // doubly truncated to [--min, --max]; --median is the median of the
    // truncated distribution. See TruncatedCauchy for why this truncates
    // instead of clamping.
    @Option(name: .long, help: "Wait for a randomized duration drawn from this distribution (supported: cauchy). --max is the only cap; --timeout does not apply")
    var jitter: JitterDistribution?

    @Option(name: .customLong("min"), help: "Jitter lower bound in milliseconds (default: 2000)")
    var jitterMin: Double?

    @Option(name: .customLong("max"), help: "Jitter upper bound in milliseconds (default: 60000)")
    var jitterMax: Double?

    @Option(name: .customLong("median"), help: "Median of the truncated jitter distribution in milliseconds (default: 3000)")
    var jitterMedian: Double?

    @Option(name: .customLong("scale"), help: "Cauchy scale in milliseconds (default: 0.8 × the distance from --median to the nearer bound; 800 for the default bounds)")
    var jitterScale: Double?

    // #186: a typo such as --max 600000000 (about a week) would otherwise be
    // accepted, and the heavy tail makes a long draw a matter of time.
    @Flag(name: .customLong("allow-long-wait"), help: "Allow a jitter --max above one hour (3600000 ms)")
    var allowLongWait = false

    /// The largest `--max` accepted without `--allow-long-wait`.
    static let longJitterMaxMilliseconds = 3_600_000.0

    // #182 verify R1: every `wait` is its own process, so a seed cannot carry a
    // sequence across calls — the same seed always yields the same single draw.
    // Using it between steps of a script reinstates a fixed interval, which is
    // exactly what --jitter exists to remove. Testing and debugging only.
    @Option(name: .long, help: "Testing only: fixes this call's draw. The same seed always gives the same delay, so do not use it to pace a script")
    var seed: UInt64?

    @OptionGroup var target: TargetOptions

    enum JitterDistribution: String, ExpressibleByArgument, CaseIterable {
        case cauchy
    }

    /// The truncated distribution described by the jitter options, with defaults filled in.
    func jitterDistribution() throws -> TruncatedCauchy {
        try TruncatedCauchy(
            min: jitterMin ?? TruncatedCauchy.defaultMin,
            max: jitterMax ?? TruncatedCauchy.defaultMax,
            median: jitterMedian ?? TruncatedCauchy.defaultMedian,
            scale: jitterScale
        )
    }

    private var hasJitterParameter: Bool {
        jitterMin != nil || jitterMax != nil || jitterMedian != nil || jitterScale != nil || seed != nil || allowLongWait
    }

    private func validateJitter() throws {
        guard jitter != nil else {
            if hasJitterParameter {
                throw ValidationError("--min, --max, --median, --scale, --seed and --allow-long-wait require --jitter cauchy")
            }
            return
        }
        if milliseconds != nil || forUrl != nil || js != nil {
            throw ValidationError("--jitter cannot be combined with positional milliseconds, --for-url, or --js")
        }
        let distribution = try jitterDistribution()
        _ = try JitterNanosecondRange(min: distribution.min, max: distribution.max)
        // After the representability check: an unrepresentable --max is an
        // error whatever the flags; a long one only needs an explicit opt-in.
        if distribution.max > Self.longJitterMaxMilliseconds && !allowLongWait {
            throw ValidationError(
                "--max \(Int(distribution.max.rounded(.up))) ms is over one hour; a single jittered wait can last "
                    + "that long. Pass --allow-long-wait if that is intended"
            )
        }
    }

    func validate() throws {
        if let pollMs {
            guard forUrl != nil, js == nil, jitter == nil, milliseconds == nil, (100...500).contains(pollMs) else {
                throw ValidationError("--poll-ms requires --for-url alone and a value from 100 to 500")
            }
        }
        try validateJitter()
        // #481: an unset shell variable gives them, and neither says what to wait for.
        for (flag, value) in [("--js", js), ("--for-url", forUrl)] {
            if let value, value.allSatisfy(\.isWhitespace) { throw ValidationError("\(flag) is empty: it does not say what to wait for") }
        }
        if milliseconds == nil && forUrl == nil && js == nil && jitter == nil {
            // #23 verify R1 finding: detect the rename trap. Users running
            // old `wait --url <pattern>` syntax parse --url as a targeting
            // flag (not a wait predicate) and hit this validate() with a
            // cryptic "Provide milliseconds..." error. If target.url is
            // the ONLY thing they set, they almost certainly meant the old
            // wait-for-URL semantic — point them at --for-url explicitly.
            if let pattern = target.url, target.window == nil, target.windowID == nil, target.tab == nil, target.document == nil {
                throw ValidationError(
                    "`wait --url <pattern>` was renamed to `wait --for-url <pattern>` in #23 — `--url` is now a global targeting flag. Retry as `safari-browser wait --for-url \"\(pattern)\"` (see CHANGELOG)."
                )
            }
            throw ValidationError("Provide milliseconds, --for-url, --js, or --jitter cauchy")
        }
    }

    /// How long the arguments of a `wait` sleep when they are a plain delay: one argument, of the digits 0 to 9 only,
    /// that is a valid number of milliseconds. Such a wait asks nothing of Safari or of macOS, so it needs no permission
    /// (`OwnGrant`), and `exec` can perform it itself (`SubprocessStepDispatcher`). nil for every other wait.
    static func plainDelay(_ arguments: [String]) -> UInt64? {
        guard arguments.count == 1, arguments[0].utf8.allSatisfy({ (48...57).contains($0) }),
              let milliseconds = Int(arguments[0]) else { return nil }
        return try? nanoseconds(forMilliseconds: milliseconds)
    }

    static func nanoseconds(forMilliseconds milliseconds: Int) throws -> UInt64 {
        guard milliseconds >= 0 else {
            throw ValidationError("Milliseconds must be non-negative, got \(milliseconds)")
        }
        let converted = UInt64(milliseconds).multipliedReportingOverflow(by: 1_000_000)
        guard !converted.overflow else {
            throw ValidationError("Milliseconds exceed the maximum representable wait of \(UInt64.max / 1_000_000), got \(milliseconds)")
        }
        return converted.partialValue
    }

    /// Quantizes continuous milliseconds to the nearest *interior* clock tick.
    /// It never changes the sampler's continuous draw or admits an endpoint.
    struct JitterNanosecondRange {
        let minMilliseconds: Double
        let maxMilliseconds: Double
        let lower: UInt64
        let upper: UInt64

        init(min: Double, max: Double) throws {
            guard min.isFinite, max.isFinite, min >= 0, min < max else {
                throw ValidationError("Jitter bounds must be finite and satisfy 0 <= min < max")
            }
            // Preserve the existing #153 whole-millisecond upper-bound guard.
            let ceiling = max.rounded(.up)
            guard ceiling < Double(Int.max), let whole = Int(exactly: ceiling) else {
                throw ValidationError("--max \(max) exceeds the maximum representable wait")
            }
            _ = try WaitCommand.nanoseconds(forMilliseconds: whole)
            let minimum = try Self.parts(min)
            let maximum = try Self.parts(max)
            let first = minimum.floor.addingReportingOverflow(1)
            let last = maximum.ceil.subtractingReportingOverflow(1)
            guard !first.overflow, !last.overflow, first.partialValue < last.partialValue else {
                throw ValidationError("Jitter bounds must contain at least two integer nanosecond durations strictly inside (min, max)")
            }
            minMilliseconds = min
            maxMilliseconds = max
            lower = first.partialValue
            upper = last.partialValue
        }

        func nanoseconds(for milliseconds: Double) throws -> UInt64 {
            guard milliseconds.isFinite, milliseconds > minMilliseconds, milliseconds < maxMilliseconds else {
                throw ValidationError("Jitter draw must be finite and strictly inside (min, max)")
            }
            let rounded = try Self.parts(milliseconds).nearest
            // Only clock quantization is restricted to the legal ticks. No
            // out-of-bounds Cauchy draw is silently clamped to a configured bound.
            return Swift.min(upper, Swift.max(lower, rounded))
        }

        private static func parts(_ milliseconds: Double) throws -> (floor: UInt64, ceil: UInt64, nearest: UInt64) {
            guard milliseconds.isFinite, milliseconds >= 0,
                  let whole = UInt64(exactly: milliseconds.rounded(.down)) else {
                throw ValidationError("Jitter duration cannot be represented in nanoseconds")
            }
            let base = whole.multipliedReportingOverflow(by: 1_000_000)
            guard !base.overflow else {
                throw ValidationError("Jitter duration exceeds the maximum representable wait")
            }
            // Multiplying the complete Double would lose low integer bits for
            // large waits. Split first; the fractional product is at most 1e6.
            let fraction = milliseconds - Double(whole)
            let product = fraction * 1_000_000
            // Fused multiply-add recovers the product's rounding error. This
            // distinguishes a true integer/half tick from a rounded one, even
            // immediately beside a bound (e.g. (1 / 128).nextDown milliseconds).
            let error = (-product).addingProduct(fraction, 1_000_000)
            let floorProduct = product.rounded(.down)
            var floor = floorProduct
            var ceil = product.rounded(.up)
            var nearest = product.rounded(.toNearestOrAwayFromZero)
            if product == floorProduct {
                if error < 0 { floor -= 1 }
                if error > 0 { ceil += 1 }
            } else if product - floorProduct == 0.5, error < 0 {
                nearest = floorProduct
            }
            func combined(_ offset: Double) throws -> UInt64 {
                guard let integer = UInt64(exactly: offset) else {
                    throw ValidationError("Jitter duration cannot be represented in nanoseconds")
                }
                let sum = base.partialValue.addingReportingOverflow(integer)
                guard !sum.overflow else {
                    throw ValidationError("Jitter duration exceeds the maximum representable wait")
                }
                return sum.partialValue
            }
            return try (combined(floor), combined(ceil), combined(nearest))
        }
    }

    /// The single jitter duration this invocation sleeps for, in milliseconds.
    func drawJitterMilliseconds() throws -> Double {
        try drawJitterMilliseconds(from: jitterDistribution())
    }

    private func drawJitterMilliseconds(from distribution: TruncatedCauchy) throws -> Double {
        if let seed {
            var generator = SplitMix64(seed: seed)
            return try distribution.sample(using: &generator)
        }
        var generator = SystemRandomNumberGenerator()
        return try distribution.sample(using: &generator)
    }

    func run() async throws {
        try await run(sleep: { try await Task.sleep(nanoseconds: $0) })
    }

    /// Keep the real sleep argument observable without relying on scheduler timing. `now` is the
    /// clock the deadline is read from: a test that advances it by what `sleep` is asked for gets
    /// an exact, scheduler-independent record of the sleeps (#221).
    func run(sleep: (UInt64) async throws -> Void, now: () -> Date = { Date() }) async throws {
        if jitter != nil {
            let distribution = try jitterDistribution()
            let range = try JitterNanosecondRange(min: distribution.min, max: distribution.max)
            if let warning = distribution.nearlyFixedWarning {
                FileHandle.standardError.write(Data((warning + "\n").utf8))
            }
            let drawn = try drawJitterMilliseconds(from: distribution)
            try await sleep(range.nanoseconds(for: drawn))
        } else if let forUrl {
            try await BackgroundTabs.check(target, for: .reads)
            try await waitForURL(pattern: forUrl, sleep: sleep, now: now)
        } else if let js {
            try await BackgroundTabs.check(target, for: .changes) // it runs the caller's code, as `js` does
            try await PageVisibilityWatch.reading { try await waitForJS(expression: js, sleep: sleep, now: now) }
        } else if let milliseconds {
            let duration = try Self.nanoseconds(forMilliseconds: milliseconds)
            try await sleep(duration)
        }
    }

    /// #168: resolve the target once, before the first poll. Re-resolving on
    /// every 500 ms poll cost one full window/tab enumeration per poll for a
    /// `--url` target, and it defeated the command's purpose: waiting for a
    /// navigation away from the URL the target was named by failed on the next
    /// poll, because the old URL no longer matched anything. Anchored the same
    /// way `js` is (#180): a `--url` / `--document` target is pinned to its tab
    /// by window id, and the default target / `--window N` to the window's
    /// current tab. Resolution time counts against `--timeout` but is not
    /// interrupted by it. The multi-match warning (#59) fires once, at this
    /// single resolution. A URL-pattern target also returns its window's tab
    /// URLs from the resolving enumeration, the baseline `WaitURLAnchor`
    /// follows the tab from (verify R2).
    ///
    /// #480: when Safari gives no id for the window, the resolved target is a bare window number. It says neither which
    /// tab was meant nor whose window it is once the order of the windows changes, so a target that names a tab (by its
    /// URL or its place) or a profile is refused. What is left is the current tab of a window, read afresh each time.
    private func resolveOnce() async throws -> Watched {
        let (initial, firstMatch, warnWriter) = target.resolveWithFirstMatch()
        let profile = target.resolveProfile()
        if case .urlMatch(let matcher) = initial {
            let (anchored, urls) = try await SafariBridge.resolveURLTargetWithWindowURLs(
                initial, firstMatch: firstMatch, warnWriter: warnWriter, profile: profile)
            guard case .resolvedTab(let windowID, let tab, _, _) = anchored, let urls else {
                throw SafariBrowserError.windowCannotBeFollowed(target: "the tab matching \(matcher.description)")
            }
            guard let anchor = WaitURLAnchor(following: tab, in: urls) else {
                throw SafariBrowserError.anchoredTargetChanged(target: Self.describe(initial, anchored))
            }
            return Watched(original: initial, target: anchored, profile: profile, matcher: matcher,
                           tab: (windowID, anchor))
        }
        let anchored: SafariBridge.TargetDocument
        switch initial {
        case .documentIndex,
             .windowTab where !(profile ?? "").isEmpty:
            // One lookup. For a document `resolveToAnchoredTarget` looks the window number it got up once more, and the
            // windows can have changed places by then.
            anchored = try await SafariBridge.resolveToConcreteTarget(
                initial, firstMatch: firstMatch, warnWriter: warnWriter, profile: profile)
        default:
            anchored = try await SafariBridge.resolveToAnchoredTarget(
                initial, firstMatch: firstMatch, warnWriter: warnWriter, profile: profile)
        }
        switch anchored {
        case .windowIndex, .windowTab:
            let within = (profile ?? "").isEmpty ? "" : " in the profile \"\(profile ?? "")\""
            switch initial {
            case .windowTab(let window, let tab):
                throw SafariBrowserError.windowCannotBeFollowed(target: "window \(window) tab \(tab)" + within)
            case .documentIndex(let n):
                throw SafariBrowserError.windowCannotBeFollowed(target: "document \(n)" + within)
            case .windowIndex(let n) where !within.isEmpty:
                throw SafariBrowserError.windowCannotBeFollowed(target: "window \(n)" + within)
            case _ where !within.isEmpty:
                throw SafariBrowserError.windowCannotBeFollowed(target: "the front window" + within)
            default:
                target.noteUnreadWindow(initial)
                return Watched(original: initial, target: initial, profile: nil, matcher: nil, tab: nil)
            }
        case .resolvedTab(let windowID, let tab, _, _):
            return Watched(original: initial, target: anchored, profile: profile, matcher: nil,
                           tab: (windowID, WaitURLAnchor(position: tab)))
        default:
            return Watched(original: initial, target: anchored, profile: profile, matcher: nil, tab: nil)
        }
    }

    /// What the polls read.
    private struct Watched {
        /// The target as the user gave it, and what each poll reads when `tab` is nil.
        let original: SafariBridge.TargetDocument
        let target: SafariBridge.TargetDocument
        let profile: String?
        /// The pattern of a target named by its URL.
        let matcher: SafariBridge.UrlMatcher?
        /// A tab of a window with an id: followed by its URL when it was named by one, else read at its position.
        var tab: (windowID: Int, anchor: WaitURLAnchor)?
        /// Whether a poll read the target.
        var wasRead = false
        /// The address that was read last.
        var address: String?

        var changed: SafariBrowserError { .anchoredTargetChanged(target: WaitCommand.describe(original, target)) }

        /// The error for a poll that failed. A window that is read by its number, without an id, and is gone after it
        /// was read is a lost target: the general error would list the tabs of every profile.
        func failure(_ error: SafariBrowserError) -> SafariBrowserError {
            if wasRead, case .windowIndex = target {
                if case .documentNotFound = error { return changed }
                if SafariBridge.isTargetDangleError(error) { return changed }
            }
            return JSCommand.anchoredFailure(error, original: original, anchored: target)
        }

        /// Where the page is, for the question whether it is hidden.
        var place: SafariBridge.TargetDocument {
            tab.map { .resolvedTab(windowID: $0.windowID, tabInWindow: $0.anchor.tab, rematch: nil, profile: nil) } ?? target
        }

        /// The URL the tab shows now, and the tab it is in. Any loss of the tab is the target-changed error.
        mutating func currentURL() async throws -> String? {
            guard var tab else { return nil }
            // Each window read probes for a blocking dialog first, as every other URL read does.
            BlockingDialogGate.shared.check(.id(tab.windowID))
            do {
                let url = try tab.anchor.url(in: await SafariBridge.tabURLs(windowID: tab.windowID))
                self.tab = tab
                address = url
                return url
            } catch is WaitURLAnchor.Changed {
                throw changed
            } catch let error as SafariBrowserError where SafariBridge.isTargetDangleError(error) {
                throw changed
            }
        }
    }

    private func waitForURL(pattern: String, sleep: (UInt64) async throws -> Void, now: () -> Date) async throws {
        let deadline = now().addingTimeInterval(Double(timeout) / 1000.0)
        // #168 verify R1/R2: `getCurrentURL` on a bare `tab T of window id W`
        // has no identity check. A tab resolved by URL pattern is followed
        // through its window's URL list (one Apple event per poll); a tab named
        // by position is read at that position; the anchored current tab is
        // read with the current-tab check.
        var watched = try await resolveOnce()
        // #321: the address does not depend on drawing, but what changes it may: a page that goes on once it is drawn.
        try await pollUntilDeadline(deadline, sleep: sleep, now: now, interval: Double(pollMs ?? 500) / 1000, state: { await Self.visibility(of: watched) }) {
            if let url = try await watched.currentURL() { return url.contains(pattern) }
            do {
                // The default target and `--window N` come here: the current-tab
                // check and the dialog probe are `getCurrentURL`'s anchored-tab
                // branch, pinned by `testWaitForURLOnTheDefaultTargetFailsClosed…`
                // and `testURLWaitsKeepProbingForABlockingDialog`.
                let url = try await SafariBridge.getCurrentURL(
                    target: watched.target, warnWriter: nil, profile: watched.profile)
                watched.wasRead = true
                watched.address = url == "missing value" ? "" : url // what `osascript` prints for a tab without an address
                return url.contains(pattern)
            } catch let error as SafariBrowserError {
                throw watched.failure(error)
            }
        }
    }

    /// Polls, sleeping 500 ms between polls, until `satisfied` returns true or the deadline
    /// passes. The first poll runs even when resolution used up the timeout: the deadline starts
    /// before target resolution, and a resolution that used up the timeout must not turn a
    /// condition that already holds into a timeout (#168 verify R1). So `--timeout 0` polls
    /// once, where it used to time out without polling.
    /// Neither resolution nor a poll is interrupted at the deadline (#221): `--timeout`
    /// bounds when a poll after the first may *start*, and the wait never asks to sleep past the
    /// deadline.
    ///
    /// Why not bound each poll by the time that remains (deferred, not ruled out): the resolution
    /// and the first poll — which must run, above — cannot be bounded that way, so the command
    /// could still end after the deadline; what bounding the later polls would change is what a
    /// stall that begins mid-wait costs. It needs a timeout to be carried into the calls a
    /// poll makes, in code that other work (#189, #224, #225) is rewriting.
    ///
    /// The calls a poll makes, their own limits and what happens when one fails are not changed
    /// by this wait.
    ///
    /// `sleep` and `now` are seams: a test records what is asked for and moves the clock itself.
    private func pollUntilDeadline(
        _ deadline: Date, sleep: (UInt64) async throws -> Void, now: () -> Date,
        interval: Double = 0.5, state: () async -> PageVisibility, _ satisfied: () async throws -> Bool
    ) async throws {
        var first = true
        while first || now() < deadline {
            first = false
            if try await satisfied() { return }
            // Poll every 500 ms by default, but never ask to sleep past the deadline (#221): a sleep that runs
            // out the clock only delays the timeout it is about to report.
            let remaining = deadline.timeIntervalSince(now())
            guard remaining > 0 else { break }
            try await sleep(UInt64((min(interval, remaining) * 1_000_000_000).rounded(.up)))
        }
        // The timeout as it was given (#232): an integer division here reported 200 ms as 0 seconds.
        throw SafariBrowserError.timeout(
            seconds: Double(timeout) / 1000.0, pageHidden: await state() == .hidden)
    }

    /// Asked once, when a wait runs out of time without having read a state (#321): at most 2 seconds. A wait that read
    /// an address takes the answer only from a page that has it: another tab can have come to that place (#467).
    private static func visibility(of watched: Watched) async -> PageVisibility {
        let ref: String?, target = watched.place
        switch target {
        case .resolvedTab(let window, let tab, _, _), .anchoredCurrentTab(let window, let tab, _): ref = "tab \(tab) of window id \(window)"
        // By position, which is how these polls look at the page. Nothing is looked up: that has a limit of its own.
        case .frontWindow, .windowIndex, .windowID: ref = SafariBridge.resolveDocumentReference(target)
        default: ref = nil
        }
        guard let ref else { return .unknown }
        // An address that is compared with nothing is left out: a daemon logs what a script answers.
        let answer = await SafariBridge.readVisibility(in: ref, address: watched.address != nil)
        guard watched.address == nil || watched.address == answer.url else { return .unknown }
        return PageVisibility(state: answer.state)
    }

    /// The target as the user named it, for a target-changed error.
    static func describe(_ original: SafariBridge.TargetDocument, _ anchored: SafariBridge.TargetDocument) -> String {
        let position: String
        if case .resolvedTab(let windowID, let tab, _, _) = anchored {
            position = "window id \(windowID) tab \(tab) at command start"
        } else {
            position = "its position at command start"
        }
        switch original {
        case .urlMatch(let matcher): return "the tab matching \(matcher.description) (\(position))"
        case .documentIndex(let n): return "document \(n) (\(position))"
        case .windowTab(let w, let t): return "window \(w) tab \(t) (\(position))"
        case .windowIndex(let n): return "the current tab of window \(n)"
        case .windowID(let id, let t, let pinnedFrom):
            // #354 verify F4: an id an `exec --window N` step received names that N.
            let window = SafariBridge.windowIDDescription(id, tab: t, pinnedFrom: pinnedFrom)
            return t == nil ? "the current tab of \(window) (\(position))" : window
        default: return "the target tab (\(position))"
        }
    }

    private func waitForJS(expression: String, sleep: (UInt64) async throws -> Void, now: () -> Date) async throws {
        let deadline = now().addingTimeInterval(Double(timeout) / 1000.0)
        var watched = try await resolveOnce()
        var answered = false
        do {
            try await pollUntilDeadline(deadline, sleep: sleep, now: now, state: {
                guard let watch = PageVisibilityWatch.current else { return .unknown }
                // A condition that does not parse answers nothing, a state neither.
                if watch.last == .unknown { watch.note(await Self.visibility(of: watched)) }
                return watch.last
            }) {
                // #321: the page adds its visibility to the answer itself; the bridge does not ask again.
                let (result, counts) = try await PageVisibilityWatch.$current.withValue(nil) {
                    try await Self.poll(Self.pollScript(expression), in: &watched)
                }
                let parts = result.trimmingCharacters(in: .whitespacesAndNewlines)
                    .split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false)
                if parts.count > 1 { answered = true }  // the condition runs, whichever page answered
                guard counts else { return false }
                PageVisibilityWatch.current?.note(PageVisibility(state: parts.count > 1 ? parts[1] : ""))
                return parts.first == "true"
            }
        } catch SafariBrowserError.timeout(let seconds, let hidden, _) where !answered {
            // #481: Safari swallows a syntax error, so a condition that cannot run looks like one that is not met.
            throw SafariBrowserError.timeout(seconds: seconds, pageHidden: hidden, conditionUnanswered: true)
        }
    }

    /// Runs the condition once in the tab the wait watches. The answer does not count when the address of the tab
    /// changed twice while this looked.
    ///
    /// #475: a tab named by its URL is followed from poll to poll as `wait --for-url` follows it, and the wait fails
    /// when it leaves the pattern. An answer counts only when the tab showed the URL that was just read: the general
    /// JavaScript read would look the pattern up again and go on in another tab that matches, and a check of the
    /// pattern alone would accept a matching tab that slid into the place.
    private static func poll(_ script: String, in watched: inout Watched) async throws -> (answer: String, counts: Bool) {
        guard let matcher = watched.matcher else {
            do {
                let answer = try await SafariBridge.doJavaScript(
                    script, target: watched.target, warnWriter: nil, profile: watched.profile)
                watched.wasRead = true
                return (answer, true)
            } catch let error as SafariBrowserError {
                throw watched.failure(error)
            }
        }
        // The tab can move or navigate between the two reads; it is followed once more then. A page that changes its
        // address all the time is still the same tab: the next poll goes on, and fails if the tab is lost.
        var last = ""
        for _ in 1...2 {
            guard let url = try await watched.currentURL(), let tab = watched.tab, matcher.matches(url) else {
                throw watched.changed
            }
            do {
                let reply = try await SafariBridge.doJavaScript(
                    script, inTab: tab.anchor.tab, ofWindowID: tab.windowID, whileItShows: url, matcher: matcher)
                if reply.counts { return reply }
                last = reply.answer
            } catch let error as SafariBrowserError where SafariBridge.isTargetDangleError(error) {}
        }
        return (last, false)
    }

    /// Answers `true|<state>` or `|<state>`; the state is `visible`, `hidden` or nothing (#321). The condition comes
    /// first and stands at the top level: it runs as it would without the question, and no name of this script stands in
    /// front of one of the page's. Neither a condition nor a property that throws takes the other with it.
    static func pollScript(_ expression: String) -> String {
        let state = "(function(){ try { var s = document.visibilityState; return s === 'hidden' || s === 'visible' ? s : '' } catch (e) { return '' } })()"
        // The line break ends a comment at the end of the condition (#481).
        return "try { (!!(\(expression)\n) ? 'true' : '') + '|' + \(state) } catch (e) { '|' + \(state) }"
    }
}

/// #168 verify R2: which tab a `wait --for-url` reads, poll after poll.
///
/// A tab named by position (`--document N`, `--window N --tab-in-window M`)
/// is read at that position, as `js` reads it (#79); the wait fails only when
/// the position runs past the end of the window.
///
/// A tab resolved by URL pattern is followed by what its window shows, since
/// Safari has no tab id. Each poll compares the window's URLs with the
/// previous read — for the first poll, with the enumeration that resolved the
/// target, so a change between resolution and the first poll is seen like any
/// other. `last` is the URL the tab showed at the previous read:
///
/// 1. The tabs to its left are unchanged and its position still shows `last`:
///    the same tab.
/// 2. `last` was shown by no other tab and now shows in exactly one tab: the
///    tab moved there (a tab opened, closed or was dragged) without navigating.
/// 3. Its position no longer shows `last`, the tabs to its left and the tab
///    count are unchanged, and the tabs to its right did not all move one place
///    left: it navigated — the event being waited for — and its new URL
///    becomes `last`.
/// 4. Anything else fails closed: it closed, moved while navigating, or tabs
///    to its left changed while it navigated.
///
/// This is a closed list. Not detected: a tab showing the same URL opened
/// right before it (the copy is read from then on), and the tab closing while
/// a new tab opens at the same position within one poll interval.
struct WaitURLAnchor {
    struct Changed: Error {}

    private(set) var tab: Int
    /// The window's URLs at the previous read; nil for a position-only target.
    private var previous: [String]?

    /// Follow the tab at `tab` (1-based) of a window that showed `windowURLs`.
    init?(following tab: Int, in windowURLs: [String]) {
        guard tab >= 1, tab <= windowURLs.count else { return nil }
        self.tab = tab
        self.previous = windowURLs
    }

    /// Read whatever tab is at `tab` (1-based).
    init(position tab: Int) {
        self.tab = tab
        self.previous = nil
    }

    mutating func url(in urls: [String]) throws -> String {
        guard let previous else {
            guard tab >= 1, tab <= urls.count else { throw Changed() }
            return urls[tab - 1]
        }
        let i = tab - 1
        let last = previous[i]
        let leftUnchanged = urls.count > i && urls[..<i].elementsEqual(previous[..<i])
        if leftUnchanged, urls[i] == last {
            self.previous = urls
            return last
        }
        let wasUnique = previous.filter { $0 == last }.count == 1
        let shownAt = urls.indices.filter { urls[$0] == last }
        if wasUnique, shownAt.count == 1 {
            tab = shownAt[0] + 1
            self.previous = urls
            return last
        }
        // Navigation needs the count unchanged: only then is the right-shift
        // comparison in bounds (verify R3: it sliced the new list with the old
        // list's bound and trapped when the window had shrunk).
        if leftUnchanged, urls.count == previous.count {
            let rightMovedLeft = i + 1 < previous.count
                && urls[i..<(previous.count - 1)].elementsEqual(previous[(i + 1)...])
            if !rightMovedLeft, shownAt.isEmpty || !wasUnique {
                self.previous = urls
                return urls[i]
            }
        }
        throw Changed()
    }
}
