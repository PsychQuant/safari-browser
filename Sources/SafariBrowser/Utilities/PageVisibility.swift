import Foundation

/// Whether a page is drawn (`document.visibilityState`, #321). WebKit stops drawing a page whose tab is not the
/// current one, whose window is covered completely, or whose display sleeps; a site that loads as it draws then waits.
enum PageVisibility: String, Sendable {
    case visible, hidden
    /// Not read: no answer in time, JavaScript from Apple Events not allowed, or a dialog on the window.
    case unknown

    init(state: some StringProtocol) { self = state == "visible" ? .visible : state == "hidden" ? .hidden : .unknown }

    static let warning = """
        Warning: the page is hidden: its tab is not the current one, its window is covered completely, or the display \
        sleeps. A page that loads as it is drawn does not go on until it can be seen.
        """
}

/// Installed by a command that reads a page; `SafariBridge` then asks for the visibility in the same AppleScript as
/// the read, without a process more. The page being hidden is said once for a command, on stderr.
final class PageVisibilityWatch: @unchecked Sendable {
    @TaskLocal static var current: PageVisibilityWatch?
    /// Test seam for the warning.
    @TaskLocal static var warn: @Sendable (String) -> Void = TargetOptions.stderrWarnWriter

    private let lock = NSLock()
    private var seen: PageVisibility?
    private var warned = false
    private var framed = false, apart = false, ref: String?

    static func reading<T>(_ body: () async throws -> T) async rethrows -> T {
        try await $current.withValue(PageVisibilityWatch()) { try await body() }
    }

    /// The state the page gave last, whatever could not be read since; `wait` names it at its timeout.
    var last: PageVisibility { lock.withLock { seen ?? .unknown } }
    var asks: Bool { lock.withLock { seen == nil && !apart } }
    /// Where the page was read last, as AppleScript names it.
    var place: String? {
        get { lock.withLock { ref } }
        set { lock.withLock { ref = newValue } }
    }
    /// The answer of this command is always a number, which cannot carry the state: it is not asked along with it.
    func asksApartOnly() { lock.withLock { apart = true } }

    func note(_ state: PageVisibility) {
        let warns = lock.withLock {
            if state != .unknown || seen == nil { seen = state }
            guard state == .hidden, !warned else { return false }
            warned = true
            return true
        }
        if warns { Self.warn(PageVisibility.warning + "\n") }
    }

    /// A number comes back without the state (a prefix would change how it is printed), so it is asked for by itself,
    /// at the place that was read, and only the page that was read answers: it has the mark that the read left (#467).
    /// An answer that did carry a state, known or not, is not asked for again.
    static func askApart() async {
        guard let watch = current, !watch.lock.withLock({ watch.framed }), let place = watch.place else { return }
        watch.note(PageVisibility(state: await SafariBridge.readVisibility(in: place, asking: markedQuestion, address: false).state))
    }

    /// One name for all calls, so that the scripts stay the same for the daemon's cache; two calls at once on a page can
    /// cost one of them its answer. It has the form of a result slot, whose sweep removes one that was left behind.
    private static let markRef = "window.\(ResultSlot.keyPrefix)visibility"
    /// JavaScript that a read runs behind itself when its answer is not a text.
    static let leaveMark = "try { \(markRef) = { u: \(ResultSlot.stampExpression) }; } catch (x) {}"
    /// Answers for a page that was marked in the last ten seconds, and takes the mark away.
    static let markedQuestion = """
        (function(){ try { var s = \(markRef), q = \(ResultSlot.stampExpression); delete \(markRef); \
        return s && q - s.u >= 0 && q - s.u < 10000 ? document.visibilityState : ''; } catch (x) { return ''; } })()
        """

    // MARK: - the AppleScript half

    private static let mark = "SBV:"
    private static let separator: Character = "\u{1D}"

    /// The seconds a read may have taken and still be followed by the question. The question and the look at the
    /// address behind it take at most 2 seconds each, and a script gets 15 seconds from a daemon (30 without one):
    /// what was read is not put at risk (#467).
    static let askedWithinSeconds = 8

    /// `_s` is when the script begins. Everything that Safari is asked comes after it: it can take seconds to say where
    /// the page is, and they count (#541).
    static let clockStatement = "set _s to current date"

    /// Before a read, and before a check that it relies on: `_a` is the address of the page ("" when there is none).
    /// `_u` is that address already in a script that captures it.
    static func addressStatement(in ref: String, captured: Bool) -> String {
        captured ? "set _a to _u" : """
            set _a to ""
                try
                    set _a to URL of \(ref)
                    if _a is missing value then set _a to ""
                end try
            """
    }

    /// Puts the state of `ref` into `_v`; "" when it cannot be read or is no text, when the read took long, and when the
    /// address is not the one of `addressStatement`: the page that answered is not known to be the one that was read then.
    /// It comes after the read of the page, so nothing is put between a check of the target and the code that relies on it.
    /// A page can replace the property, so only the two known words get into the reply: anything else could end the prefix early.
    static func readStatement(in ref: String) -> String {
        """
        set _v to ""
            try
                set _d to (current date) - _s
                if _d is not less than 0 and _d is not greater than \(askedWithinSeconds) and _a is not "" then
                    with timeout of 2 seconds
                        set _v to do JavaScript "document.visibilityState" in \(ref)
                        considering case
                            if (_v is not "visible" and _v is not "hidden") or URL of \(ref) is not _a then set _v to ""
                        end considering
                    end timeout
                end if
            on error
                set _v to ""
            end try
        """
    }

    /// What goes in front of a text reply. The daemon trims whitespace from both ends of a reply: the space tells
    /// whether that happened, so that the text behind the prefix can be given back trimmed as it would have been.
    static let replyPrefix = "\" \(mark)\" & _v & (character id 29)"

    /// Returns `_r`, behind the state of `ref` when it is a text. Anything else goes back as it was, and the page is not
    /// asked (`askApart` does). A `do JavaScript` that answered nothing leaves `_r` undefined: an empty text, as before.
    static func returnStatement(in ref: String) -> String {
        """
        try
                set _text to class of _r is text
            on error
                set _r to ""
                set _text to true
            end try
            if _text then
                \(readStatement(in: ref))
                set _r to \(replyPrefix) & _r
            end if
            return _r
        """
    }

    /// Takes the prefix off and keeps the state. A reply without the prefix is returned as it is.
    func take(_ reply: String) -> String {
        let trimmed = reply.unicodeScalars.first != " "
        let framed = reply.unicodeScalars.dropFirst(trimmed ? 0 : 1)
        guard framed.starts(with: Self.mark.unicodeScalars) else { return reply }
        let rest = framed.dropFirst(Self.mark.unicodeScalars.count)
        guard let end = rest.firstIndex(of: Self.separator.unicodeScalars.first!) else { return reply }
        lock.withLock { self.framed = true }
        note(PageVisibility(state: String(String.UnicodeScalarView(rest[..<end]))))
        let text = rest[rest.index(after: end)...]
        return String(String.UnicodeScalarView(trimmed ? text.drop { CharacterSet.whitespacesAndNewlines.contains($0) } : text))
    }
}

extension PageVisibility {
    /// The state of each listed tab. A tab that is not the current one of its window is hidden without asking; the
    /// current tabs are asked together, except in a window that is not known to be free of a dialog: a page held by
    /// one does not answer.
    static func states(of documents: [SafariBridge.DocumentInfo], observation: WindowDialogObservation) async -> [PageVisibility] {
        let hasCurrent = Set(documents.filter(\.isCurrent).map(\.window))
        let asked = documents.filter { $0.isCurrent && observation.status(for: $0.windowID).state == .clear }
            .compactMap { doc in doc.windowID.map { (window: $0, tab: doc.tabInWindow) } }
        let answers = await ask(asked)
        return documents.map { doc in
            guard let id = doc.windowID else { return .unknown }
            guard doc.isCurrent else { return hasCurrent.contains(doc.window) ? .hidden : .unknown }
            // Another tab can have that number by now: the state is that of the listed tab only at its address (#467).
            // Of a tab without an address it cannot be told.
            guard let answer = answers[id], !doc.url.isEmpty, answer.url == doc.url else { return .unknown }
            return answer.state
        }
    }

    /// One AppleScript for all windows, at most one second for each Apple event. From 5 seconds on, or when the clock
    /// was put back, no other window is asked: the four events of the last window end before the 10 seconds of the script do,
    /// and the answers there are come back. A window whose current tab is another by now is left out.
    /// Each answer is `<window>:<state> GS <address> RS`; an address has no control characters.
    static func script(_ tabs: [(window: Int, tab: Int)]) -> String {
        """
        set _out to ""
        set _last to current date
        set _end to _last + 5
        tell application "Safari"
            repeat with _p in {\(tabs.map { "{\($0.window), \($0.tab)}" }.joined(separator: ", "))}
                set _now to current date
                if _now is not less than _end or _now is less than _last then exit repeat
                set _last to _now
                try
                    with timeout of 1 second
                        set _w to window id (item 1 of _p)
                        if (index of current tab of _w) is (item 2 of _p) then
                            set _v to do JavaScript "document.visibilityState" in tab (item 2 of _p) of _w
                            set _u to URL of tab (item 2 of _p) of _w
                            if _u is missing value then set _u to ""
                            if _v is "visible" or _v is "hidden" then set _out to _out & (item 1 of _p) & ":" & _v & (character id 29) & _u & (character id 30)
                        end if
                    end timeout
                end try
            end repeat
        end tell
        return _out
        """
    }

    private static func ask(_ tabs: [(window: Int, tab: Int)]) async -> [Int: (state: PageVisibility, url: String)] {
        guard !tabs.isEmpty,
              let reply = try? await SafariBridge.runAppleScript(script(tabs), timeout: 10) else { return [:] }
        var states: [Int: (state: PageVisibility, url: String)] = [:]
        for part in reply.split(separator: "\u{1E}") {
            let halves = part.split(separator: "\u{1D}", maxSplits: 1, omittingEmptySubsequences: false)
            let fields = halves[0].split(separator: ":")
            if halves.count == 2, fields.count == 2, let window = Int(fields[0]) {
                states[window] = (PageVisibility(state: fields[1]), String(halves[1]))
            }
        }
        return states
    }
}
