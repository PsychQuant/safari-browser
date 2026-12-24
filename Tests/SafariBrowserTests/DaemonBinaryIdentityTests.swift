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
        XCTAssertEqual(DaemonProtocol.resolveCurrentVersion(env: ["SAFARI_BROWSER_BUILD_DIRTY": ""]).image, running)
        for key in ["SEMVER", "COMMIT", "DIRTY", "VENDOR"] {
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
        XCTAssertEqual(build(one).description(besides: build(other, commit: "def5678")), build(one).description)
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
