import ArgumentParser
import Foundation
import XCTest
@testable import SafariBrowser

/// #389: a tab that closes while the window list is read made `documents --json` fail with -1719 and print
/// nothing. The list is read again, up to `SafariBridge.listingReadAttempts` times in all; a failure that is
/// not "that tab or window is not there" is not read again.
final class DocumentsRereadTests: XCTestCase, @unchecked Sendable {

    /// Answers like the `FakeSafari` it wraps, except that the first `failures` reads of the window list fail.
    private final class FlakyListing: @unchecked Sendable {
        private let lock = NSLock()
        private let fake: FakeSafari
        private let error: Error
        private var remaining: Int
        private var count = 0

        init(failures: Int, error: Error) {
            self.fake = FakeSafari(windows: FakeSafari.workIsTwoAndThree)
            self.remaining = failures
            self.error = error
        }

        /// How many times the window list was asked for, failed reads included.
        var listings: Int { lock.withLock { count } }

        func run(_ script: String) throws -> String {
            if script.contains("set windowCount to count of windows") {
                let fails = lock.withLock { () -> Bool in
                    count += 1
                    guard remaining > 0 else { return false }
                    remaining -= 1
                    return true
                }
                if fails { throw error }
            }
            return try fake.respond(script)
        }
    }

    /// What Safari answered in the report: the per-tab read asked for a tab that had just closed.
    private static let tabGone = SafariBrowserError.appleScriptFailed(
        "2807:2852: execution error: Safari got an error: Can’t get tab 12 of window 1. Invalid index. (-1719)")
    private static let windowGone = SafariBrowserError.appleScriptFailed(
        "execution error: Safari got an error: Can’t get window 3. (-1728)")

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
        for (failures, error) in [(1, Self.tabGone), (2, Self.tabGone), (1, Self.windowGone)] {
            let flaky = FlakyListing(failures: failures, error: error)
            let windows = try await drive(flaky) { try await SafariBridge.listAllWindowsRereadingOnChange() }
            XCTAssertEqual(windows.map { $0.windowID }, [101, 303, 404], "\(failures) failed reads")
            XCTAssertEqual(flaky.listings, failures + 1, "one more read after each failed one")
        }
    }

    func testAListThatKeepsChangingFailsAndSaysWhy() async throws {
        let flaky = FlakyListing(failures: SafariBridge.listingReadAttempts, error: Self.tabGone)
        do {
            _ = try await drive(flaky) { try await SafariBridge.listAllWindowsRereadingOnChange() }
            XCTFail("every read failed")
        } catch SafariBrowserError.appleScriptFailed(let message) {
            XCTAssertTrue(message.contains("a tab or window closed while Safari's tabs were being read"), message)
            XCTAssertTrue(message.contains("Can’t get tab 12 of window 1"), "the last AppleScript error is kept: \(message)")
            XCTAssertTrue(message.hasSuffix("(-1719)"), message)
        }
        XCTAssertEqual(flaky.listings, SafariBridge.listingReadAttempts, "no read after the last attempt")
    }

    /// A timeout or any other failure says nothing about a tab that went away; reading again would only
    /// make the user wait for the same failure several times.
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
    }

    /// The plain read, which the target resolvers use, is what it was: one read, and the error as it came.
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

    func testDocumentsJSONSucceedsWhenATabClosesDuringTheRead() async throws {
        let flaky = FlakyListing(failures: 1, error: Self.tabGone)
        let output = try await drive(flaky) {
            try await printed { try await DocumentsCommand.parse(["--json"]).run() }
        }
        XCTAssertEqual(try rowCount(output), 4, output)
        XCTAssertEqual(flaky.listings, 2)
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
