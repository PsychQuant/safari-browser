import Foundation
import XCTest
@testable import SafariBrowser

/// Exercise the command's read-only native preparation, before UI or clipboard
/// effects. The fixture reorders windows after its first enumeration.
final class NativeUploadProfileResolutionTests: XCTestCase, @unchecked Sendable {
    private final class Windows: @unchecked Sendable {
        private let lock = NSLock()
        private var count = 0
        private var scalarReads = 0
        let duplicateWork: Bool
        init(duplicateWork: Bool = false) { self.duplicateWork = duplicateWork }
        var enumerations: Int { lock.withLock { count } }
        var positionalReads: Int { lock.withLock { scalarReads } }
        func respond(_ script: String) throws -> String {
            if script == SafariBridge.listAllWindowsScript {
                let n = lock.withLock { count += 1; return count }
                var rows: [[String]] = n == 1
                    ? [["1", "1", "1", "https://personal.test/", "Personal", "Personal — Personal", "41"],
                       ["2", "1", "1", "https://work.test/upload", "Upload", "Work — Upload", "42"]]
                    : [["1", "1", "1", "https://work.test/upload", "Upload", "Work — Upload", "42"],
                       ["2", "1", "1", "https://personal.test/", "Personal", "Personal — Personal", "41"]]
                if duplicateWork { rows.append(["3", "1", "1", "https://work.test/upload", "Other", "Work — Other", "43"]) }
                return rows.map { $0.joined(separator: "\u{1D}") + "\u{1E}" }.joined()
            }
            if script.contains("get id of window 1") {
                return lock.withLock { scalarReads += 1; return count == 0 ? "41" : "42" }
            }
            if script.contains("get id of window 2") {
                return lock.withLock { scalarReads += 1; return count == 0 ? "42" : "41" }
            }
            throw NSError(domain: "OwnedProfileFixture", code: 1)
        }
    }

    private func plan(_ flags: [String], windows: Windows) async throws -> (
        resolved: SafariBridge.ResolvedWindowTarget, constraint: NativeUploadTargetConstraint?
    ) {
        let command = try UploadCommand.parse(["--native"] + flags + ["#owned", "/tmp/owned-profile-fixture.txt"])
        let context = DaemonRequestContext(probe: { _ in .clear }, environment: [:])
        return try await DaemonRequestContext.$current.withValue(context) {
            try await DaemonRequestContext.$appleScriptRunner.withValue({ try windows.respond($0) }) {
                try await command.resolveNativeRequestTarget()
            }
        }
    }

    func testProfileWindowReorderKeepsRequestedProfileBeforeNativeCapture() async throws {
        for flags in [["--profile", "Work"], ["--profile", "Work", "--window", "1"]] {
            let windows = Windows()
            let result = try await plan(flags, windows: windows)
            XCTAssertEqual(result.resolved.windowID, 42, "z-order changes must not select another profile's window")
            let constraint = try XCTUnwrap(result.constraint)
            XCTAssertEqual(constraint.profile, "Work")
            XCTAssertFalse(constraint.matches(url: "https://work.test/upload", windowName: "Personal — Upload"))
            XCTAssertEqual(windows.enumerations, 1)
            XCTAssertEqual(windows.positionalReads, 0, "keep the first stable ID instead of reading a z-order slot again")
            let request = NativeUploadRequest(selector: "#owned", path: "/tmp/owned-profile-fixture.txt",
                fileSize: 5, modificationTimeMilliseconds: 123000, clipboardChangeCount: 1,
                window: result.resolved.windowIndex, timeout: 1, nonce: UUID().uuidString,
                windowID: try XCTUnwrap(result.resolved.windowID), tabIndex: result.resolved.anchorTabIndex,
                deadlineUptime: ProcessInfo.processInfo.systemUptime + 1, targetConstraint: constraint)
            let decoded = try NativeUploadRequest.decode(request.encodedArgument())
            XCTAssertEqual(decoded.targetConstraint?.profile, "Work")
            XCTAssertEqual(decoded.windowID, 42)
        }
    }

    func testMatcherDocumentAndCompositeProfileTargetsKeepTheSameBoundary() async throws {
        for flags in [["--url", "work.test"], ["--url-exact", "https://work.test/upload"],
                      ["--url-endswith", "/upload"], ["--url-regex", "work[.]test/upload$"],
                      ["--document", "1"], ["--window", "1", "--tab-in-window", "1"]] {
            let windows = Windows()
            let result = try await plan(["--profile", "Work"] + flags, windows: windows)
            let constraint = try XCTUnwrap(result.constraint)
            XCTAssertEqual(result.resolved.windowID, 42)
            XCTAssertEqual(constraint.profile, "Work")
            XCTAssertTrue(constraint.matches(url: "https://work.test/upload", windowName: "Work — Upload"))
            if flags[0].hasPrefix("--url") {
                XCTAssertFalse(constraint.matches(url: "https://elsewhere.test/", windowName: "Work — Upload"))
            }
            XCTAssertEqual(windows.enumerations, 1)
            XCTAssertEqual(windows.positionalReads, 0)
        }
    }

    func testUnconstrainedWindowKeepsItsExistingSingleIDRead() async throws {
        for flags in [[], ["--window", "1"]] as [[String]] {
            let windows = Windows()
            let result = try await plan(flags, windows: windows)
            XCTAssertEqual(result.resolved.windowID, 41)
            XCTAssertNil(result.constraint)
            XCTAssertEqual(windows.enumerations, 0)
            XCTAssertEqual(windows.positionalReads, 1)
        }
    }

    func testAmbiguousProfileURLStillRefusesWithoutPositionalFallback() async {
        let windows = Windows(duplicateWork: true)
        do {
            _ = try await plan(["--profile", "Work", "--url", "work.test"], windows: windows)
            XCTFail("an ambiguous profile URL must remain rejected")
        } catch SafariBrowserError.ambiguousWindowMatch { } catch { XCTFail("unexpected error: \(error)") }
        XCTAssertEqual(windows.enumerations, 1)
        XCTAssertEqual(windows.positionalReads, 0)
    }
}
