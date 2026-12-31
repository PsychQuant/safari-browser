import ArgumentParser
import Foundation
import XCTest
@testable import SafariBrowser

/// #352: `--window-id W` end to end over a fake Safari — what AppleScript each command sends, and
/// that a missing id or a window of another profile fails closed instead of reaching the front
/// window. The fake has two windows: id 101 in the profile 個人 (`https://own.example/1…3`, tab 1
/// current) and id 202 in the profile Work (`https://work.example/1…2`).
final class WindowIDCommandTests: XCTestCase, @unchecked Sendable {

    class TwoProfileFake: @unchecked Sendable {
        private let lock = NSLock()
        private var sent: [String] = []
        let windows: [(id: Int, profile: String, tabs: [String])]
        init(windows: [(id: Int, profile: String, tabs: [String])] = [
            (101, "個人", (1...3).map { "https://own.example/\($0)" }),
            (202, "Work", (1...2).map { "https://work.example/\($0)" }),
        ]) {
            self.windows = windows
        }
        var scripts: [String] { lock.withLock { sent } }
        /// A window that disappears once the first enumeration has seen it: the race between a check and the action.
        var closesAfterFirstListing: Int?
        private var listings = 0

        func respond(_ script: String) throws -> String {
            lock.withLock { sent.append(script) }
            if script.contains("set windowCount to count of windows") {
                let first = lock.withLock { listings += 1; return listings == 1 }
                let open = windows.filter { first || $0.id != closesAfterFirstListing }
                return FakeEnumeration.sourceForm(open.map {
                    .titledTabs(id: $0.id, profile: $0.profile, urls: $0.tabs)
                })
            }
            // `windowAnchorScript(windowID:)`: "id GS current-tab-index", or an error for a missing id.
            if script.contains("set _id to "), let id = Self.int(after: "set _id to ", in: script) {
                guard let window = windows.first(where: { $0.id == id && $0.id != closesAfterFirstListing }) else {
                    throw SafariBrowserError.appleScriptFailed("execution error: Can’t get window id \(id). (-1728)")
                }
                // `tabAnchorScript`: "id GS tab-count"; `windowAnchorScript`: "id GS current-tab-index".
                return script.contains("count of tabs of window id _id") ? "\(id)\u{1D}\(window.tabs.count)" : "\(id)\u{1D}1"
            }
            if let id = Self.int(after: "window id ", in: script),
               !windows.contains(where: { $0.id == id }) || id == closesAfterFirstListing {
                // Measured on a real Safari: `set` on a missing object is -10006, not -1728, so the
                // navigation script's `on error` fallback surfaces it unless the window was checked first.
                if Self.setsOnTheMissingObject(script) {
                    throw SafariBrowserError.appleScriptFailed("execution error: Safari got an error: Can’t set window id \(id) to \"x\". (-10006)")
                }
                throw SafariBrowserError.appleScriptFailed("execution error: Can’t get window id \(id). (-1728)")
            }
            // A tab past the end of a window that exists.
            if let id = Self.int(after: "window id ", in: script), let tab = Self.int(after: "tab ", in: script),
               let window = windows.first(where: { $0.id == id }), tab > window.tabs.count {
                // Only reading that very tab raises early; reading its window does not.
                if Self.setsOnTheMissingObject(script.replacingOccurrences(of: "get name of window", with: "")) {
                    throw SafariBrowserError.appleScriptFailed("execution error: Safari got an error: Can’t set tab \(tab) to \"x\". (-10006)")
                }
                throw SafariBrowserError.appleScriptFailed("execution error: Can’t get tab \(tab). Invalid index. (-1719)")
            }
            return "https://own.example/1"
        }

        /// Measured on a real Safari: `set` on a missing object is -10006, not -1728 — so a script reaches it unless it
        /// read the same reference first. Measured on both verbs: `set URL`, and `set current tab` (2026-11-06, #356).
        static func setsOnTheMissingObject(_ script: String) -> Bool {
            (script.contains("set URL of") || script.contains("set current tab of")) && !script.contains("get name of ")
        }

        static func int(after marker: String, in text: String) -> Int? {
            guard let range = text.range(of: marker) else { return nil }
            return Int(text[range.upperBound...].prefix { $0.isNumber })
        }
    }

    private func run<C: AsyncParsableCommand>(_ type: C.Type, _ args: [String], on fake: TwoProfileFake) async throws {
        var command = try C.parse(args)
        let context = DaemonRequestContext(probe: { _ in .clear }, environment: [:])
        try await DaemonRequestContext.$current.withValue(context) {
            try await WindowDialogObservation.$provider.withValue({ WindowDialogObservation.unavailable(reason: "test") }) {
                try await DaemonRequestContext.$appleScriptRunner.withValue(FakeTabLists.perTab { try fake.respond($0) }) {
                    try await command.run()
                }
            }
        }
    }

    private func transcript(_ fake: TwoProfileFake) -> String { fake.scripts.joined(separator: "\n---\n") }

    // MARK: 2.1 every reference names the window by id

    func testGetURLAndClickAddressTheWindowByIDNeverTheFrontWindow() async throws {
        for (label, drive) in [
            ("get url", { (fake: TwoProfileFake) in try await self.run(GetURL.self, ["--window-id", "101"], on: fake) }),
            ("click", { (fake: TwoProfileFake) in try await self.run(ClickCommand.self, ["button", "--window-id", "101"], on: fake) }),
            ("wait --js", { (fake: TwoProfileFake) in try await self.run(WaitCommand.self, ["--window-id", "101", "--js", "1", "--timeout", "0"], on: fake) }),
        ] as [(String, (TwoProfileFake) async throws -> Void)] {
            let fake = TwoProfileFake()
            do { try await drive(fake) } catch { /* the fake's canned answers may fail later; the scripts are what matter */ }
            // The anchor read names the window as `set _id to W` / `window id _id`.
            let targeted = fake.scripts.filter {
                $0.contains("tell application \"Safari\"") && !$0.contains("set windowCount") && !$0.contains("set _id to ")
            }
            XCTAssertFalse(targeted.isEmpty, "\(label): nothing was sent:\n\(transcript(fake))")
            XCTAssertTrue(targeted.allSatisfy { $0.contains("window id 101") }, "\(label):\n\(transcript(fake))")
            XCTAssertFalse(fake.scripts.contains { $0.contains("front window") }, "\(label):\n\(transcript(fake))")
        }
    }

    /// Without `--profile` the reference itself names the window by id (no enumeration); a missing id raises in the
    /// script and is reported as a targeting miss, never answered from the front window.
    func testGetURLWithAMissingWindowIDIsATargetingMiss() async throws {
        let fake = TwoProfileFake()
        do {
            try await run(GetURL.self, ["--window-id", "9999"], on: fake)
            XCTFail("a missing window id must fail")
        } catch SafariBrowserError.documentNotFound {}
        XCTAssertFalse(fake.scripts.contains { $0.contains("front window") }, transcript(fake))
        XCTAssertEqual(fake.scripts.filter { $0.contains("window id 9999") }.count, 1, transcript(fake))
        XCTAssertFalse(fake.scripts.contains { $0.contains("set windowCount") },
                       "a miss on an id lists nothing, so it does not enumerate:\n\(transcript(fake))")
    }

    // MARK: 2.2 js anchors by id and fails closed without one

    func testJSWithAMissingWindowIDFailsBeforeAnyJavaScript() async throws {
        let fake = TwoProfileFake()
        do {
            try await run(JSCommand.self, ["--window-id", "9999", "1"], on: fake)
            XCTFail("a missing window id must fail")
        } catch let error as SafariBrowserError {
            XCTAssertTrue(error.localizedDescription.hasPrefix("No Safari document matches"), "\(error.localizedDescription)")
        }
        XCTAssertFalse(fake.scripts.contains { $0.contains("do JavaScript") }, transcript(fake))
    }

    func testJSWithAWindowIDRunsInThatWindowsCurrentTab() async throws {
        let fake = TwoProfileFake()
        do { try await run(JSCommand.self, ["--window-id", "202", "1"], on: fake) } catch {}
        let dispatches = fake.scripts.filter { $0.contains("do JavaScript") }
        XCTAssertFalse(dispatches.isEmpty, transcript(fake))
        XCTAssertTrue(dispatches.allSatisfy { $0.contains("window id 202") && !$0.contains("front window") }, transcript(fake))
    }

    // spectra-scenario: document-targeting / The title is the page's own / each target
    // spectra-scenario: page-info / Get title by window index
    // spectra-scenario: page-info / Get title with default target
    /// #599: Safari puts the profile in front of the name of a window's document. The current tab has the title alone.
    func testTheTitleIsAskedOfATab() async throws {
        for (args, reference) in [(["--window-id", "101"], "current tab of window id 101"), (["--window-id", "101", "--profile", "個人"], "current tab of window id 101"),
                                  (["--window-id", "101", "--tab-in-window", "2"], "tab 2 of window id 101"), (["--url", "own.example/3"], "tab 3 of window id 101"),
                                  (["--window", "2"], "current tab of window 2"), ([], "current tab of window 1"), (["--profile", "Work"], "current tab of window id 202")] {
            let fake = TwoProfileFake()
            try await run(GetTitle.self, args, on: fake)
            let reads = fake.scripts.filter { $0.contains("get name of") && !$0.contains("windowCount") }
            XCTAssertEqual(reads.count, 1, "\(args): \(transcript(fake))")
            XCTAssertTrue(reads.allSatisfy { $0.contains("get name of \(reference)\n") && !$0.contains("document") }, "\(args): \(transcript(fake))")
        }
        XCTAssertEqual(SafariBridge.titleReference("document of front window"), "current tab of front window")
        XCTAssertEqual(SafariBridge.titleReference("document of window 2"), "current tab of window 2")
        XCTAssertEqual(SafariBridge.titleReference("tab 3 of window id 101"), "tab 3 of window id 101")
        XCTAssertEqual(SafariBridge.titleReference("document 2"), "document 2")
    }

    /// `tabs` built its own target from `--window` and would have dropped `--window-id`, listing
    /// the front window's tabs instead.
    func testTabsListsTheWindowByIDAndFailsClosedForAMissingID() async throws {
        let fake = TwoProfileFake()
        do { try await run(TabsCommand.self, ["--window-id", "202"], on: fake) } catch {}
        let reads = fake.scripts.filter { $0.contains("count of tabs of") && !$0.contains("set windowCount") }
        XCTAssertFalse(reads.isEmpty, transcript(fake))
        XCTAssertTrue(reads.allSatisfy { $0.contains("window id 202") }, transcript(fake))

        let missing = TwoProfileFake()
        do {
            try await run(TabsCommand.self, ["--window-id", "9999"], on: missing)
            XCTFail("a missing window id must fail")
        } catch SafariBrowserError.documentNotFound {}
        XCTAssertFalse(missing.scripts.contains { $0.contains("count of tabs of") && !$0.contains("set windowCount") }, transcript(missing))
    }

    // MARK: 2.4 profile membership

    func testAWindowIDOfAnotherProfileFailsWithoutListingThatProfilesTabs() async throws {
        for args in [["--window-id", "202", "--profile", "個人"],
                     ["--window-id", "202", "--tab-in-window", "1", "--profile", "個人"]] {
            let fake = TwoProfileFake()
            do {
                try await run(GetURL.self, args, on: fake)
                XCTFail("\(args): window 202 is not in 個人")
            } catch let error as SafariBrowserError {
                guard case .documentNotFound = error else { return XCTFail("\(args): \(error)") }
                XCTAssertFalse(error.localizedDescription.contains("work.example"), error.localizedDescription)
            }
            XCTAssertFalse(fake.scripts.contains { $0.contains("window id 202") && !$0.contains("set windowCount") },
                           "\(args): nothing may be read from the other profile's window:\n\(transcript(fake))")
        }
    }

    func testAWindowIDOfTheRequestedProfileResolvesToThatTab() async throws {
        let fake = TwoProfileFake()
        try await run(GetURL.self, ["--window-id", "101", "--tab-in-window", "2", "--profile", "個人"], on: fake)
        let reads = fake.scripts.filter { !$0.contains("set windowCount") }
        XCTAssertFalse(reads.isEmpty, transcript(fake))
        XCTAssertTrue(reads.allSatisfy { $0.contains("tab 2 of window id 101") }, transcript(fake))
    }

    func testJSWithAWindowIDOfAnotherProfileFailsBeforeAnyJavaScript() async throws {
        let fake = TwoProfileFake()
        do {
            try await run(JSCommand.self, ["--window-id", "202", "--profile", "個人", "1"], on: fake)
            XCTFail("window 202 is not in 個人")
        } catch SafariBrowserError.documentNotFound {}
        XCTAssertFalse(fake.scripts.contains { $0.contains("do JavaScript") }, transcript(fake))
    }
}
