import ArgumentParser
import Foundation
import XCTest
@testable import SafariBrowser

/// #389: a tab that closes while the window list is read made `documents --json` fail with -1719 and print
/// nothing. The list is read again, up to `SafariBridge.listingReadAttempts` times in all, when Safari could
/// not get a tab or window (-1719, -1728) or one window was read twice; any other failure is not read again.
///
/// The fake fails the read before any script logic runs, so these tests show what the bridge does with such
/// an answer, not that a real Safari gives it.
final class DocumentsRereadTests: XCTestCase, @unchecked Sendable {

    /// Answers like the `FakeSafari` it wraps, except that the first reads of the window list fail, each in
    /// the way `failing` gives for it.
    private final class FlakyListing: @unchecked Sendable {
        private let lock = NSLock()
        private let fake: FakeSafari
        private var failing: [Error?]
        private var count = 0

        /// One item for each failed read, in order. `nil`: that read answers a list in which one window was
        /// read twice.
        init(failing: [Error?]) {
            self.fake = FakeSafari(windows: FakeSafari.workIsTwoAndThree)
            self.failing = failing
        }

        /// `failures` failed reads of one kind.
        convenience init(failures: Int, error: Error?) {
            self.init(failing: Array(repeating: error, count: failures))
        }

        /// What Safari answers when a window is raised during the read: window id 303 at two positions.
        private static let oneWindowTwice = FakeEnumeration.sourceForm([
            .titledTabs(id: 303, profile: "Work", urls: ["https://work.example/a1"]),
            .titledTabs(id: 101, profile: "Home", urls: ["https://home.example/1"]),
            .titledTabs(id: 303, profile: "Work", urls: ["https://work.example/a1"]),
        ])

        /// How many times the window list was asked for, failed reads included.
        var listings: Int { lock.withLock { count } }

        func run(_ script: String) throws -> String {
            if script.contains("set windowCount to count of windows") {
                // `.some(nil)`: this read fails by answering one window twice. `nil`: it does not fail.
                let failure = lock.withLock { () -> Error?? in
                    count += 1
                    return failing.isEmpty ? nil : .some(failing.removeFirst())
                }
                if let failure {
                    if let error = failure { throw error }
                    return Self.oneWindowTwice
                }
            }
            return try fake.respond(script)
        }
    }

    /// What Safari answered in the report: the per-tab read asked for a tab that had just closed.
    private static let tabGone = SafariBrowserError.appleScriptFailed(
        "2807:2852: execution error: Safari got an error: Can’t get tab 12 of window 1. Invalid index. (-1719)")
    private static let objectNotGot = SafariBrowserError.appleScriptFailed(
        "execution error: Safari got an error: Can’t get name of window 3. (-1728)")

    private func drive<T>(_ flaky: FlakyListing, _ body: () async throws -> T) async throws -> T {
        let context = DaemonRequestContext(probe: { _ in .clear }, environment: [:])
        return try await DaemonRequestContext.$current.withValue(context) {
            try await WindowDialogObservation.$provider.withValue({ WindowDialogObservation.unavailable(reason: "test") }) {
                try await DaemonRequestContext.$appleScriptRunner.withValue({ try flaky.run($0) }) { try await body() }
            }
        }
    }

    private func printed(_ body: () async throws -> Void) async throws -> String {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("stdout-\(UUID().uuidString)")
        let fd = open(url.path, O_CREAT | O_RDWR, S_IRUSR | S_IWUSR)
        guard fd >= 0 else { throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) }
        defer { close(fd); try? FileManager.default.removeItem(at: url) }
        fflush(nil)
        let saved = dup(STDOUT_FILENO)
        defer { close(saved) }
        dup2(fd, STDOUT_FILENO)
        var failure: Error?
        do { try await body() } catch { failure = error }
        fflush(nil)
        dup2(saved, STDOUT_FILENO)
        if let failure { throw failure }
        return try String(contentsOf: url, encoding: .utf8)
    }

    private func rowCount(_ json: String) throws -> Int {
        let rows = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [[String: Any]], json)
        return rows.count
    }

    // MARK: - the bridge

    func testTheListIsReadAgainWhenATabClosesDuringTheRead() async throws {
        for (failures, error) in [(1, Self.tabGone), (2, Self.tabGone), (1, Self.objectNotGot)] {
            let flaky = FlakyListing(failures: failures, error: error)
            let windows = try await drive(flaky) { try await SafariBridge.listAllWindowsRereadingOnChange() }
            XCTAssertEqual(windows.map { $0.windowID }, [101, 303, 404], "\(failures) failed reads")
            XCTAssertEqual(flaky.listings, failures + 1, "one more read after each failed one")
        }
    }

    // spectra-scenario: document-listing / every read finds a tab or window gone
    func testAListThatKeepsChangingFailsAndSaysWhy() async throws {
        let flaky = FlakyListing(failures: SafariBridge.listingReadAttempts, error: Self.tabGone)
        do {
            _ = try await drive(flaky) { try await SafariBridge.listAllWindowsRereadingOnChange() }
            XCTFail("every read failed")
        } catch SafariBrowserError.appleScriptFailed(let message) {
            XCTAssertTrue(message.hasPrefix("Safari answered that a tab or window was not there on each of 3 reads"), message)
            XCTAssertTrue(message.contains("If the same error comes back every time, it can be a tab or window that Safari cannot read."), "the cause is not stated as known: \(message)")
            XCTAssertTrue(message.contains("Can’t get tab 12 of window 1"), "the last AppleScript error is kept: \(message)")
            XCTAssertTrue(message.hasSuffix("(-1719)"), message)
        }
        XCTAssertEqual(flaky.listings, SafariBridge.listingReadAttempts, "no read after the last attempt")
    }

    /// A window raised during the read is read twice, and the decoder refuses the list (`windowsChanged`).
    func testTheListIsReadAgainWhenAWindowWasReadTwice() async throws {
        let flaky = FlakyListing(failures: 2, error: nil)
        let windows = try await drive(flaky) { try await SafariBridge.listAllWindowsRereadingOnChange() }
        XCTAssertEqual(windows.map { $0.windowID }, [101, 303, 404])
        XCTAssertEqual(flaky.listings, 3)

        let never = FlakyListing(failures: SafariBridge.listingReadAttempts, error: nil)
        do {
            _ = try await drive(never) { try await SafariBridge.listAllWindowsRereadingOnChange() }
            XCTFail("every read had a window twice")
        } catch SafariBrowserError.windowEnumerationCorrupt(_, let kind) {
            XCTAssertEqual(kind, .windowsChanged, "the decoder's own error, as it was")
        }
        XCTAssertEqual(never.listings, SafariBridge.listingReadAttempts)
    }

    /// Verify F1 of #389: the reads can fail for two reasons in one run. The error after the last read counts
    /// only the reads Safari answered "not there" on; it said "on each of 3 reads" whatever the others were.
    // spectra-scenario: document-listing / the reads fail in two ways
    func testFailuresOfTwoKindsAreCountedByKind() async throws {
        let twice: Error? = nil
        let orders: [(failing: [Error?], notThere: Int, last: String)] = [
            ([Self.tabGone, twice, Self.tabGone], 2, "Can’t get tab 12 of window 1. Invalid index. (-1719)"),
            ([twice, Self.tabGone, Self.objectNotGot], 2, "Can’t get name of window 3. (-1728)"),
            ([twice, twice, Self.tabGone], 1, "Can’t get tab 12 of window 1. Invalid index. (-1719)"),
        ]
        for (failing, notThere, last) in orders {
            let flaky = FlakyListing(failing: failing)
            do {
                _ = try await drive(flaky) { try await SafariBridge.listAllWindowsRereadingOnChange() }
                XCTFail("every read failed")
            } catch SafariBrowserError.appleScriptFailed(let message) {
                XCTAssertTrue(
                    message.hasPrefix("Safari answered that a tab or window was not there on \(notThere) of 3 reads of its tabs, "
                        + "the last read included, and one window was read twice on the rest, so no list was read."),
                    message)
                XCTAssertFalse(message.contains("on each of"), "not every read ended that way: \(message)")
                XCTAssertTrue(message.contains("If the same error comes back every time"), message)
                let kept = message.components(separatedBy: "Last error: ")
                XCTAssertEqual(kept.count, 2, message)
                XCTAssertTrue(kept.last?.hasSuffix(last) == true, "the error of the last read is the one kept: \(message)")
            }
            XCTAssertEqual(flaky.listings, SafariBridge.listingReadAttempts)
        }
    }

    /// When the last read is the one that had a window twice, the error is the decoder's own, whatever the
    /// reads before it were; and reads of two kinds followed by a good one give the list.
    // spectra-scenario: document-listing / the last read has one window at two positions
    func testTheLastReadDecidesTheErrorAndAGoodReadEndsTheReads() async throws {
        let twice: Error? = nil
        for failing in [[Self.tabGone, Self.tabGone, twice], [Self.tabGone, twice, twice], [twice, Self.tabGone, twice]] {
            let flaky = FlakyListing(failing: failing)
            do {
                _ = try await drive(flaky) { try await SafariBridge.listAllWindowsRereadingOnChange() }
                XCTFail("every read failed")
            } catch SafariBrowserError.windowEnumerationCorrupt(let reason, let kind) {
                XCTAssertEqual(kind, .windowsChanged)
                XCTAssertTrue(reason.contains("report the same window id"), "the decoder's own reason: \(reason)")
            }
            XCTAssertEqual(flaky.listings, SafariBridge.listingReadAttempts)
        }
        for failing in [[Self.tabGone, twice], [twice, Self.tabGone]] {
            let flaky = FlakyListing(failing: failing)
            let windows = try await drive(flaky) { try await SafariBridge.listAllWindowsRereadingOnChange() }
            XCTAssertEqual(windows.map { $0.windowID }, [101, 303, 404])
            XCTAssertEqual(flaky.listings, 3)
        }
    }

    /// A timeout or any other failure says nothing about a tab that went away; reading again would only
    /// make the user wait for the same failure several times.
    // spectra-scenario: document-listing / a timeout is not read again
    func testAnyOtherFailureIsNotReadAgain() async throws {
        let others: [Error] = [
            SafariBrowserError.appleScriptFailed("execution error: Safari got an error: AppleEvent timed out. (-1712)"),
            SafariBrowserError.appleScriptFailed("execution error: no code here"),
            SafariBrowserError.processTimedOut(command: "osascript", seconds: 9),
        ]
        for error in others {
            let flaky = FlakyListing(failures: 1, error: error)
            do {
                _ = try await drive(flaky) { try await SafariBridge.listAllWindowsRereadingOnChange() }
                XCTFail("\(error) must be thrown")
            } catch let thrown as SafariBrowserError {
                XCTAssertEqual(thrown.localizedDescription, (error as? SafariBrowserError)?.localizedDescription)
            }
            XCTAssertEqual(flaky.listings, 1, "\(error)")
        }
        // Nor on a later read, whatever the reads before it were.
        let timeout = SafariBrowserError.processTimedOut(command: "osascript", seconds: 9)
        for before in [[Self.tabGone], [nil], [Self.tabGone, nil]] as [[Error?]] {
            let flaky = FlakyListing(failing: before + [timeout])
            do {
                _ = try await drive(flaky) { try await SafariBridge.listAllWindowsRereadingOnChange() }
                XCTFail("the timeout must be thrown")
            } catch let thrown as SafariBrowserError {
                XCTAssertEqual(thrown.localizedDescription, timeout.localizedDescription)
            }
            XCTAssertEqual(flaky.listings, before.count + 1)
        }
    }

    /// The plain read, which the target resolvers use, is what it was: one read, and the error as it came.
    // spectra-scenario: document-listing / a command that resolves a target reads once
    func testThePlainReadDoesNotReadAgain() async throws {
        let flaky = FlakyListing(failures: 1, error: Self.tabGone)
        do {
            _ = try await drive(flaky) { try await SafariBridge.listAllWindows() }
            XCTFail("the read failed")
        } catch SafariBrowserError.appleScriptFailed(let message) {
            XCTAssertTrue(message.hasPrefix("2807:2852: execution error"), message)
        }
        XCTAssertEqual(flaky.listings, 1)
    }

    // MARK: - the two callers

    // spectra-scenario: document-listing / a tab closes during the read
    func testDocumentsJSONSucceedsWhenATabClosesDuringTheRead() async throws {
        let flaky = FlakyListing(failures: 1, error: Self.tabGone)
        let output = try await drive(flaky) {
            try await printed { try await DocumentsCommand.parse(["--json"]).run() }
        }
        XCTAssertEqual(try rowCount(output), 4, output)
        XCTAssertEqual(flaky.listings, 2)
    }

    func testTextModeDocumentsSucceedsWhenATabClosesDuringTheRead() async throws {
        let flaky = FlakyListing(failures: 1, error: Self.tabGone)
        let output = try await drive(flaky) {
            try await printed { try await DocumentsCommand.parse([]).run() }
        }
        XCTAssertTrue(output.contains("https://work.example/a2"), output)
        XCTAssertEqual(flaky.listings, 2)
    }

    /// Three failed reads: the command fails with the bridge's error and prints no list.
    func testDocumentsJSONFailsAndPrintsNothingWhenEveryReadFails() async throws {
        let flaky = FlakyListing(failures: SafariBridge.listingReadAttempts, error: Self.tabGone)
        var output = "not run"
        do {
            output = try await drive(flaky) {
                try await printed { try await DocumentsCommand.parse(["--json"]).run() }
            }
            XCTFail("every read failed, but the command printed: \(output)")
        } catch SafariBrowserError.appleScriptFailed(let message) {
            XCTAssertTrue(message.hasPrefix("Safari answered that a tab or window was not there"), message)
        }
        XCTAssertEqual(flaky.listings, SafariBridge.listingReadAttempts)
    }

    func testTheExecDocumentsStepSucceedsWhenATabClosesDuringTheRead() async throws {
        let flaky = FlakyListing(failures: 1, error: Self.tabGone)
        let output = try await drive(flaky) {
            try await InProcessStepDispatcher().dispatch(cmd: "documents", args: [], sharedTargetArgs: [])
        }
        XCTAssertEqual(try rowCount(output), 4, output)
        XCTAssertEqual(flaky.listings, 2)
    }
}
