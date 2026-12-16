import Foundation
import XCTest
@testable import SafariBrowser

/// #372: a chunked read makes several round trips (store, length, one read per chunk, cleanup). Under
/// `--profile` every one of them has to address the tab the store addressed. A positional target means
/// "the profile's window N" only while the profile is passed along; the follow-up reads did not pass it, so
/// they went to Safari's window N, or to Safari's front window, which can belong to another profile.
///
/// The fake keeps a page per window, so a result parked in one window is not there when another is read:
/// the tests see what a user would (the text that comes back), not only which window a script names.
final class ChunkedReadProfileTargetTests: XCTestCase, @unchecked Sendable {

    /// One page per window id. `do JavaScript` scripts are answered from the page of the window they
    /// address; every other script goes to the `FakeSafari`.
    private final class Pages: @unchecked Sendable {
        private let lock = NSLock()
        private let fake: FakeSafari
        private let windowIDs: [Int]
        private var slots: [Int: [String: String]] = [:]
        private var addressed: [Int] = []

        init(_ fake: FakeSafari, windows: [FakeSafari.Window]) {
            self.fake = fake
            self.windowIDs = windows.map { $0.id }
        }

        /// The window id each `do JavaScript` addressed, in order.
        var windowsAddressed: [Int] { lock.withLock { addressed } }

        /// The windows that still hold a result slot.
        var windowsWithSlots: [Int] { lock.withLock { slots.filter { !$0.value.isEmpty }.keys.sorted() } }

        /// What the expression evaluates to in a window's page: longer than one chunk, and different per window.
        static func text(in windowID: Int) -> String {
            "window \(windowID):" + String(repeating: "x", count: ResultSlot.chunkSize + 1_000)
        }

        private static func int(after marker: String, in text: String) -> Int? {
            guard let range = text.range(of: marker) else { return nil }
            return Int(text[range.upperBound...].prefix { $0.isNumber })
        }

        private static func slotKey(in script: String) -> String? {
            let marker = "window." + ResultSlot.keyPrefix
            guard let range = script.range(of: marker) else { return nil }
            let rest = script[range.upperBound...].prefix { $0.isASCII && ($0.isNumber || $0.isLetter) }
            return ResultSlot.keyPrefix + String(rest)
        }

        private func windowID(addressedBy script: String) throws -> Int {
            guard let mark = script.range(of: "\" in ", options: .backwards) else {
                throw SafariBrowserError.appleScriptFailed("test: no target in:\n\(script)")
            }
            let ref = String(script[mark.upperBound...].prefix { $0 != "\n" })
            if let id = Self.int(after: "window id ", in: ref) { return id }
            if ref.contains("front window"), let first = windowIDs.first { return first }
            if let n = Self.int(after: "of window ", in: ref), n >= 1, n <= windowIDs.count { return windowIDs[n - 1] }
            throw SafariBrowserError.appleScriptFailed("test: no window in the target `\(ref)`")
        }

        func run(_ script: String) async throws -> String {
            guard script.contains("do JavaScript") else {
                let fake = self.fake
                let passThrough = FakeTabLists.perTab { try fake.respond($0) }
                return try await passThrough(script)
            }
            let id = try windowID(addressedBy: script)
            guard let key = Self.slotKey(in: script) else {
                lock.withLock { addressed.append(id) }
                return ""
            }
            return lock.withLock { () -> String in
                addressed.append(id)
                let stored = slots[id]?[key]
                if script.contains("s.len = r.length") {
                    slots[id, default: [:]][key] = Self.text(in: id)
                    return ""
                }
                if script.contains("s.started ?") {
                    return stored.map { "idle:\($0.utf16.count)" } ?? "gone"
                }
                if script.contains("t.substring(a, e)") {
                    guard let stored,
                          let total = Self.int(after: "s.text.length !== ", in: script), stored.utf16.count == total,
                          let offset = Self.int(after: ", a = ", in: script), offset >= 0, offset < total else { return "" }
                    let end = min(offset + ResultSlot.chunkSize, total)
                    let units = Array(stored.utf16)[offset..<end]
                    return "\(end):" + String(decoding: units, as: UTF16.self) + "\u{1E}"
                }
                if script.contains("delete window." + ResultSlot.keyPrefix) {
                    slots[id]?[key] = nil
                    return ""
                }
                // The length read.
                return stored.map { "\($0.utf16.count)" } ?? JSWrapper.lenUnsetSentinel
            }
        }
    }

    private struct Outcome {
        let result: Result<String, Error>
        let pages: Pages
        let fake: FakeSafari
    }

    /// Work's windows are Safari windows 2 (id 303) and 3 (id 404); Safari's front window (id 101) is Home's.
    private func chunkedRead(_ target: SafariBridge.TargetDocument, profile: String?) async -> Outcome {
        let fake = FakeSafari(windows: FakeSafari.workIsTwoAndThree)
        let pages = Pages(fake, windows: FakeSafari.workIsTwoAndThree)
        let result: Result<String, Error>
        do {
            let text = try await fake.drive {
                try await DaemonRequestContext.$appleScriptRunner.withValue({ try await pages.run($0) }) {
                    try await SafariBridge.doJavaScriptLarge("document.title", target: target, profile: profile)
                }
            }
            result = .success(text)
        } catch {
            result = .failure(error)
        }
        return Outcome(result: result, pages: pages, fake: fake)
    }

    private func assertEveryRoundTrip(
        of outcome: Outcome, addresses windowID: Int, _ what: String,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        let addressed = outcome.pages.windowsAddressed
        switch outcome.result {
        case .success(let text):
            XCTAssertTrue(text == Pages.text(in: windowID),
                          "\(what): the result is not window \(windowID)'s (it starts `\(text.prefix(12))`, \(text.utf16.count) units)",
                          file: file, line: line)
        case .failure(let error):
            XCTFail("\(what): \(error); windows addressed: \(addressed)", file: file, line: line)
        }
        XCTAssertEqual(Set(addressed), [windowID], "\(what): every round trip goes to one window: \(addressed)",
                       file: file, line: line)
        // Store, length, two chunks, cleanup.
        XCTAssertGreaterThanOrEqual(addressed.count, 5, "\(what): \(addressed)", file: file, line: line)
        XCTAssertEqual(outcome.pages.windowsWithSlots, [], "\(what): the slot is removed where it was made",
                       file: file, line: line)
    }

    /// `--window 2 --profile Work` is Work's second window (id 404), which is Safari's window 3.
    func testAWindowNumberUnderAProfileIsReadWhereItWasStored() async {
        let outcome = await chunkedRead(.windowIndex(2), profile: "Work")
        assertEveryRoundTrip(of: outcome, addresses: 404, ".windowIndex(2) --profile Work")
        XCTAssertLessThanOrEqual(outcome.fake.listings, 2, "one resolution for the call, and the store's own profile check")
    }

    /// `--profile Work` alone is Work's first window (id 303); Safari's front window is Home's.
    func testTheFrontWindowUnderAProfileIsReadWhereItWasStored() async {
        let outcome = await chunkedRead(.frontWindow, profile: "Work")
        assertEveryRoundTrip(of: outcome, addresses: 303, ".frontWindow --profile Work")
        XCTAssertLessThanOrEqual(outcome.fake.listings, 2, "one resolution for the call, and the store's own profile check")
    }

    /// `--window 2 --tab-in-window 1 --profile Work` is tab 1 of Work's second window (id 404).
    func testAWindowTabUnderAProfileIsReadWhereItWasStored() async {
        let outcome = await chunkedRead(.windowTab(window: 2, tabInWindow: 1), profile: "Work")
        assertEveryRoundTrip(of: outcome, addresses: 404, ".windowTab(2, 1) --profile Work")
        XCTAssertLessThanOrEqual(outcome.fake.listings, 2, "one resolution for the call, not one per round trip")
    }

    /// Without `--profile` nothing changes: window 2 is Safari's window 2 (id 303), and no window list is read.
    func testWithoutAProfileAWindowNumberIsSafarisOwn() async {
        let outcome = await chunkedRead(.windowIndex(2), profile: nil)
        assertEveryRoundTrip(of: outcome, addresses: 303, ".windowIndex(2)")
        XCTAssertEqual(outcome.fake.listings, 0, "a window number without a profile needs no enumeration")
    }
}
