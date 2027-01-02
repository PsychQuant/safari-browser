import ArgumentParser
import Foundation
import XCTest
@testable import SafariBrowser

/// #354: a fake Safari whose window ORDER changes during a command. Windows are listed front to back; the
/// first is Safari's `window 1`. It answers the anchor reads (`set _id to id of window N` /
/// `set _id to <id>`), the enumeration, and every script that names `window id W`; any other script gets
/// `answer`. Knobs:
/// - `raiseAfterScripts = k`: after the k-th script, the LAST window is moved to the front, so every
///   position names another window from then on.
/// - `closeAfterScripts = (k, id)`: after the k-th script, window `id` closes.
/// - `withoutIDs`: the enumeration carries no window ids (records without an id).
final class PinFakeSafari: @unchecked Sendable {
    typealias Window = (id: Int, profile: String, tabs: [String])

    private let lock = NSLock()
    private var order: [Window]
    private var sent: [String] = []
    var raiseAfterScripts: Int?
    var closeAfterScripts: (count: Int, id: Int)?
    var withoutIDs = false
    var answer = "OK"
    /// After the k-th script, the last tab of window `id` closes (the window stays open).
    var dropLastTabAfterScripts: (count: Int, id: Int)?
    /// Thrown by every enumeration (a stuck or failing Safari).
    var enumerationError: Error?
    /// When set, enumerations before the k-th answer and `enumerationError` is thrown from the k-th on.
    var enumerationErrorFrom: Int?
    /// When set, only the first k enumerations throw `enumerationError`; later ones answer.
    var enumerationErrorCount: Int?
    private var enumerations = 0
    /// Thrown by the position read of a window id (`get index of window id W`): a Safari that does not answer it.
    var indexReadError: Error?
    /// When set, the position read of a window id answers this text instead of the window's position (#377).
    var indexAnswer: String?
    /// Scripts that `isAnchor`-style reads answer with this error instead (an anchor query that does not answer).
    var anchorError: Error?
    /// When set, only the first k anchor reads fail with `anchorError`; later ones answer.
    var anchorErrorCount: Int?
    private var anchorFailures = 0

    /// Window 1 = id 4711 (Home, three tabs), window 2 = id 5822 (Work, two tabs), window 3 = id 6933 (Work, one tab).
    static let threeWindows: [Window] = [
        (4711, "Home", ["https://home.example/1", "https://home.example/2", "https://home.example/3"]),
        (5822, "Work", ["https://work.example/a1", "https://work.example/a2"]),
        (6933, "Work", ["https://work.example/b1"]),
    ]

    init(windows: [Window] = PinFakeSafari.threeWindows) { order = windows }

    var scripts: [String] { lock.withLock { sent } }
    var transcript: String { scripts.joined(separator: "\n---\n") }

    private var probeCount = 0
    /// How many dialog probes the commands asked for.
    var probes: Int { lock.withLock { probeCount } }
    /// What the commands wrote to stderr through the request context (notes, warnings).
    var diagnostics: [String] { context.diagnostics }
    private lazy var context = DaemonRequestContext(probe: { [unowned self] _ in
        self.lock.withLock { self.probeCount += 1 }
        return .clear
    }, environment: [:])

    func drive<T>(_ body: () async throws -> T) async throws -> T {
        let context = lock.withLock { self.context }
        return try await DaemonRequestContext.$current.withValue(context) {
            try await WindowDialogObservation.$provider.withValue({ WindowDialogObservation.unavailable(reason: "test") }) {
                try await DaemonRequestContext.$appleScriptRunner.withValue({ try self.respond($0) }) {
                    try await body()
                }
            }
        }
    }

    /// Runs a parsed command against the fake; an error the command throws is returned, not thrown.
    @discardableResult
    func run<C: AsyncParsableCommand>(_ type: C.Type, _ args: [String]) async -> Error? {
        do {
            var command = try C.parse(args)
            try await drive { try await command.run() }
            return nil
        } catch {
            return error
        }
    }

    private static let positional = try! NSRegularExpression(pattern: #"of window ([0-9]+)"#)

    private static func int(after marker: String, in text: String) -> Int? {
        guard let range = text.range(of: marker) else { return nil }
        let digits = text[range.upperBound...].prefix { $0.isNumber }
        return Int(digits)
    }

    private static func notFound(_ what: String) -> SafariBrowserError {
        .appleScriptFailed("execution error: Can’t get \(what). (-1728)")
    }

    /// The tab that a window says it shows when it is asked alone.
    var shownTab = 1
    /// How often it does not answer that.
    var anchorSilences = 0

    func respond(_ script: String) throws -> String {
        let (windows, count) = lock.withLock { () -> ([Window], Int) in
            sent.append(script)
            return (order, sent.count)
        }
        defer { afterScript(count) }

        if script.contains("set windowCount to count of windows") {
            let nth = lock.withLock { () -> Int in enumerations += 1; return enumerations }
            if let enumerationError, nth >= (enumerationErrorFrom ?? 1), enumerationErrorCount.map({ nth <= $0 }) ?? true {
                throw enumerationError
            }
            return FakeEnumeration.sourceForm(windows.map {
                .titledTabs(id: withoutIDs || $0.id < 0 ? nil : $0.id, profile: $0.profile, urls: $0.tabs)
            })
        }
        if script == WindowChoice.idsScript { return "ids:" + windows.map { "\($0.id)," }.joined() }
        if script.contains("set _id to "), let anchorError {
            let fails = lock.withLock { () -> Bool in
                anchorFailures += 1
                return anchorErrorCount.map { anchorFailures <= $0 } ?? true
            }
            if fails { throw anchorError }
        }
        // `readWindowIndex(windowID:)`.
        if let id = Self.int(after: "get index of window id ", in: script) {
            if let indexReadError { throw indexReadError }
            if let indexAnswer { return indexAnswer }
            guard let i = windows.firstIndex(where: { $0.id == id }) else { throw Self.notFound("window id \(id)") }
            return "\(i + 1)"
        }
        // `windowAnchorScript(index:)` / `tabAnchorScript(windowIndex:)`.
        if let n = Self.int(after: "set _id to id of window ", in: script) {
            guard n >= 1, n <= windows.count else {
                throw SafariBrowserError.appleScriptFailed("execution error: Can’t get window \(n). Invalid index. (-1719)")
            }
            return try anchor(windows[n - 1], script: script)
        }
        // `windowAnchorScript(windowID:)` / `tabAnchorScript(windowID:)`.
        if let id = Self.int(after: "set _id to ", in: script) {
            guard let window = windows.first(where: { $0.id == id }) else { throw Self.notFound("window id \(id)") }
            return try anchor(window, script: script)
        }
        if let id = Self.int(after: "window id ", in: script) {
            guard let window = windows.first(where: { $0.id == id }) else { throw Self.notFound("window id \(id)") }
            if let tab = Self.int(after: "tab ", in: script), script.contains("tab \(tab) of window id"),
               tab > window.tabs.count {
                throw SafariBrowserError.appleScriptFailed("execution error: Can’t get tab \(tab). Invalid index. (-1719)")
            }
            // `tabListsScript`: the addresses and the titles.
            if script.contains("return {urls, names}") { return Self.tabLists(window) }
            if script.contains("return ' SB1:OK:'") { return answer }
            if script.contains("URL of") { return window.tabs.first ?? "" }
            // The page of a tab that `--mark-tab` marked says that it is that page, before what the step answers.
            if script.contains("return 'HERE' + ") { return "HERE" + answer }
            if script.contains("return 'RESTORED'") { return "RESTORED" }
            return answer
        }
        if let range = script.range(of: #"tabs of window [0-9]+"#, options: .regularExpression), script.contains("return {urls, names}"),
           let n = Int(script[range].dropFirst("tabs of window ".count)), windows.indices.contains(n - 1) { return Self.tabLists(windows[n - 1]) }
        // A window named by its position: `document of window N`, `tab M of window N`.
        if let match = Self.positional.firstMatch(in: script, range: NSRange(script.startIndex..., in: script)),
           let range = Range(match.range(at: 1), in: script), let n = Int(script[range]), n > windows.count {
            throw SafariBrowserError.appleScriptFailed("execution error: Can’t get window \(n). Invalid index. (-1719)")
        }
        if script.contains("count of windows") && !script.contains("of window ") {
            return "\(windows.count)"
        }
        return answer
    }

    private func anchor(_ window: Window, script: String) throws -> String {
        if script.contains("count of tabs of window id _id") {
            guard !window.tabs.isEmpty else { throw Self.notFound("tab") }
            return "\(window.id)\u{1D}\(window.tabs.count)"
        }
        guard !window.tabs.isEmpty else { throw Self.notFound("current tab of window id \(window.id)") }
        if anchorSilences > 0 {
            anchorSilences -= 1
            throw SafariBrowserError.appleScriptFailed("no answer")
        }
        return "\(window.id)\u{1D}\(shownTab)"
    }

    private func afterScript(_ count: Int) {
        lock.withLock {
            if raiseAfterScripts == count, let last = order.popLast() { order.insert(last, at: 0) }
            if let close = closeAfterScripts, close.count == count { order.removeAll { $0.id == close.id } }
            if let drop = dropLastTabAfterScripts, drop.count == count, let i = order.firstIndex(where: { $0.id == drop.id }) {
                order[i].tabs.removeLast()
            }
        }
    }

    /// The scripts sent after the first one that `isPin` accepts (the pin itself excluded).
    func scripts(afterFirst isPin: (String) -> Bool) -> [String] {
        let all = scripts
        guard let first = all.firstIndex(where: isPin) else { return [] }
        return Array(all[(first + 1)...])
    }

    static func isIndexAnchor(_ script: String) -> Bool { script.contains("set _id to id of window ") }
    private static func tabLists(_ window: Window) -> String {
        "{{" + window.tabs.map { "\"\($0)\"" }.joined(separator: ", ") + "}, {" + window.tabs.map { _ in "\"\"" }.joined(separator: ", ") + "}}"
    }

    static func isEnumeration(_ script: String) -> Bool { script.contains("set windowCount to count of windows") }
}
