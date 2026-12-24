import XCTest

@testable import SafariBrowser

/// #317: the hardened-runtime gate reads every slice of a universal binary,
/// not only the default (host) one. Fixtures are thin ad-hoc-signed binaries
/// joined with `lipo`, each slice keeping its own signature.
final class SelfUpdateUniversalRuntimeTests: XCTestCase {
    #if arch(arm64)
    private let hostArch = "arm64", otherArch = "x86_64"
    #else
    private let hostArch = "x86_64", otherArch = "arm64"
    #endif

    private func universal(in dir: URL, hostRuntime: Bool, otherRuntime: Bool) throws -> URL {
        let host = dir.appendingPathComponent("host"), other = dir.appendingPathComponent("other")
        try MachOFixture.build(host, main: "return 0;", runtime: hostRuntime, arch: hostArch)
        try MachOFixture.build(other, main: "return 0;", runtime: otherRuntime, arch: otherArch)
        let fat = dir.appendingPathComponent("fat")
        try MachOFixture.universal(fat, slices: [host, other])
        return fat
    }

    /// The case the old check let through: its default slice has the runtime,
    /// so reading that slice alone passes.
    func testRuntimeMissingOnlyOnTheOtherSliceIsRefused() throws {
        let dir = try scratchDirectory("self-update-fat-other"); defer { try? FileManager.default.removeItem(at: dir) }
        let fat = try universal(in: dir, hostRuntime: true, otherRuntime: false)
        XCTAssertEqual(try SelfUpdateSignatureVerifier.architectures(of: fat).count, 2)
        XCTAssertNoThrow(try SelfUpdateSignatureVerifier.requireHardenedRuntime(dir.appendingPathComponent("host")),
                         "the host slice alone has the runtime")
        XCTAssertThrowsError(try SelfUpdateSignatureVerifier.requireHardenedRuntime(fat)) {
            XCTAssertEqual($0 as? SelfUpdateError, .candidateMissingRuntime)
        }
    }

    func testRuntimeMissingOnTheHostSliceIsRefused() throws {
        let dir = try scratchDirectory("self-update-fat-host"); defer { try? FileManager.default.removeItem(at: dir) }
        let fat = try universal(in: dir, hostRuntime: false, otherRuntime: true)
        XCTAssertThrowsError(try SelfUpdateSignatureVerifier.requireHardenedRuntime(fat)) {
            XCTAssertEqual($0 as? SelfUpdateError, .candidateMissingRuntime)
        }
    }

    func testRuntimeOnEverySliceIsAccepted() throws {
        let dir = try scratchDirectory("self-update-fat-both"); defer { try? FileManager.default.removeItem(at: dir) }
        let fat = try universal(in: dir, hostRuntime: true, otherRuntime: true)
        XCTAssertNoThrow(try SelfUpdateSignatureVerifier.requireHardenedRuntime(fat))
    }

    func testAThinBinaryListsNoSlicesAndIsCheckedAsBefore() throws {
        let dir = try scratchDirectory("self-update-thin"); defer { try? FileManager.default.removeItem(at: dir) }
        let thin = dir.appendingPathComponent("thin")
        try MachOFixture.build(thin, main: "return 0;", runtime: true)
        XCTAssertEqual(try SelfUpdateSignatureVerifier.architectures(of: thin), [])
        XCTAssertNoThrow(try SelfUpdateSignatureVerifier.requireHardenedRuntime(thin))
    }

    func testATruncatedUniversalHeaderIsRefused() throws {
        let dir = try scratchDirectory("self-update-fat-cut"); defer { try? FileManager.default.removeItem(at: dir) }
        let cut = dir.appendingPathComponent("cut")
        // Magic and a count of two slices, then only half of the first entry.
        let bytes: [UInt8] = [0xCA, 0xFE, 0xBA, 0xBE, 0, 0, 0, 2] + [UInt8](repeating: 0, count: 10)
        try Data(bytes).write(to: cut)
        XCTAssertThrowsError(try SelfUpdateSignatureVerifier.architectures(of: cut)) {
            guard case SelfUpdateError.candidateRequirement = $0 else { return XCTFail("\($0)") }
        }
    }
}
