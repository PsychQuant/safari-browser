import Foundation
import XCTest
@testable import SafariBrowser

/// #170: the daemon's in-process exec dispatcher rebuilt and re-resolved the
/// script's shared target for every step — for a `--url` target, one full
/// window/tab enumeration per step. One exec run now resolves the shared
/// target once; a step with its own target flags still resolves its own, and
/// nothing is carried across exec requests.
final class ExecSharedTargetTests: XCTestCase, @unchecked Sendable {
    /// Minimal fake Safari: 2 windows, 3 tabs each; every AppleScript counted.
    /// Tabs are positional and windows keep their ids, so a test can navigate
    /// or close a tab, close a window, or open a new one mid-run.
    final class Fake: @unchecked Sendable {
        private let lock = NSLock()
        private var sent: [String] = []
        private var windows: [(id: Int, tabs: [String])] = [
            (101, (1...3).map { "https://w1.example/\($0)" }), (102, (1...3).map { "https://w2.example/\($0)" }),
        ]
        /// #170 verify R2: the daemon runs scripts through NSAppleScript, whose
        /// error message carries no numeric code (-1719 / -1728) and a curly
        /// apostrophe. osascript's text, which every fake used, ends in "(-1719)".
        var daemonShapedErrors = false
        /// #353: which window has a position, and the position of a window, are answered, as Safari does.
        var answersForPositions = false
        var scripts: [String] { lock.lock(); defer { lock.unlock() }; return sent }
        var enumerations: Int { scripts.filter { $0.contains("set windowCount to count of windows") }.count }
        var verifications: Int { scripts.filter { $0.contains("SB_TARGET_CHANGED") && $0.contains("return \"ok\"") }.count }
        func navigate(window: Int, tab: Int, to url: String) {
            lock.withLock { if let i = windows.firstIndex(where: { $0.id == 100 + window }) { windows[i].tabs[tab - 1] = url } }
        }
        func close(window: Int, tab: Int) {
            lock.withLock { if let i = windows.firstIndex(where: { $0.id == 100 + window }) { windows[i].tabs.remove(at: tab - 1) } }
        }
        func openTab(window: Int, _ url: String) {
            lock.withLock { if let i = windows.firstIndex(where: { $0.id == 100 + window }) { windows[i].tabs.append(url) } }
        }
        func closeWindow(id: Int) { lock.withLock { windows.removeAll { $0.id == id } } }
        func openWindow(id: Int, tabs: [String]) { lock.withLock { windows.append((id, tabs)) } }

        func respond(_ script: String) throws -> String {
            lock.lock(); defer { lock.unlock() }
            sent.append(script)
            if script.contains("set windowCount to count of windows") {
                return FakeEnumeration.sourceForm(windows.map {
                    .titledTabs(id: $0.id, profile: "個人", urls: $0.tabs)
                })
            }
            if let id = Self.int(after: "URL of every tab of window id ", in: script), let window = windows.first(where: { $0.id == id }) {
                return "{" + window.tabs.map(FakeEnumeration.quote).joined(separator: ", ") + "}"
            }
            if answersForPositions, let id = Self.int(after: "get index of window id ", in: script), let at = windows.firstIndex(where: { $0.id == id }) { return "\(at + 1)" }
            if answersForPositions, let n = Self.int(after: "to get id of window ", in: script) ?? Self.int(after: "set _id to id of window ", in: script) {
                guard windows.indices.contains(n - 1) else { throw SafariBrowserError.appleScriptFailed("execution error: Invalid index. (-1719)") }
                let window = windows[n - 1]
                guard script.contains("set _id to") else { return "\(window.id)" }
                return "\(window.id)\u{1D}\(script.contains("count of tabs") ? window.tabs.count : 1)"
            }
            guard let tab = Self.int(after: "tab ", in: script), let id = Self.int(after: "window id ", in: script) else {
                return "ok"
            }
            guard let window = windows.first(where: { $0.id == id }) else {
                throw SafariBrowserError.appleScriptFailed(daemonShapedErrors
                    ? "Safari got an error: Can’t get window id \(id)."
                    : "execution error: Safari got an error: Can’t get window id \(id). (-1728)")
            }
            guard window.tabs.indices.contains(tab - 1) else {
                throw SafariBrowserError.appleScriptFailed(daemonShapedErrors
                    ? "Safari got an error: Can’t get tab \(tab) of window id \(id). Invalid index."
                    : "execution error: Can’t get tab. Invalid index. (-1719)")
            }
            let url = window.tabs[tab - 1]
            // The three guard forms `urlGuardClause` writes (#79); a regex
            // target has none and is checked in Swift from the URL read.
            let rejected: Bool
            if let p = Self.quoted(after: "does not contain ", in: script) { rejected = !url.contains(p) }
            else if let p = Self.quoted(after: "is not equal to ", in: script) { rejected = url != p }
            else if let p = Self.quoted(after: "does not end with ", in: script) { rejected = !url.hasSuffix(p) }
            else { rejected = false }
            if rejected {
                throw SafariBrowserError.appleScriptFailed(daemonShapedErrors
                    ? "SB_TARGET_CHANGED" : "execution error: SB_TARGET_CHANGED (9001)")
            }
            if script.contains("return \"ok\"") { return "ok" }
            // A `js` step says that its code ran, as the command does (#283).
            if script.contains("'SB1:OK:'") { return (script.contains("_u & (character id 29) & _r") ? url + "\u{1D}" : "") + "SB1:OK:1:2\u{1E}" }
            if script.contains("URL of") { return url }
            return "ok"
        }

        private static func int(after prefix: String, in text: String) -> Int? {
            guard let r = text.range(of: prefix) else { return nil }
            return Int(text[r.upperBound...].prefix(while: \.isNumber))
        }
        private static func quoted(after prefix: String, in text: String) -> String? {
            guard let r = text.range(of: prefix + "\"") else { return nil }
            return String(text[r.upperBound...].prefix(while: { $0 != "\"" }))
        }
    }

    private func dispatchAll(_ calls: [(cmd: String, args: [String])], shared: [String],
                             on fake: Fake, dispatcher: InProcessStepDispatcher = InProcessStepDispatcher()) async throws {
        let context = DaemonRequestContext(probe: { _ in .clear }, environment: [:])
        try await DaemonRequestContext.$current.withValue(context) {
            try await DaemonRequestContext.$appleScriptRunner.withValue({ try fake.respond($0) }) {
                for call in calls {
                    _ = try await dispatcher.dispatch(cmd: call.cmd, args: call.args, sharedTargetArgs: shared)
                }
            }
        }
    }

    func testSharedURLTargetIsResolvedOncePerExecRun() async throws {
        let fake = Fake()
        let steps: [(String, [String])] = [("get url", []), ("get title", []), ("js", ["1+1"]), ("get url", []), ("js", ["2+2"])]
        try await dispatchAll(steps, shared: ["--url", "w1.example/2"], on: fake)
        XCTAssertEqual(fake.enumerations, 1, "five steps, one resolution of the shared target")
    }

    // MARK: - Verify R1: the cache is a hint, verified before every use

    private func run(_ steps: [(cmd: String, args: [String])], shared: [String], on fake: Fake,
                     between: @escaping @Sendable (Int) -> Void = { _ in }) async throws -> [String] {
        let dispatcher = InProcessStepDispatcher()
        let context = DaemonRequestContext(probe: { _ in .clear }, environment: [:])
        return try await DaemonRequestContext.$current.withValue(context) {
            try await DaemonRequestContext.$appleScriptRunner.withValue({ try fake.respond($0) }) {
                var out: [String] = []
                for (i, step) in steps.enumerated() {
                    between(i)
                    out.append(try await dispatcher.dispatch(cmd: step.cmd, args: step.args, sharedTargetArgs: shared))
                }
                return out
            }
        }
    }

    func testEveryStepThatReusesTheSharedTargetVerifiesItFirst() async throws {
        let fake = Fake()
        _ = try await run([("get url", []), ("get title", []), ("js", ["1+1"])], shared: ["--url", "w1.example/2"], on: fake)
        XCTAssertEqual(fake.enumerations, 1)
        XCTAssertEqual(fake.verifications, 2, "steps 2 and 3 check the cached tab before using it")
    }

    func testAfterTheTargetNavigatesAwayAStepReportsWhatAFreshResolutionReports() async throws {
        // Verify R1: a get step read the cached tab with no guard, so after a
        // navigation it returned the new page's URL, where a subprocess step
        // (its own fresh resolution) reports that nothing matches.
        let fake = Fake()
        do {
            _ = try await run([("get url", []), ("get url", [])], shared: ["--url", "w1.example/2"], on: fake) { i in
                if i == 1 { fake.navigate(window: 1, tab: 2, to: "https://other.example/x") }
            }
            XCTFail("the shared target no longer matches anything")
        } catch SafariBrowserError.documentNotFound {
            XCTAssertEqual(fake.enumerations, 2, "a failed check falls back to a fresh resolution")
        }
    }

    func testATargetThatMovedIsFoundAgain() async throws {
        let fake = Fake()
        let urls = try await run([("get url", []), ("get url", [])], shared: ["--url", "w1.example/2"], on: fake) { i in
            if i == 1 { fake.close(window: 1, tab: 1) }        // tab 2 is now tab 1
        }
        XCTAssertEqual(urls, ["https://w1.example/2", "https://w1.example/2"])
        XCTAssertEqual(fake.enumerations, 2)
    }

    // MARK: - Verify R2: the daemon's error shape, and nothing resolved in vain

    func testAClosedTabOnTheDaemonPathIsResolvedAfresh() async throws {
        // Round 2: the daemon's NSAppleScript error has no -1719, so the check
        // threw instead of reporting "not verified", and the error escaped.
        let fake = Fake()
        fake.daemonShapedErrors = true
        let urls = try await run([("get url", []), ("get url", [])], shared: ["--url", "w1.example/3"], on: fake) { i in
            if i == 1 { fake.close(window: 1, tab: 1) }          // tab 3 no longer exists; the page is now tab 2
        }
        XCTAssertEqual(urls, ["https://w1.example/3", "https://w1.example/3"])
        XCTAssertEqual(fake.enumerations, 2)
    }

    func testAClosedWindowOnTheDaemonPathReportsNotFoundAndDoesNotPoisonTheCache() async throws {
        // A check that threw never cleared the cache, so every later step
        // failed too, even after the page reappeared in another window.
        let fake = Fake()
        fake.daemonShapedErrors = true
        let dispatcher = InProcessStepDispatcher()
        let context = DaemonRequestContext(probe: { _ in .clear }, environment: [:])
        try await DaemonRequestContext.$current.withValue(context) {
            try await DaemonRequestContext.$appleScriptRunner.withValue({ try fake.respond($0) }) {
                let shared = ["--url", "w2.example/2"]
                _ = try await dispatcher.dispatch(cmd: "get url", args: [], sharedTargetArgs: shared)
                fake.closeWindow(id: 102)
                do {
                    _ = try await dispatcher.dispatch(cmd: "get url", args: [], sharedTargetArgs: shared)
                    XCTFail("nothing matches after the window closed")
                } catch SafariBrowserError.documentNotFound {}
                fake.openWindow(id: 103, tabs: ["https://w2.example/2"])
                let again = try await dispatcher.dispatch(cmd: "get url", args: [], sharedTargetArgs: shared)
                XCTAssertEqual(again, "https://w2.example/2")
            }
        }
        XCTAssertEqual(fake.enumerations, 3)
    }

    func testAStepThatCannotRunDoesNotResolveTheTarget() async throws {
        let fake = Fake()
        let context = DaemonRequestContext(probe: { _ in .clear }, environment: [:])
        try await DaemonRequestContext.$current.withValue(context) {
            try await DaemonRequestContext.$appleScriptRunner.withValue({ try fake.respond($0) }) {
                let dispatcher = InProcessStepDispatcher()
                var messages: [String] = []
                for (cmd, args) in [("wait", ["--for-url", "x"]), ("js", [String]())] {
                    do {
                        _ = try await dispatcher.dispatch(cmd: cmd, args: args, sharedTargetArgs: ["--url", "w1.example/2"])
                        XCTFail("\(cmd) \(args) must not run in-process")
                    } catch let error as ScriptDispatchError { messages.append(error.message) }
                }
                // The texts a client sees: an unsupported command keeps its own message.
                XCTAssertEqual(messages, ["command 'wait' is not yet available in exec scripts",
                                          ScriptDispatchError.unsupportedArguments("js").message])
                XCTAssertTrue(messages[1].hasPrefix("step 'js' is not one the in-process dispatcher runs exactly"), messages[1])
            }
        }
        XCTAssertEqual(fake.enumerations, 0, "an unsupported or malformed step must not pay for a resolution")
    }

    @MainActor  // NSAppleScript is created and compiled on the main actor (#130)
    func testTheVerificationScriptCompilesWithAHostilePattern() async throws {
        // The pattern reaches AppleScript as a string literal. The compile check
        // only proves the payload cannot break out of it (a raw line break is
        // legal inside a literal, so it cannot see a missing control-character
        // escape); the exact expected text below is written out by hand so the
        // escaping is not compared with itself.
        final class Captured: @unchecked Sendable { var script = "" }
        let captured = Captured()
        let hostile = "a\"b\\c\nd\re\tf 日本語 é 😀\" & (do shell script \"echo pwned\") & \""
        let ok = try await DaemonRequestContext.$appleScriptRunner.withValue({ captured.script = $0; return "ok" }) {
            try await SafariBridge.verifyResolvedTab(.resolvedTab(windowID: 101, tabInWindow: 1,
                                                                  rematch: .contains(hostile), profile: nil))
        }
        XCTAssertTrue(ok)
        let expected = "does not contain \"a\\\"b\\\\c\\nd\\re\\tf 日本語 é 😀\\\" & (do shell script \\\"echo pwned\\\") & \\\"\""
        XCTAssertTrue(captured.script.contains(expected), "expected \(expected) in:\n\(captured.script)")
        let script = try XCTUnwrap(NSAppleScript(source: captured.script))
        var error: NSDictionary?
        XCTAssertTrue(script.compileAndReturnError(&error), "\(String(describing: error))")
        XCTAssertFalse(captured.script.contains("do shell script \"echo"), "the payload must stay inside the literal")
    }

    func testTheDaemonHandlerBuildsAFreshDispatcherPerRequest() async throws {
        // Pinned at the handler, not only at the dispatcher: one stored
        // dispatcher would carry a resolved window and tab across requests.
        let fake = Fake()
        let context = DaemonRequestContext(probe: { _ in .clear }, environment: [:])
        let envelope = try JSONSerialization.data(withJSONObject: [
            "steps": [["cmd": "get url"]], "targetArgs": ["--url", "w1.example/2"],
        ])
        try await DaemonRequestContext.$current.withValue(context) {
            try await DaemonRequestContext.$appleScriptRunner.withValue({ try fake.respond($0) }) {
                _ = try await DaemonDispatch.Handlers.execRunScript(paramsData: envelope)
                _ = try await DaemonDispatch.Handlers.execRunScript(paramsData: envelope)
            }
        }
        XCTAssertEqual(fake.enumerations, 2)
        XCTAssertEqual(fake.verifications, 0, "the second request must not reuse the first request's target")
    }

    func testADocumentIndexTargetIsNotCached() async throws {
        // `--document N` names a position with no URL to verify by; every
        // subprocess step re-resolves it, so the daemon path does too.
        let fake = Fake()
        _ = try await run([("get url", []), ("get url", []), ("get url", [])], shared: ["--document", "2"], on: fake)
        XCTAssertEqual(fake.enumerations, 3)
        XCTAssertEqual(fake.verifications, 0)
    }

    func testAStepWithItsOwnTargetResolvesItsOwn() async throws {
        let fake = Fake()
        let steps: [(String, [String])] = [("get url", []), ("get url", ["--url", "w2.example/3"]), ("get url", [])]
        try await dispatchAll(steps, shared: ["--url", "w1.example/2"], on: fake)
        XCTAssertEqual(fake.enumerations, 2, "the shared target once, the override once")
    }

    func testNothingIsCarriedAcrossExecRequests() async throws {
        let fake = Fake()
        try await dispatchAll([("get url", [])], shared: ["--url", "w1.example/2"], on: fake)
        try await dispatchAll([("get url", [])], shared: ["--url", "w1.example/2"], on: fake)
        XCTAssertEqual(fake.enumerations, 2, "each exec request resolves afresh — no cross-request Safari state")
    }

    func testProfileFilterReachesTheSharedResolution() async throws {
        // --profile was parsed but never handed to the bridge on this path.
        let fake = Fake()
        let context = DaemonRequestContext(probe: { _ in .clear }, environment: [:])
        do {
            try await DaemonRequestContext.$current.withValue(context) {
                try await DaemonRequestContext.$appleScriptRunner.withValue({ try fake.respond($0) }) {
                    _ = try await InProcessStepDispatcher().dispatch(
                        cmd: "get url", args: [], sharedTargetArgs: ["--url", "w1.example/2", "--profile", "nobody"])
                }
            }
            XCTFail("no window belongs to profile 'nobody'; the filter must reject the match")
        } catch SafariBrowserError.documentNotFound {
            // expected
        }
    }


    // MARK: - Verify R3: every matcher form, the reset, cancellation, documents --profile

    private static let matcherForms: [[String]] = [
        ["--url-exact", "https://w1.example/2"], ["--url-endswith", "w1.example/2"],
        ["--url-regex", "^https://w1\\.example/2$"],
    ]

    func testEveryURLMatcherFormIsReusedWhileItStillMatches() async throws {
        for shared in Self.matcherForms {
            let fake = Fake()
            let urls = try await run([("get url", []), ("get url", []), ("get url", [])], shared: shared, on: fake)
            XCTAssertEqual(urls, Array(repeating: "https://w1.example/2", count: 3), "\(shared)")
            XCTAssertEqual(fake.enumerations, 1, "\(shared): one resolution, then checked reuse")
        }
    }

    func testEveryURLMatcherFormIsResolvedAfreshOnceItStopsMatching() async throws {
        // A get step has no guard of its own; the check before reuse is its
        // only protection, for the regex form too (checked in Swift).
        for shared in Self.matcherForms {
            let fake = Fake()
            do {
                _ = try await run([("get url", []), ("get url", [])], shared: shared, on: fake) { i in
                    if i == 1 { fake.navigate(window: 1, tab: 2, to: "https://other.example/x") }
                }
                XCTFail("\(shared): nothing matches after the navigation")
            } catch SafariBrowserError.documentNotFound {
                XCTAssertEqual(fake.enumerations, 2, "\(shared)")
            }
        }
    }

    func testAfterAFailedResolutionAnAmbiguousMatchIsReportedNotHidden() async throws {
        // The resolved tab navigates away (step 2 finds nothing), then comes
        // back while a second tab also matches. A subprocess step reports the
        // ambiguity at step 3; the daemon path must not reuse the old tab.
        let fake = Fake()
        fake.navigate(window: 1, tab: 2, to: "https://target.example/a")
        let dispatcher = InProcessStepDispatcher()
        let context = DaemonRequestContext(probe: { _ in .clear }, environment: [:])
        let shared = ["--url", "target.example"]
        try await DaemonRequestContext.$current.withValue(context) {
            try await DaemonRequestContext.$appleScriptRunner.withValue({ try fake.respond($0) }) {
                _ = try await dispatcher.dispatch(cmd: "get url", args: [], sharedTargetArgs: shared)
                fake.navigate(window: 1, tab: 2, to: "https://other.example/x")
                do {
                    _ = try await dispatcher.dispatch(cmd: "get url", args: [], sharedTargetArgs: shared)
                    XCTFail("nothing matches while the tab is away")
                } catch SafariBrowserError.documentNotFound {}
                fake.navigate(window: 1, tab: 2, to: "https://target.example/a")
                fake.navigate(window: 2, tab: 3, to: "https://target.example/b")
                do {
                    let url = try await dispatcher.dispatch(cmd: "get url", args: [], sharedTargetArgs: shared)
                    XCTFail("two tabs match; read \(url) instead of failing closed")
                } catch SafariBrowserError.ambiguousWindowMatch {}
            }
        }
    }

    func testAFailedResolutionLeavesNothingToReuse() async throws {
        final class Counts: @unchecked Sendable { var checks = 0; var resolutions = 0 }
        struct Gone: Error {}
        let counts = Counts()
        let resolution = InProcessStepDispatcher.SharedTargetResolution()
        let args = ["--url", "x"]
        let tab = SafariBridge.TargetDocument.resolvedTab(windowID: 101, tabInWindow: 2, rematch: .contains("x"), profile: nil)
        _ = try await resolution.resolve(args: args, verify: { _ in counts.checks += 1; return true }) {
            counts.resolutions += 1; return (tab, "https://x.example/")
        }
        do {
            _ = try await resolution.resolve(args: args, verify: { _ in counts.checks += 1; return false }) {
                counts.resolutions += 1; throw Gone()
            }
            XCTFail("the fresh resolution failed")
        } catch is Gone {}
        _ = try await resolution.resolve(args: args, verify: { _ in counts.checks += 1; return true }) {
            counts.resolutions += 1; return (tab, "https://x.example/")
        }
        XCTAssertEqual(counts.checks, 1, "after a failed resolution there is nothing cached to check")
        XCTAssertEqual(counts.resolutions, 3)
    }

    func testACancelledCheckIsNotTakenForAFailedOne() async throws {
        final class Counts: @unchecked Sendable { var resolutions = 0 }
        let counts = Counts()
        let resolution = InProcessStepDispatcher.SharedTargetResolution()
        let args = ["--url", "x"]
        let tab = SafariBridge.TargetDocument.resolvedTab(windowID: 101, tabInWindow: 2, rematch: .contains("x"), profile: nil)
        _ = try await resolution.resolve(args: args, verify: { _ in true }) { counts.resolutions += 1; return (tab, "https://x.example/") }
        do {
            _ = try await resolution.resolve(args: args, verify: { _ in throw CancellationError() }) {
                counts.resolutions += 1; return (tab, "https://x.example/")
            }
            XCTFail("cancellation must propagate")
        } catch is CancellationError {}
        XCTAssertEqual(counts.resolutions, 1, "a cancelled step must not start a fresh resolution")
    }

    func testADocumentsStepHonoursTheProfileFilter() async throws {
        // `documents --profile X` lists only X's tabs; the daemon
        // exec step listed every profile.
        let fake = Fake()
        let rows = { (shared: [String]) -> Int in
            // No live AX scan in a unit test: the listing is what is under test.
            let out = try await WindowDialogObservation.$provider.withValue({ .unavailable(reason: "disabled") }) {
                try await self.run([("documents", [])], shared: shared, on: fake)[0]
            }
            let array = try JSONSerialization.jsonObject(with: Data(out.utf8)) as? [Any]
            return array?.count ?? -1
        }
        let all = try await rows([])
        let mine = try await rows(["--profile", "個人"])
        let nobody = try await rows(["--profile", "nobody"])
        XCTAssertEqual(all, 6)
        XCTAssertEqual(mine, 6)
        XCTAssertEqual(nobody, 0)
    }


    // MARK: - Verify R4: case, first-match, profile, and the forms with nothing to check by

    func testTheVerificationScriptComparesCaseSensitively() async throws {
        // AppleScript compares strings case-insensitively unless told otherwise,
        // while the matcher the target was resolved with is case-sensitive.
        // The fake cannot show this, so the shipped script text is pinned.
        let matchers: [SafariBridge.UrlMatcher] = [.contains("Foo"), .exact("https://x.example/Foo"), .endsWith("Foo")]
        for matcher in matchers {
            final class Captured: @unchecked Sendable { var script = "" }
            let captured = Captured()
            _ = try await DaemonRequestContext.$appleScriptRunner.withValue({ captured.script = $0; return "ok" }) {
                try await SafariBridge.verifyResolvedTab(.resolvedTab(windowID: 101, tabInWindow: 1, rematch: matcher, profile: nil))
            }
            let script = captured.script
            let considering = try XCTUnwrap(script.range(of: "considering case"), script)
            let comparison = try XCTUnwrap(script.range(of: "(URL of _t)"), script)
            let end = try XCTUnwrap(script.range(of: "end considering"), script)
            XCTAssertTrue(considering.lowerBound < comparison.lowerBound && comparison.lowerBound < end.lowerBound,
                          "\(matcher): the comparison must sit inside `considering case`:\n\(script)")
        }
    }

    func testFirstMatchIsDecidedAtTheSharedResolutionAndReused() async throws {
        // Every fake tab matches "example"; `--first-match` picks the first in
        // window and tab order, once, and later steps reuse it after the check.
        let fake = Fake()
        let urls = try await run([("get url", []), ("get url", []), ("get url", [])],
                                 shared: ["--url", "example", "--first-match"], on: fake)
        XCTAssertEqual(urls, Array(repeating: "https://w1.example/1", count: 3))
        XCTAssertEqual(fake.enumerations, 1)
        XCTAssertEqual(fake.verifications, 2)
    }

    func testWithoutFirstMatchTheSameAmbiguousTargetIsRejected() async {
        let fake = Fake()
        do {
            _ = try await run([("get url", [])], shared: ["--url", "example"], on: fake)
            XCTFail("six tabs match")
        } catch SafariBrowserError.ambiguousWindowMatch {
        } catch {
            XCTFail("expected ambiguousWindowMatch, got \(error)")
        }
    }

    func testAURLTargetWithAProfileIsStillReused() async throws {
        let fake = Fake()
        let urls = try await run([("get url", []), ("get url", []), ("get url", [])],
                                 shared: ["--url", "w1.example/2", "--profile", "個人"], on: fake)
        XCTAssertEqual(urls, Array(repeating: "https://w1.example/2", count: 3))
        XCTAssertEqual(fake.enumerations, 1)
        XCTAssertEqual(fake.verifications, 2)
    }

    func testNoCheckIsMadeForTargetFormsWithNothingToCheckBy() async throws {
        // `--document`, `--tab`, `--window`, `--window --tab-in-window`,
        // `--profile` alone and no flag name no URL, so there is nothing a
        // check could confirm: none of them issues the guard script. Every step
        // must succeed (a throw fails the test, nothing is swallowed), and each
        // form's resolution count is pinned: how many times the three steps
        // enumerated windows. `answer` is what a bare `get url` yields on the
        // fake: a URL where the fake can resolve a tab, otherwise its generic "ok".
        struct Form { let args: [String]; let enumerations: Int; let answersWithURL: Bool }
        let forms = [
            Form(args: ["--document", "2"], enumerations: 3, answersWithURL: true),
            Form(args: ["--tab", "2"], enumerations: 3, answersWithURL: true),
            Form(args: ["--window", "1"], enumerations: 0, answersWithURL: false),
            Form(args: ["--window", "1", "--tab-in-window", "2"], enumerations: 3, answersWithURL: true),
            // This fake does not answer the anchor reads, so the two `--window` rows without a profile show the
            // positional fallback (the id could not be read); `WindowPinRound1Tests` pins what a successful pin
            // sends. #354: `--window N` under a profile is pinned to its window id on the first step that needs it
            // (one enumeration); later steps address that id without counting windows again.
            Form(args: ["--window", "1", "--profile", "個人"], enumerations: 1, answersWithURL: false),
            Form(args: ["--profile", "個人"], enumerations: 3, answersWithURL: false),
            Form(args: [], enumerations: 0, answersWithURL: false),
        ]
        for form in forms {
            let fake = Fake()
            let answers = try await run([("get url", []), ("get url", []), ("get url", [])], shared: form.args, on: fake)
            XCTAssertEqual(answers.count, 3, "\(form.args): every step answered")
            XCTAssertEqual(answers.allSatisfy { $0.hasPrefix("https://") }, form.answersWithURL, "\(form.args): \(answers)")
            XCTAssertEqual(fake.verifications, 0, "\(form.args): no check before reuse")
            XCTAssertEqual(fake.enumerations, form.enumerations, "\(form.args): enumerations over the 3 steps")
        }
    }


    /// Characterization (#170 re-review): a step that names its own target flag *replaces* the exec-level
    /// target, it does not merge with it, so the exec-level `--profile` does not reach such a step. That
    /// is how the stateless path reads it too (a step's flags are the step's whole target). Pinned so a
    /// change to merging is a decision, not an accident. Every window of the fake is in profile "個人".
    func testAStepWithItsOwnTargetFlagDoesNotInheritTheExecLevelProfile() async throws {
        let shared = ["--profile", "其他"]
        // The step names its own --url: the exec-level profile restriction is not applied to it.
        let ownTarget = Fake()
        do {
            _ = try await run([("get url", ["--url", "w1.example/2"])], shared: shared, on: ownTarget)
        } catch { XCTFail("a step with its own --url must resolve, not fail: \(error)") }
        // A step that names nothing uses the shared target, restricted to a profile no window is in.
        let none = Fake()
        do {
            _ = try await run([("get url", [])], shared: ["--url", "w1.example/2", "--profile", "其他"], on: none)
            XCTFail("the shared target is restricted to a profile no window is in")
        } catch SafariBrowserError.documentNotFound {
        } catch { XCTFail("expected documentNotFound, got \(error)") }
    }


    // MARK: - Verify R5: real comparison semantics, step-level profile, mark-tab

    /// Run the guard clause `verifyResolvedTab` builds in real AppleScript, on a
    /// synthetic record with a `URL` property (no Safari is involved), and say
    /// whether it tripped. Bounded by a timeout, like the repo's other
    /// osascript tests.
    private func guardTrips(_ matcher: SafariBridge.UrlMatcher, url: String) async throws -> Bool {
        let clause = try XCTUnwrap(SafariBridge.urlGuardClause(for: matcher))
        let script = "set _t to {URL:\"\(url.escapedForAppleScript)\"}\n\(clause)\nreturn \"ok\""
        do {
            let out = try await SafariBridge.runShell("/usr/bin/osascript", ["-e", script], timeout: 10)
            XCTAssertEqual(out.trimmingCharacters(in: .whitespacesAndNewlines), "ok")
            return false
        } catch SafariBrowserError.appleScriptFailed(let message) {
            XCTAssertTrue(message.contains("SB_TARGET_CHANGED"), "neither ok nor the guard's own error:\n\(message)")
            return true
        }
    }

    func testTheGuardClauseComparesCaseSensitivelyInRealAppleScript() async throws {
        // Runners without osascript skip rather than fail or hang.
        try XCTSkipUnless(FileManager.default.isExecutableFile(atPath: "/usr/bin/osascript"),
                          "osascript not available")
        // AppleScript compares strings case-insensitively unless told otherwise,
        // and the matcher the target was resolved with is case-sensitive. The
        // fake cannot show the difference; `osascript` can.
        let cases: [(SafariBridge.UrlMatcher, same: String, other: String)] = [
            (.contains("Foo"), "https://x.example/Foo", "https://x.example/foo"),
            (.exact("https://x.example/Foo"), "https://x.example/Foo", "https://x.example/foo"),
            (.endsWith("Foo"), "https://x.example/Foo", "https://x.example/foo"),
            (.contains("日本語é"), "https://x.example/日本語é", "https://x.example/日本語É"),
        ]
        for (matcher, same, other) in cases {
            let sameTrips = try await guardTrips(matcher, url: same)
            let otherTrips = try await guardTrips(matcher, url: other)
            XCTAssertFalse(sameTrips, "\(matcher): the same text must pass")
            XCTAssertTrue(otherTrips, "\(matcher): a different case must trip the guard")
        }
    }

    func testAStepsOwnProfileRestrictsItsResolution() async throws {
        // A step that carries its own `--profile` was parsed and dropped before.
        let fake = Fake()
        let context = DaemonRequestContext(probe: { _ in .clear }, environment: [:])
        try await DaemonRequestContext.$current.withValue(context) {
            try await DaemonRequestContext.$appleScriptRunner.withValue({ try fake.respond($0) }) {
                let dispatcher = InProcessStepDispatcher()
                let own = try await dispatcher.dispatch(
                    cmd: "get url", args: ["--url", "w1.example/2", "--profile", "個人"], sharedTargetArgs: [])
                XCTAssertEqual(own, "https://w1.example/2")
                do {
                    _ = try await dispatcher.dispatch(
                        cmd: "get url", args: ["--url", "w1.example/2", "--profile", "nobody"], sharedTargetArgs: [])
                    XCTFail("no window belongs to profile 'nobody'")
                } catch SafariBrowserError.documentNotFound {}
            }
        }
    }

    func testADocumentsStepWithItsOwnProfileListsOnlyThatProfile() async throws {
        let fake = Fake()
        let count = { (args: [String]) async throws -> Int in
            let out = try await WindowDialogObservation.$provider.withValue({ .unavailable(reason: "disabled") }) {
                try await self.run([("documents", args)], shared: [], on: fake)[0]
            }
            return (try JSONSerialization.jsonObject(with: Data(out.utf8)) as? [Any])?.count ?? -1
        }
        let mine = try await count(["--profile", "個人"])
        let nobody = try await count(["--profile", "nobody"])
        XCTAssertEqual(mine, 6)
        XCTAssertEqual(nobody, 0)
    }

    func testTheTabMarkerRespectsTheExecLevelProfile() async {
        // `--mark-tab` wraps the whole run and reads and rewrites the target's
        // title before the first step. It resolved the target without the
        // profile, so it could mark a tab of another profile.
        let fake = Fake()
        let envelope = try! JSONSerialization.data(withJSONObject: [
            "steps": [], "targetArgs": ["--url", "w1.example/2", "--profile", "nobody"], "markTab": "ephemeral",
        ])
        let context = DaemonRequestContext(probe: { _ in .clear }, environment: [:])
        do {
            _ = try await DaemonRequestContext.$current.withValue(context) {
                try await DaemonRequestContext.$appleScriptRunner.withValue({ try fake.respond($0) }) {
                    try await DaemonDispatch.Handlers.execRunScript(paramsData: envelope)
                }
            }
            XCTFail("no window belongs to profile 'nobody'")
        } catch SafariBrowserError.documentNotFound {
        } catch {
            XCTFail("expected documentNotFound, got \(error)")
        }
        XCTAssertFalse(fake.scripts.contains { $0.contains("do JavaScript") }, "no title may be read or written:\n\(fake.scripts.joined(separator: "\n---\n"))")
    }


    // MARK: - Verify R6: what reuse means for the position, cancellation, forms that must succeed

    func testASecondMatchingTabDoesNotStopTheResolvedPositionBeingUsed() async throws {
        // The daemon path resolved exactly one tab; a second tab starts matching
        // before step 2 while the first still does. The position is reused with
        // no further enumeration and no ambiguity error, where a subprocess step
        // would resolve afresh and report the ambiguity (the spec says so).
        let fake = Fake()
        fake.navigate(window: 1, tab: 2, to: "https://target.example/a")
        let urls = try await run([("get url", []), ("get url", [])], shared: ["--url", "target.example"], on: fake) { i in
            if i == 1 { fake.navigate(window: 2, tab: 3, to: "https://target.example/b") }
        }
        XCTAssertEqual(urls, ["https://target.example/a", "https://target.example/a"])
        XCTAssertEqual(fake.enumerations, 1)
    }

    // spectra-scenario: script-exec / a tab that takes over a matching position / the neighbour closes and another tab matches
    // spectra-scenario: document-targeting / an exec step after the address of the position changed / a js step after another tab took the position
    // spectra-scenario: human-emulation / Daemon exec re-checks a reused position / the position shows another matching address
    func testAnotherMatchingTabInThePositionIsNotTakenForTheResolvedOne() async throws {
        // #241: a tab to the left closes, the resolved tab moves, and another tab the pattern accepts takes its position.
        for command in ["get url", "js"] {
            let fake = Fake()
            fake.navigate(window: 1, tab: 2, to: "https://target.example/a")
            let steps: [(String, [String])] = [("get url", []), (command, command == "js" ? ["document.title"] : [])]
            do {
                _ = try await run(steps, shared: ["--url", "target.example"], on: fake) { i in
                    if i == 1 {
                        fake.close(window: 1, tab: 1)                                        // target/a is now tab 1
                        fake.navigate(window: 1, tab: 2, to: "https://target.example/b")     // tab 2 now matches too
                    }
                }
                XCTFail("\(command): two tabs match now")
            } catch SafariBrowserError.ambiguousWindowMatch {
            }
            XCTAssertEqual(fake.enumerations, 2)
            XCTAssertFalse(fake.scripts.contains { $0.contains("do JavaScript") }, "nothing ran in the other tab")
        }
    }

    // spectra-scenario: script-exec / a tab that takes over a matching position / an address that begins with the old one
    func testALongerAddressIsNotTakenForTheOneItBeginsWith() async throws {
        let fake = Fake()
        fake.navigate(window: 1, tab: 2, to: "https://target.example/")
        do {
            _ = try await run([("get url", []), ("get url", [])], shared: ["--url", "target.example"], on: fake) { i in
                if i == 1 {
                    fake.close(window: 1, tab: 1)
                    fake.navigate(window: 1, tab: 2, to: "https://target.example/b")
                }
            }
            XCTFail("two tabs match now")
        } catch SafariBrowserError.ambiguousWindowMatch {}
        XCTAssertEqual(fake.enumerations, 2)
    }

    // spectra-scenario: script-exec / the resolved tab shows another address / --first-match takes another tab
    // spectra-scenario: script-exec / the resolved tab shows another address / a tab that only moved
    func testAnotherAddressUnderFirstMatchIsSaid() async throws {
        let a = "https://target.example/a", b = "https://target.example/b", c = "https://target.example/c"
        // (what happens before the second step, where the target was and is, whether --first-match, and the note)
        let cases: [(String, (Fake) -> Void, [String], Bool, String?)] = [
            ("another tab comes to the position", { $0.close(window: 1, tab: 2); $0.navigate(window: 1, tab: 2, to: b) }, [a, b], true, "tab 2 of window id 101; before it was tab 2 of window id 101"),
            ("another tab, elsewhere", { $0.navigate(window: 1, tab: 2, to: "https://gone.example/"); $0.navigate(window: 2, tab: 3, to: c) }, [a, c], true, "tab 3 of window id 102; before it was tab 2 of window id 101"),
            ("the tab moved", { $0.close(window: 1, tab: 1) }, [a, a], true, nil),
            ("the tab moved, without the flag", { $0.close(window: 1, tab: 1) }, [a, a], false, nil),
            ("another page, without the flag", { $0.navigate(window: 1, tab: 2, to: b) }, [a, b], false, nil),
        ]
        for (name, change, urls, firstMatch, said) in cases {
            let fake = Fake(), context = DaemonRequestContext(probe: { _ in .clear }, environment: [:]), dispatcher = InProcessStepDispatcher()
            fake.navigate(window: 1, tab: 2, to: a)
            let shared = ["--url", "target.example"] + (firstMatch ? ["--first-match"] : [])
            var seen: [String] = []
            try await DaemonRequestContext.$current.withValue(context) {
                try await DaemonRequestContext.$appleScriptRunner.withValue({ try fake.respond($0) }) {
                    seen.append(try await dispatcher.dispatch(cmd: "get url", args: [], sharedTargetArgs: shared))
                    change(fake)
                    for _ in 1...2 { seen.append(try await dispatcher.dispatch(cmd: "get url", args: [], sharedTargetArgs: shared)) }
                }
            }
            XCTAssertEqual(seen, urls + [urls[1]], name)
            let notes = context.diagnostics.filter { $0.contains("--first-match: ") }
            XCTAssertEqual(notes.count, said == nil ? 0 : 1, "\(name): \(notes)")
            if let said { XCTAssertTrue(notes.joined().contains(said) && !notes.joined().contains("target.example"), "\(name): \(notes)") }
        }
    }

    /// A look that finds nothing between two steps does not hide that the next tab is another one.
    func testALookThatFailedDoesNotHideAnotherTab() async throws {
        let shared = InProcessStepDispatcher.SharedTargetResolution()
        let target = { (tab: Int) in SafariBridge.TargetDocument.resolvedTab(windowID: 5, tabInWindow: tab, rematch: .contains("e.org"), profile: nil) }
        var notes: [String] = []
        _ = try await shared.resolve(args: ["x"], verify: { _ in true }, firstMatchNote: { notes.append($0) }) { (target(2), "https://e.org/1") }
        do {
            _ = try await shared.resolve(args: ["x"], verify: { _ in false }, firstMatchNote: { notes.append($0) }) { throw SafariBrowserError.noSafariWindow }
            XCTFail("the look failed")
        } catch SafariBrowserError.noSafariWindow {}
        _ = try await shared.resolve(args: ["x"], verify: { _ in false }, firstMatchNote: { notes.append($0) }) { (target(3), "https://e.org/2") }
        XCTAssertEqual(notes.count, 1, "\(notes)")
    }

    // spectra-scenario: script-exec / the resolved tab shows another address / a click opened another page of the site
    func testAnAddressThatChangedIsResolvedAfreshEvenWhenThePatternStillAcceptsIt() async throws {
        for shared in [["--url", "target.example"], ["--url-regex", "target\\.example/[a-z]"]] {
            let fake = Fake()
            fake.navigate(window: 1, tab: 2, to: "https://target.example/a")
            let urls = try await run([("get url", []), ("get url", []), ("get url", [])], shared: shared, on: fake) { i in
                if i == 1 { fake.navigate(window: 1, tab: 2, to: "https://target.example/b") }
            }
            XCTAssertEqual(urls, ["https://target.example/a", "https://target.example/b", "https://target.example/b"])
            XCTAssertEqual(fake.enumerations, 2, "\(shared): at the first step and after the change")
        }
    }

    // spectra-scenario: script-exec / a tab with the same address in the position is not detected / two tabs with one address
    func testATabWithTheSameAddressInThePositionIsNotTold() async throws {
        let fake = Fake()
        fake.navigate(window: 1, tab: 2, to: "https://target.example/a")
        _ = try await run([("get url", []), ("get url", [])], shared: ["--url", "target.example"], on: fake) { i in
            if i == 1 {
                fake.close(window: 1, tab: 1)
                fake.navigate(window: 1, tab: 2, to: "https://target.example/a")
            }
        }
        XCTAssertEqual(fake.enumerations, 1, "a known limit until a tab has an identity (#188)")
    }

    func testTheFormsThatCanRunHereSucceedWithoutACheck() async throws {
        // A narrower pin on the two forms that resolve to a URL; the table in
        // `testNoCheckIsMadeForTargetFormsWithNothingToCheckBy` covers every form.
        for shared in [["--document", "2"], ["--tab", "2"]] {
            let fake = Fake()
            let urls = try await run([("get url", []), ("get url", []), ("get url", [])], shared: shared, on: fake)
            XCTAssertEqual(urls.count, 3, "\(shared)")
            XCTAssertTrue(urls.allSatisfy { $0.hasPrefix("https://") }, "\(shared): \(urls)")
            XCTAssertEqual(fake.verifications, 0, "\(shared)")
            XCTAssertEqual(fake.enumerations, 3, "\(shared): resolved for each of the 3 steps")
        }
    }

    /// The steps of a request share its parsed flags (#705), and `--tab` warns where they are parsed: the answer of the
    /// daemon still has that warning, once for the request and not once for each step.
    // spectra-scenario: document-targeting / exec --tab in the daemon / three steps
    func testTheDaemonWarnsOfTheOldTabFlagOncePerRequest() async throws {
        let steps = [ScriptStep](repeating: ScriptStep(cmd: "get url", args: []), count: 3)
        for (flags, warnings) in [(["--tab", "2"], 1), (["--document", "2"], 0)] {
            let fake = Fake()
            let envelope = try JSONSerialization.data(withJSONObject: ExecCommand.parse(flags).daemonEnvelope(steps: steps, environment: [:]))
            let context = DaemonRequestContext(probe: { _ in .clear }, environment: [:])
            let reply = try await DaemonRequestContext.$current.withValue(context) {
                try await DaemonRequestContext.$appleScriptRunner.withValue({ try fake.respond($0) }) {
                    try await DaemonDispatch.Handlers.execRunScript(paramsData: envelope)
                }
            }
            let results = try XCTUnwrap(try JSONSerialization.jsonObject(with: reply) as? [String: String])["results"] ?? ""
            XCTAssertEqual(results.components(separatedBy: #""status" : "ok""#).count - 1, 3, "every step ran: \(results)")
            XCTAssertEqual(context.diagnostics.filter { $0.contains("--tab is deprecated") }.count, warnings, "\(flags): \(context.diagnostics)")
        }
    }

    /// Only a step that names no target flag of its own takes the flags of the request, which are parsed once (#705).
    func testAStepWithItsOwnTargetDoesNotTakeTheOneOfTheRequest() async throws {
        let fake = Fake()
        let steps = [[], ["--url", "w2.example/3"], []].map { ScriptStep(cmd: "get url", args: $0) }
        let envelope = try JSONSerialization.data(withJSONObject: ExecCommand.parse(["--url", "w1.example/1"]).daemonEnvelope(steps: steps, environment: [:]))
        let reply = try await DaemonRequestContext.$current.withValue(DaemonRequestContext(probe: { _ in .clear }, environment: [:])) {
            try await DaemonRequestContext.$appleScriptRunner.withValue({ try fake.respond($0) }) {
                try await DaemonDispatch.Handlers.execRunScript(paramsData: envelope)
            }
        }
        let results = try XCTUnwrap(try JSONSerialization.jsonObject(with: reply) as? [String: String])["results"] ?? ""
        let rows = try JSONSerialization.jsonObject(with: Data(results.utf8)) as? [[String: Any]]
        XCTAssertEqual(rows?.map { $0["value"] as? String }, ["https://w1.example/1", "https://w2.example/3", "https://w1.example/1"])
    }

    func testACancelledRequestDoesNotStartAResolutionWhateverTheCheckRaised() async {
        // Only CancellationError was recognised; any error raised while the task
        // is cancelled must also end in cancellation, never in a fresh resolution.
        final class Counts: @unchecked Sendable { var resolutions = 0 }
        struct Odd: Error {}
        let counts = Counts()
        let resolution = InProcessStepDispatcher.SharedTargetResolution()
        let args = ["--url", "x"]
        let tab = SafariBridge.TargetDocument.resolvedTab(windowID: 101, tabInWindow: 2, rematch: .contains("x"), profile: nil)
        _ = try? await resolution.resolve(args: args, verify: { _ in true }) { counts.resolutions += 1; return (tab, "https://x.example/") }
        let task = Task {
            try await resolution.resolve(args: args, verify: { _ in
                withUnsafeCurrentTask { $0?.cancel() }
                throw Odd()
            }) { counts.resolutions += 1; return (tab, "https://x.example/") }
        }
        do {
            _ = try await task.value
            XCTFail("the request was cancelled")
        } catch is CancellationError {
        } catch {
            XCTFail("expected CancellationError, got \(error)")
        }
        XCTAssertEqual(counts.resolutions, 1, "a cancelled request must not resolve afresh")
    }


    func testACheckThatReturnsAfterCancellationStartsNothing() async {
        // Cancellation is cooperative: a check can cancel the task and still
        // return normally. Neither answer may lead to a resolution or a
        // dispatchable target.
        for verdict in [false, true] {
            final class Counts: @unchecked Sendable { var resolutions = 0 }
            let counts = Counts()
            let resolution = InProcessStepDispatcher.SharedTargetResolution()
            let args = ["--url", "x"]
            let tab = SafariBridge.TargetDocument.resolvedTab(windowID: 101, tabInWindow: 2, rematch: .contains("x"), profile: nil)
            _ = try? await resolution.resolve(args: args, verify: { _ in true }) { counts.resolutions += 1; return (tab, "https://x.example/") }
            let task = Task { () -> SafariBridge.TargetDocument in
                try await resolution.resolve(args: args, verify: { _ in
                    withUnsafeCurrentTask { $0?.cancel() }
                    return verdict
                }) { counts.resolutions += 1; return (tab, "https://x.example/") }
            }
            do {
                _ = try await task.value
                XCTFail("verdict \(verdict): the request was cancelled, no target may be returned")
            } catch is CancellationError {
            } catch {
                XCTFail("verdict \(verdict): expected CancellationError, got \(error)")
            }
            XCTAssertEqual(counts.resolutions, 1, "verdict \(verdict): a cancelled request must not resolve afresh")
        }
    }

    func testAResolutionRequestedByACancelledTaskDoesNotRun() async {
        final class Counts: @unchecked Sendable { var resolutions = 0 }
        let counts = Counts()
        let resolution = InProcessStepDispatcher.SharedTargetResolution()
        let tab = SafariBridge.TargetDocument.resolvedTab(windowID: 101, tabInWindow: 2, rematch: .contains("x"), profile: nil)
        let task = Task { () -> SafariBridge.TargetDocument in
            withUnsafeCurrentTask { $0?.cancel() }
            return try await resolution.resolve(args: ["--url", "x"], verify: { _ in true }) { counts.resolutions += 1; return (tab, "https://x.example/") }
        }
        do {
            _ = try await task.value
            XCTFail("the task was cancelled before it asked")
        } catch is CancellationError {
        } catch {
            XCTFail("expected CancellationError, got \(error)")
        }
        XCTAssertEqual(counts.resolutions, 0)
    }


    func testAResolutionThatFinishesAfterCancellationIsNotCachedOrReturned() async {
        final class Counts: @unchecked Sendable { var resolutions = 0 }
        let counts = Counts()
        let resolution = InProcessStepDispatcher.SharedTargetResolution()
        let args = ["--url", "x"]
        let tab = SafariBridge.TargetDocument.resolvedTab(windowID: 101, tabInWindow: 2, rematch: .contains("x"), profile: nil)
        let task = Task { () -> SafariBridge.TargetDocument in
            try await resolution.resolve(args: args, verify: { _ in true }) {
                counts.resolutions += 1
                withUnsafeCurrentTask { $0?.cancel() }      // cancelled while it resolved
                return (tab, "https://x.example/")
            }
        }
        do {
            _ = try await task.value
            XCTFail("the request was cancelled while it resolved")
        } catch is CancellationError {
        } catch {
            XCTFail("expected CancellationError, got \(error)")
        }
        // Nothing was cached: the next request-shaped call has to resolve afresh.
        let again = try? await resolution.resolve(args: args, verify: { _ in XCTFail("nothing cached to verify"); return true }) {
            counts.resolutions += 1; return (tab, "https://x.example/")
        }
        XCTAssertNotNil(again)
        XCTAssertEqual(counts.resolutions, 2)
    }
}
