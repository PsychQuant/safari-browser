import Foundation
import XCTest
@testable import SafariBrowser

/// #320: the handshake names the binary, by the `LC_UUID` of the running image, besides the stamp of the git tree.
final class DaemonBinaryIdentityTests: XCTestCase {
    private typealias Version = DaemonProtocol.Version
    private let one = String(repeating: "a1", count: 16), other = String(repeating: "b2", count: 16)
    private func build(_ image: String?, commit: String = "abc1234", dirty: Bool = false) -> Version {
        Version(semver: "1.0.0", commit: commit, dirty: dirty, vendor: .git, image: image)
    }

    // spectra-scenario: persistent-daemon / The binary decides when both sides name it / which builds match
    // spectra-scenario: persistent-daemon / Dirty client always mismatches clean daemon / a dirty build and the daemon it started
    func testTheBinaryDecidesWhenBothSidesNameIt() {
        for (server, client, match, name) in [
            (build(one, dirty: true), build(one, dirty: true), true, "a dirty build and the daemon it started"),
            (build(one), build(one, commit: "def5678"), true, "one binary, whatever the stamp says"),
            (build(one), build(other), false, "two binaries with one stamp"),
            (build(nil), build(one), true, "a daemon from before: the stamp decides"),
            (build(nil, dirty: true), build(one, dirty: true), false, "a daemon from before, dirty"),
            (build(one), build(nil, commit: "def5678"), false, "an override of the stamp: the stamp decides"),
        ] { XCTAssertEqual(DaemonProtocol.versionsMatch(server: server, client: client), match, name) }
    }

    // spectra-scenario: persistent-daemon / The binary decides when both sides name it / what the handshake carries
    func testTheHandshakeCarriesTheImageAndStaysReadable() throws {
        let line = DaemonProtocol.encodeHandshake(version: build(one))
        XCTAssertEqual(DaemonProtocol.decodeHandshake(line)?.version, build(one))
        XCTAssertEqual(DaemonProtocol.decodeHandshakeVersion(line), build(one))
        // What a CLI from before reads: the four fields it knows, with their types.
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: line) as? [String: Any])
        let version = try XCTUnwrap((object["protocol"] as? [String: Any])?["version"] as? [String: Any])
        XCTAssertEqual(Set(version.keys), ["semver", "commit", "dirty", "vendor", "image"])
        // No image: the field is not there, as before.
        let without = DaemonProtocol.encodeHandshake(version: build(nil))
        XCTAssertFalse(String(decoding: without, as: UTF8.self).contains("image"))
        XCTAssertEqual(DaemonProtocol.decodeHandshake(without)?.version, build(nil))
        // Anything but 32 lowercase hexadecimal digits is not a handshake: the CLI runs the command itself.
        for bad in ["\"\"", "\"\(one.uppercased())\"", "\"\(one)0\"", "7", "null"] {
            let text = String(decoding: line, as: UTF8.self).replacingOccurrences(of: "\"\(one)\"", with: bad)
            XCTAssertNil(DaemonProtocol.decodeHandshake(Data(text.utf8)), bad)
            XCTAssertNil(DaemonProtocol.decodeHandshakeVersion(Data(text.utf8)), bad)
        }
    }

    // spectra-scenario: persistent-daemon / The binary decides when both sides name it / where the image comes from
    func testTheRunningImageIsNamedUnlessTheStampIsOverridden() throws {
        let running = try MCPWorkerContext.currentImageIdentifier()
        XCTAssertEqual(DaemonProtocol.resolveCurrentVersion(env: [:]).image, running)
        for key in ["SEMVER", "COMMIT", "DIRTY", "VENDOR"] {
            XCTAssertEqual(DaemonProtocol.resolveCurrentVersion(env: ["SAFARI_BROWSER_BUILD_\(key)": ""]).image, running, key)
            XCTAssertNil(DaemonProtocol.resolveCurrentVersion(env: ["SAFARI_BROWSER_BUILD_\(key)": "1"]).image, key)
        }
        // `0` clears a dirty stamp; `true` changes nothing, so it does not name an identity either.
        XCTAssertNil(DaemonProtocol.resolveCurrentVersion(env: ["SAFARI_BROWSER_BUILD_DIRTY": "0"]).image)
        XCTAssertEqual(DaemonProtocol.resolveCurrentVersion(env: ["SAFARI_BROWSER_BUILD_DIRTY": "true"]).image, running)
        XCTAssertNil(DaemonProtocol.resolveCurrentVersion(env: [:], image: { throw MCPWorkerContext.imageChangedError }).image)
    }

    // spectra-scenario: persistent-daemon / The binary decides when both sides name it / what the note says
    func testTheNotesNameTheBinaryAndDoNotCallADirtyBuildHopeless() throws {
        XCTAssertNil(DaemonProtocol.mismatchNote(daemon: build(one, dirty: true), client: build(one, dirty: true)))
        let note = try XCTUnwrap(DaemonProtocol.mismatchNote(daemon: build(other, dirty: true), client: build(one, dirty: true)))
        XCTAssertTrue(note.contains("until it is restarted") && note.contains("another build"), note)
        XCTAssertTrue(note.contains("b2b2b2b2") && note.contains("a1a1a1a1"), "one stamp, two binaries: \(note)")
        let old = try XCTUnwrap(DaemonProtocol.mismatchNote(daemon: build(nil), client: build(one, dirty: true)))
        XCTAssertTrue(old.contains("until it is restarted"), old)
        // The stamps tell the two apart: no digits of the binary.
        for (daemon, client) in [(build(other, commit: "def5678"), build(one)), (build(other, commit: "def5678", dirty: true), build(one, dirty: true))] {
            let note = try XCTUnwrap(DaemonProtocol.mismatchNote(daemon: daemon, client: client))
            XCTAssertTrue(note.contains("def5678") && !note.contains(" binary "), note)
        }
    }

    /// `self-update` replaces the file while a daemon runs, and the daemon says who it is only when the first client comes.
    // spectra-scenario: persistent-daemon / The binary decides when both sides name it / a file that was replaced
    func testADaemonNamesTheBinaryThatRunsNotTheFileInItsPlace() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("x320-" + UUID().uuidString.prefix(8))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: folder) }
        let built = Bundle(for: Self.self).bundleURL.deletingLastPathComponent().appendingPathComponent("safari-browser")
        let program = folder.appendingPathComponent("program"), next = folder.appendingPathComponent("next")
        try FileManager.default.copyItem(at: built, to: program)
        var bytes = try Data(contentsOf: built)
        let image = try MCPExecutableIdentity.imageIdentifier(header: bytes)
        let uuid = Data(stride(from: 0, to: 32, by: 2).map { UInt8(image.dropFirst($0).prefix(2), radix: 16)! })
        bytes.replaceSubrange(try XCTUnwrap(bytes.range(of: uuid)), with: Data(repeating: 0xa1, count: 16))
        XCTAssertEqual(try MCPExecutableIdentity.imageIdentifier(header: bytes), one)
        try bytes.write(to: next)

        let process = Process()
        process.executableURL = program
        process.arguments = ["daemon", "__serve", "--name", "i", "--socket-dir", folder.path]
        process.environment = ["SAFARI_BROWSER_DAEMON_IDLE_TIMEOUT": "60"]
        process.standardOutput = FileHandle.nullDevice; process.standardError = FileHandle.nullDevice
        try process.run()
        defer { process.terminate() }
        let deadline = ContinuousClock.now + .seconds(60)
        while !FileManager.default.fileExists(atPath: DaemonClient.socketPath(dir: folder.path, name: "i")), ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertEqual(rename(next.path, program.path), 0)
        let seen = LockedBox<Version?>(nil)
        while seen.get() == nil, ContinuousClock.now < deadline {
            _ = try? await DaemonClient.sendRequest(name: "i", method: "daemon.status", params: Data("{}".utf8), requestId: 1,
                                                    timeout: 10, socketDir: folder.path, handshakeObserver: { seen.set($0) })
        }
        XCTAssertEqual(seen.get()?.image, image)
    }

    /// A library that the environment has loaded first is the first image of the process, and is not the program.
    // spectra-scenario: persistent-daemon / The binary decides when both sides name it / a library loaded first
    func testALibraryThatIsLoadedFirstIsNotTheProgram() throws {
        let program = Bundle(for: Self.self).bundleURL.deletingLastPathComponent().appendingPathComponent("safari-browser")
        let image = try MCPExecutableIdentity.imageIdentifier(header: Data(contentsOf: program, options: .alwaysMapped))
        for (expected, status) in [(image, Int32(0)), (one, 64)] {
            let process = Process(), out = Pipe()
            process.executableURL = program
            process.arguments = ["--version"]
            process.environment = [MCPWorkerContext.imageKey: expected, "DYLD_INSERT_LIBRARIES": "/usr/lib/libz.1.dylib"]
            process.standardOutput = out; process.standardError = out
            try process.run()
            let text = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            process.waitUntilExit()
            XCTAssertEqual(process.terminationStatus, status, text)
        }
    }
}
