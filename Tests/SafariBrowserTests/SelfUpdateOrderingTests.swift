import Darwin
import Security
import XCTest

@testable import SafariBrowser

/// #319: three orderings of `self-update` that the earlier tests could not tell
/// apart from the first (round 0) implementation. Each test here fails on that
/// order and passes on the current one.
final class SelfUpdateOrderingTests: XCTestCase {
    /// A fake source that makes the install directory read-only as soon as the
    /// binary has been downloaded, so any later write there fails.
    private final class ReadOnlyAfterDownload: SelfUpdateReleaseSource, @unchecked Sendable {
        let inner: FakeReleaseSource
        let directory: String
        init(_ inner: FakeReleaseSource, directory: String) { self.inner = inner; self.directory = directory }
        func latest() async throws -> SelfUpdateRelease { try await inner.latest() }
        func download(_ url: URL, limit: Int) async throws -> Data {
            let data = try await inner.download(url, limit: limit)
            if url.lastPathComponent == SelfUpdateConstants.binaryAssetName { chmod(directory, 0o555) }
            return data
        }
    }

    /// 1. The checksum is compared before anything is written to the install
    /// directory. With the directory read-only after the download, comparing
    /// first reports the mismatch; staging first (round 0) fails to write.
    func testChecksumIsComparedBeforeAnythingIsWritten() async throws {
        let fixture = try InstallFixture(); defer { fixture.cleanup() }
        let dir = fixture.target.deletingLastPathComponent().path
        let source = ReadOnlyAfterDownload(FakeReleaseSource(checksum: String(repeating: "0", count: 64)), directory: dir)
        let updater = SelfUpdater(installedVersion: "v2.7.0", executable: fixture.target, source: source,
                                  verifier: SelfUpdateSignatureVerifier(checkInstalled: { _ in }, checkCandidate: { _, _ in }),
                                  probe: { _ in "v2.8.0" },
                                  daemons: SelfUpdateDaemonStopper(stopAll: { SelfUpdateDaemonReport(directory: nil, results: []) }))
        await assertThrows(try await updater.update()) {
            guard case SelfUpdateError.checksumMismatch = $0 else { return XCTFail("\($0)") }
        }
        chmod(dir, 0o755)
        XCTAssertEqual(fixture.bytes, Data("old-binary\n".utf8))
    }

    /// Control for test 1: with a matching checksum the same read-only directory
    /// does stop the write, so test 1 would see it if the write came first.
    func testReadOnlyDirectoryAfterTheDownloadStopsStaging() async throws {
        let fixture = try InstallFixture(); defer { fixture.cleanup() }
        let dir = fixture.target.deletingLastPathComponent().path
        let source = ReadOnlyAfterDownload(FakeReleaseSource(), directory: dir)
        let updater = SelfUpdater(installedVersion: "v2.7.0", executable: fixture.target, source: source,
                                  verifier: SelfUpdateSignatureVerifier(checkInstalled: { _ in }, checkCandidate: { _, _ in }),
                                  probe: { _ in "v2.8.0" },
                                  daemons: SelfUpdateDaemonStopper(stopAll: { SelfUpdateDaemonReport(directory: nil, results: []) }))
        await assertThrows(try await updater.update()) {
            guard case SelfUpdateError.staging = $0 else { return XCTFail("\($0)") }
        }
        chmod(dir, 0o755)
    }

    /// 2. The old `<target>.previous` (a regular file) is replaced only once the
    /// new backup exists. An immutable target cannot be hard-linked, so the
    /// backup cannot be made: the current order leaves the old `.previous`; the
    /// round 0 order (unlink `.previous`, then link) has already removed it.
    func testOldPreviousFileSurvivesWhenTheTargetCannotBeLinked() throws {
        let fixture = try InstallFixture()
        defer { chflags(fixture.target.path, 0); fixture.cleanup() }
        let dir = fixture.target.deletingLastPathComponent()
        let previous = fixture.target.path + ".previous"
        try Data("older\n".utf8).write(to: URL(fileURLWithPath: previous))
        let staged = try SelfUpdater.stage(Data("new\n".utf8), in: dir)
        defer { unlink(staged.path) }
        XCTAssertEqual(chflags(fixture.target.path, UInt32(UF_IMMUTABLE)), 0)
        let probe = dir.appendingPathComponent("link-probe").path
        XCTAssertNotEqual(link(fixture.target.path, probe), 0, "precondition: an immutable file cannot be hard-linked")
        unlink(probe)

        XCTAssertThrowsError(try SelfUpdater.install(staged: staged, over: fixture.target)) {
            guard case SelfUpdateError.backup = $0 else { return XCTFail("\($0)") }
        }
        XCTAssertEqual(try Data(contentsOf: URL(fileURLWithPath: previous)), Data("older\n".utf8))
        XCTAssertEqual(fixture.bytes, Data("old-binary\n".utf8))
        let names = try FileManager.default.contentsOfDirectory(atPath: dir.path)
        XCTAssertFalse(names.contains { $0.hasPrefix(SelfUpdateConstants.backupStagingPrefix) }, "\(names)")
    }

    /// 3. A plain `mv` over a running binary. The static code of a process is
    /// read from the path it was started from, so after the move a hash
    /// comparison alone (round 0) compares the new file with itself and passes;
    /// `SecCodeCheckValidity` on the running code refuses. The check runs on a
    /// child process's code, the same kind of object `SecCodeCopySelf` returns.
    func testAPlainMoveOverARunningBinaryIsRefused() throws {
        let dir = try scratchDirectory("self-update-mv"); defer { try? FileManager.default.removeItem(at: dir) }
        let installed = dir.appendingPathComponent("installed"), replacement = dir.appendingPathComponent("replacement")
        try MachOFixture.build(installed, main: "sleep(30); return 0;", runtime: false)
        try MachOFixture.build(replacement, main: "return 1;", runtime: false)
        let process = Process()
        process.executableURL = installed
        try process.run()
        defer {
            if process.isRunning { kill(process.processIdentifier, SIGKILL) }
            process.waitUntilExit()
        }
        // A fresh code object for each check, as `SecCodeCopySelf` gives one per
        // run: a code object keeps the static code it has already read.
        func childCode() throws -> SecCode {
            var guest: SecCode?
            let status = SecCodeCopyGuestWithAttributes(
                nil, [kSecGuestAttributePid as String: NSNumber(value: process.processIdentifier)] as CFDictionary, [], &guest)
            return try XCTUnwrap(guest, "no code object for the child, status \(status)")
        }

        XCTAssertNoThrow(try SelfUpdateSignatureVerifier.requireRunningCodeIs(installed, running: try childCode()),
                         "before the move, the file at the path is the running code")
        XCTAssertEqual(rename(replacement.path, installed.path), 0)
        XCTAssertTrue(process.isRunning, "the child still runs the old code")
        let moved = try childCode()
        XCTAssertThrowsError(try SelfUpdateSignatureVerifier.requireRunningCodeIs(installed, running: moved)) {
            XCTAssertEqual($0 as? SelfUpdateError, .installedChanged(installed.path))
        }
    }
}
