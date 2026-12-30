import Foundation
import XCTest
@testable import SafariBrowser

final class DaemonRequestLimitCodecTests: XCTestCase {
    private func header(_ scalar: String?) -> Data {
        let field = scalar.map { ",\"maxRequestLineBytes\":" + $0 } ?? ""
        return Data((#"{"protocol":{"version":{"semver":"2.1.3","commit":"abc","dirty":false,"vendor":"git"}"# + field + "}}").utf8)
    }

    func testLimitScalarsArePositiveExactIntegers() throws {
        for (raw, expected) in [("1", 1), ("1024", 1024),
                                ("9007199254740993", 9007199254740993),
                                (String(Int.max), Int.max)] {
            let decoded = try XCTUnwrap(DaemonProtocol.decodeHandshake(header("\"" + raw + "\"")), raw)
            XCTAssertEqual(decoded.maxRequestLineBytes, expected, raw)
        }
        for raw in ["null", "true", "false", "1", "0", "-1", "1.5", "1e3",
                    "9007199254740993.5", "9223372036854775808", "1e99", "{}", "[]"] {
            XCTAssertNil(DaemonProtocol.decodeHandshake(header(raw)), raw)
        }
        for value in ["", "0", "-1", "+1", "01", " 1", "1 ", "1.0", "1e3", "١", "１",
                      "9007199254740993.5", "9223372036854775808", String(repeating: "9", count: 100)] {
            XCTAssertNil(DaemonProtocol.decodeHandshake(header("\"" + value + "\"")), value)
        }
    }

    func testAbsentLimitRetainsVersionAndUnknownFieldsAreIgnored() throws {
        let legacy = try XCTUnwrap(DaemonProtocol.decodeHandshake(header(nil)))
        XCTAssertNil(legacy.maxRequestLineBytes)
        XCTAssertEqual(legacy.version, version)
        let extra = Data(String(decoding: header("\"1024\""), as: UTF8.self).replacingOccurrences(
            of: "\"protocol\":{", with: "\"protocol\":{\"future\":true,").utf8)
        XCTAssertEqual(DaemonProtocol.decodeHandshake(extra)?.maxRequestLineBytes, 1024)
    }

    /// The version that `header` announces.
    private let version = DaemonProtocol.Version(semver: "2.1.3", commit: "abc", dirty: false, vendor: .git)

    /// What a CLI from just before #320 decodes the handshake with, copied from it (`DaemonProtocol.Handshake`, #543). It
    /// has to go on reading ours, to stop this daemon.
    private struct EnvelopeBefore320: Decodable {
        enum Vendor: String, Codable { case git, tarball, homebrew, source }
        struct Version: Codable {
            let semver: String
            let commit: String
            let dirty: Bool
            let vendor: Vendor
        }
        struct Handshake: Decodable {
            let version: Version
            let maxRequestLineBytes: Int?
            let capabilities: Set<String>

            private enum CodingKeys: String, CodingKey { case version, maxRequestLineBytes, capabilities }

            init(from decoder: Decoder) throws {
                let fields = try decoder.container(keyedBy: CodingKeys.self)
                version = try fields.decode(Version.self, forKey: .version)
                capabilities = fields.contains(.capabilities) ? Set(try fields.decode([String].self, forKey: .capabilities)) : []
                if fields.contains(.maxRequestLineBytes) {
                    let text = try fields.decode(String.self, forKey: .maxRequestLineBytes)
                    guard let first = text.utf8.first, (49...57).contains(first),
                          text.utf8.allSatisfy({ (48...57).contains($0) }), let limit = Int(text) else {
                        throw DecodingError.dataCorruptedError(forKey: .maxRequestLineBytes, in: fields, debugDescription: "not a limit")
                    }
                    maxRequestLineBytes = limit
                } else {
                    maxRequestLineBytes = nil
                }
            }
        }
        let metadata: Handshake
        private enum CodingKeys: String, CodingKey { case metadata = "protocol" }
    }

    private func readBefore320(_ line: Data) throws -> DaemonProtocol.Version {
        let old = try JSONDecoder().decode(EnvelopeBefore320.self, from: line).metadata.version
        return .init(semver: old.semver, commit: old.commit, dirty: old.dirty, vendor: try XCTUnwrap(.init(rawValue: old.vendor.rawValue)))
    }

    func testEncodingIsCompatibleWithLegacyVersionDecoder() throws {
        XCTAssertEqual(try readBefore320(header(nil)), version)
        let now = DaemonProtocol.Version(semver: version.semver, commit: version.commit, dirty: version.dirty, vendor: version.vendor,
                                         image: String(repeating: "a1", count: 16))
        let line = DaemonProtocol.encodeHandshake(version: now, maxRequestLineBytes: 1024, capabilities: DaemonProtocol.serverCapabilities)
        XCTAssertEqual(try readBefore320(line), version)
        let old = try JSONDecoder().decode(EnvelopeBefore320.self, from: line).metadata
        XCTAssertEqual(old.maxRequestLineBytes, 1024)
        XCTAssertEqual(old.capabilities, Set(DaemonProtocol.serverCapabilities))
        for limit in [nil, 1024, Int.max] as [Int?] {
            let encoded = DaemonProtocol.encodeHandshake(version: version, maxRequestLineBytes: limit)
            XCTAssertEqual(try readBefore320(encoded), version)
            let decoded = try XCTUnwrap(DaemonProtocol.decodeHandshake(encoded))
            XCTAssertEqual(decoded.version, version)
            XCTAssertEqual(decoded.maxRequestLineBytes, limit)
        }
    }

    func testMalformedVersionDoesNotBecomeValidWithLimit() {
        for replacement in ["\"dirty\":0", "\"dirty\":1", "\"dirty\":null", "\"dirty\":\"false\""] {
            let invalid = String(decoding: header("\"1024\""), as: UTF8.self)
                .replacingOccurrences(of: "\"dirty\":false", with: replacement)
            XCTAssertNil(DaemonProtocol.decodeHandshake(Data(invalid.utf8)))
        }
    }
}
