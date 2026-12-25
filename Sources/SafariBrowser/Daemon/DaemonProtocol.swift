import Foundation

/// Wire-format constants shared by `DaemonServer` and `DaemonClient`.
///
/// Section 5 of `daemon-security-hardening` evolves the version
/// representation from a bare semver string to a structured
/// `(semver, commit, dirty, vendor)` quadruple, and #320 adds the binary
/// itself (`image`). When both sides name their binary, that alone decides.
/// Where one does not, the four fields do, and refuse to match when:
///
/// - **Either side reports `dirty: true`** (uncommitted changes on the
///   build that produced the binary). This prevents a WIP daemon from
///   serving a fresh CLI even when both nominally share the same
///   commit hash — the on-disk state behind that hash differs.
/// - **The build vendor differs** (git / tarball / homebrew / source).
///   Two distributions of "the same" version may have been assembled
///   by different toolchains; SDK or Swift-version drift is a real
///   risk that the spec requires we surface as mismatch.
///
/// The old single-string format from prior releases (`{"version":"1.0.0"}`)
/// no longer decodes; it surfaces as nil from `decodeHandshakeVersion`,
/// which the client interprets as a protocol error → fallback to
/// stateless. Per spec scenario "old single-string version format →
/// mismatch (forward-compat: old daemons get restarted)".
enum DaemonProtocol {

    /// Origin of the build the binary was produced from. The four
    /// vendor types are the realistic distribution channels: locally
    /// built from a git checkout (the dev case), shipped as a tarball
    /// release, installed via Homebrew, or built from raw source
    /// drop with no metadata. Adding a fifth case here is a wire-format
    /// change and requires a `daemon.shutdown` rolling restart.
    enum Vendor: String, Codable, Sendable, CaseIterable {
        case git, tarball, homebrew, source
    }

    /// Build-identity quadruple. Stored as JSON in the handshake.
    struct Version: Equatable, Codable, Sendable {
        let semver: String
        let commit: String
        let dirty: Bool
        let vendor: Vendor
        /// The `LC_UUID` of the running binary (#320): 32 lowercase hexadecimal digits. The four fields above describe
        /// the git tree; this describes what was built from it. nil from a daemon of before, or when a field above was
        /// set by hand. Only ever ADD fields here: a CLI from #304 on must be able to read them to stop this daemon.
        let image: String?

        init(semver: String, commit: String, dirty: Bool, vendor: Vendor, image: String? = nil) {
            self.semver = semver
            self.commit = commit
            self.dirty = dirty
            self.vendor = vendor
            self.image = image
        }

        init(from decoder: Decoder) throws {
            let fields = try decoder.container(keyedBy: CodingKeys.self)
            semver = try fields.decode(String.self, forKey: .semver)
            commit = try fields.decode(String.self, forKey: .commit)
            dirty = try fields.decode(Bool.self, forKey: .dirty)
            vendor = try fields.decode(Vendor.self, forKey: .vendor)
            guard fields.contains(.image) else { image = nil; return }
            let text = try fields.decode(String.self, forKey: .image)
            guard text.utf8.count == 32, text.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }) else {
                throw DecodingError.dataCorruptedError(forKey: .image, in: fields, debugDescription: "Image must be 32 lowercase hexadecimal digits")
            }
            image = text
        }

        /// `description`, and the start of the image when the stamp alone does not tell the two sides apart.
        func description(besides other: Version) -> String {
            guard description == other.description, let image else { return description }
            return "\(description) binary \(image.prefix(8))"
        }

        /// Human-readable rendering used in error messages and stderr
        /// fallback warnings. Format mirrors `git describe --dirty`
        /// output: `1.0.0+abcdef12-dirty(homebrew)`.
        var description: String {
            // Shorten hashes only; a tag used as the commit stays whole. The
            // fields come from the peer's handshake and reach the terminal, so
            // control characters (verify round 2) and invisible formatting such
            // as zero-width and bidi-override characters, which could make two
            // different identities print the same (round 3), are dropped.
            func printable(_ text: String) -> String {
                let hidden: Set<Unicode.GeneralCategory> = [.control, .format, .lineSeparator, .paragraphSeparator,
                                                            .privateUse, .surrogate, .unassigned]
                return String(String.UnicodeScalarView(text.unicodeScalars.filter { !hidden.contains($0.properties.generalCategory) }))
            }
            let isHash = !commit.isEmpty && commit.allSatisfy(\.isHexDigit)
            let shortCommit = printable(isHash ? String(commit.prefix(8)) : commit)
            let dirtyTag = dirty ? "-dirty" : ""
            return "\(printable(semver))+\(shortCommit)\(dirtyTag)(\(vendor.rawValue))"
        }
    }

    /// Resolve the current build's `Version`: the stamped `BuildVersion` is the
    /// base (#304), and environment variables override single fields. Tests
    /// inject both; production uses the process environment via `currentVersion`.
    ///
    /// Recognized env keys, each overriding only its own field when non-empty:
    /// - `SAFARI_BROWSER_BUILD_SEMVER`
    /// - `SAFARI_BROWSER_BUILD_COMMIT`
    /// - `SAFARI_BROWSER_BUILD_DIRTY`   — `"1"` sets, `"0"` clears, anything else
    ///   keeps the stamp's flag
    /// - `SAFARI_BROWSER_BUILD_VENDOR`  — must be one of the `Vendor` cases;
    ///   any other value (including misspellings) means `.source`
    ///
    /// Before #304 the variables were the only source; nothing set them, every
    /// process reported `1.0.0+unknown(source)` and an old daemon silently
    /// served a new CLI. An unstamped build (`unknown`) still starts from that
    /// default; the image tells unstamped builds apart (#320).
    ///
    /// A variable names an identity by hand, so it leaves the image out: with it the binary would decide and the
    /// variable would do nothing. An image that cannot be read is left out as well, never replaced by a value that two
    /// builds could share.
    static func resolveCurrentVersion(env: [String: String], buildVersion: String = BuildVersion.value,
                                      image: () throws -> String = MCPWorkerContext.currentImageIdentifier) -> Version {
        // The stamp is the base; each non-empty variable overrides its own field
        // only (verify round 1: an all-or-nothing override discarded the stamp).
        let base = identity(fromBuildVersion: buildVersion)
            ?? Version(semver: "1.0.0", commit: "unknown", dirty: false, vendor: .source)
        let semver = env["SAFARI_BROWSER_BUILD_SEMVER"]?.nonEmpty ?? base.semver
        let commit = env["SAFARI_BROWSER_BUILD_COMMIT"]?.nonEmpty ?? base.commit
        // `1` sets and `0` clears; any other value leaves the stamp's flag, so
        // `true` cannot silently clear a dirty stamp (verify round 2).
        let dirty: Bool
        switch env["SAFARI_BROWSER_BUILD_DIRTY"] {
        case "1": dirty = true
        case "0": dirty = false
        default: dirty = base.dirty
        }
        let vendor: Vendor
        if let raw = env["SAFARI_BROWSER_BUILD_VENDOR"]?.nonEmpty {
            vendor = Vendor(rawValue: raw) ?? .source
        } else {
            vendor = base.vendor
        }
        // A `DIRTY` that changes nothing names no identity.
        let named = ["SEMVER", "COMMIT", "VENDOR"].contains { env["SAFARI_BROWSER_BUILD_\($0)"]?.nonEmpty != nil }
            || ["1", "0"].contains(env["SAFARI_BROWSER_BUILD_DIRTY"])
        return Version(semver: semver, commit: commit, dirty: dirty, vendor: vendor, image: named ? nil : try? image())
    }

    /// A stamped `BuildVersion` (`git describe --tags --match 'v[0-9]*' --always
    /// --dirty`) → identity, parsed from the right: a trailing `-dirty` sets
    /// `dirty`; then `<tag>-N-g<hash>` gives (tag without `v`, hash); a bare hash
    /// gives (0.0.0, hash); anything else is the tag itself (prerelease tags such
    /// as `v2.8.0-rc1` included), with the tag as the commit. Only `unknown` (or
    /// an empty stamp) is nil, so no stamp falls back to the shared default
    /// (verify round 1).
    static func identity(fromBuildVersion text: String) -> Version? {
        guard !text.isEmpty, text != "unknown" else { return nil }
        var rest = Substring(text)
        let dirty = rest.hasSuffix("-dirty") && rest.count > "-dirty".count
        if dirty { rest = rest.dropLast("-dirty".count) }
        func isHash(_ part: Substring) -> Bool {
            (4...64).contains(part.count) && part.allSatisfy { ("0"..."9").contains($0) || ("a"..."f").contains($0) }
        }
        func semver(of tag: Substring) -> String {
            String(tag.first == "v" ? tag.dropFirst() : tag)
        }
        let parts = rest.split(separator: "-", omittingEmptySubsequences: false)
        if parts.count >= 3, let last = parts.last, last.first == "g", isHash(last.dropFirst()),
           let distance = parts.dropLast().last, !distance.isEmpty, distance.allSatisfy(\.isNumber) {
            let tag = parts.dropLast(2).joined(separator: "-")
            if !tag.isEmpty {
                return Version(semver: semver(of: Substring(tag)), commit: String(last.dropFirst()), dirty: dirty, vendor: .git)
            }
        }
        if isHash(rest) {
            return Version(semver: "0.0.0", commit: String(rest), dirty: dirty, vendor: .git)
        }
        return Version(semver: semver(of: rest), commit: String(rest), dirty: dirty, vendor: .git)
    }

    /// `daemon.shutdown` and `daemon.status` do not depend on the build, so a
    /// client sends them to a daemon of any build (verify round 1: otherwise
    /// `daemon stop` could not stop the old daemon after an upgrade). A closed
    /// list of two; every other method keeps the gate. A lifecycle method added
    /// to the server later is not exempt until it is added here
    /// (`DaemonLifecycleAcrossBuildsTests` fails until then). Clients from before
    /// #304 do not have this exemption.
    static let buildIndependentMethods: Set<String> = ["daemon.shutdown", "daemon.status"]

    static func isBuildIndependent(method: String) -> Bool {
        buildIndependentMethods.contains(method)
    }

    /// The stderr note `daemon status` prints when the daemon's identity does
    /// not match this CLI's, or nil when they match. A dirty CLI without an
    /// image matches no daemon, so restarting one cannot help it; say so
    /// instead (verify round 2).
    static func mismatchNote(daemon: Version, client: Version) -> String? {
        guard !versionsMatch(server: daemon, client: client) else { return nil }
        let both = "daemon \(daemon.description(besides: client)), this CLI \(client.description(besides: daemon))"
        if client.dirty, client.image == nil {
            return "note: this CLI is a dirty build (\(both)); a dirty build runs every command stateless except daemon stop and daemon status, so restarting the daemon does not help"
        }
        if daemon.dirty, daemon.image == nil {
            return "note: this daemon was started by a dirty build (\(both)); commands fall back to stateless until it is restarted with daemon stop and daemon start"
        }
        return "note: this daemon runs another build (\(both)); commands fall back to stateless until it is restarted with daemon stop and daemon start"
    }

    /// Cached current version captured at process start from the real
    /// environment. The struct is value-semantics so callers comparing
    /// against `currentVersion` always get the same triple.
    static let currentVersion: Version = resolveCurrentVersion(
        env: ProcessInfo.processInfo.environment
    )

    /// Spec rule (#320): when both sides name their binary, they match iff it
    /// is the same one. Otherwise (a) semver and commit equal, AND (b)
    /// neither side dirty, AND (c) vendor equal. Any single failure
    /// surfaces as mismatch. The dirty rule is asymmetric in spirit
    /// but symmetric in implementation — the rule about WIP daemons
    /// applies regardless of which side carries the local mods.
    static func versionsMatch(server: Version, client: Version) -> Bool {
        if let one = server.image, let other = client.image { return one == other }
        if server.dirty || client.dirty { return false }
        if server.vendor != client.vendor { return false }
        return server.semver == client.semver && server.commit == client.commit
    }

    /// Features a daemon announces in its v2 handshake (#355), in the optional `capabilities`
    /// array of the `protocol` object. A daemon that predates a feature does not list it, and the
    /// client checks before it sends a request that needs one; old clients ignore the field.
    enum Capability: String, Sendable {
        /// `applescript.execute` accepts `resultForm: "sourceForm"`, and `exec.runScript` enumerates
        /// windows as a structured list (#355).
        case sourceForm
        /// `exec.runScript` puts a captured value into the code of a `js` step as a string (#286). A daemon that has
        /// it has `sourceForm` as well.
        case valuesInCode
    }

    /// What this build's daemon serves.
    static let serverCapabilities: [String] = [Capability.sourceForm.rawValue, Capability.valuesInCode.rawValue]

    /// Transport metadata from a single interpretation of the v2 handshake.
    /// An absent limit denotes a legacy peer, not a guessed default.
    struct Handshake: Decodable, Sendable {
        let version: Version
        let maxRequestLineBytes: Int?
        /// Announced capabilities (#355); empty for a daemon that announces none.
        let capabilities: Set<String>

        private enum CodingKeys: String, CodingKey { case version, maxRequestLineBytes, capabilities }

        init(from decoder: Decoder) throws {
            let fields = try decoder.container(keyedBy: CodingKeys.self)
            version = try fields.decode(Version.self, forKey: .version)
            // Present means an array of strings; anything else is an invalid handshake.
            capabilities = fields.contains(.capabilities)
                ? Set(try fields.decode([String].self, forKey: .capabilities))
                : []
            if fields.contains(.maxRequestLineBytes) {
                // Decimal text avoids JSON number decoders rounding a fractional
                // advertisement into an integer (including values beyond 2^53).
                let text = try fields.decode(String.self, forKey: .maxRequestLineBytes)
                guard let first = text.utf8.first, (49...57).contains(first),
                      text.utf8.allSatisfy({ (48...57).contains($0) }),
                      let limit = Int(text) else {
                    throw DecodingError.dataCorruptedError(forKey: .maxRequestLineBytes,
                        in: fields, debugDescription: "Request line limit must be canonical positive decimal text in Int range")
                }
                maxRequestLineBytes = limit
            } else {
                maxRequestLineBytes = nil
            }
        }
    }

    private struct HandshakeEnvelope: Decodable {
        let metadata: Handshake
        private enum CodingKeys: String, CodingKey { case metadata = "protocol" }
    }

    static func decodeHandshake(_ line: Data) -> Handshake? {
        try? JSONDecoder().decode(HandshakeEnvelope.self, from: line).metadata
    }

    /// Existing v2 envelope with an optional transport limit. Real server
    /// instances supply their reader limit; nil preserves legacy fixtures.
    static func encodeHandshake(version: Version = currentVersion, maxRequestLineBytes: Int? = nil,
                                capabilities: [String] = []) -> Data {
        var identity: [String: Any] = [
            "semver": version.semver,
            "commit": version.commit,
            "dirty": version.dirty,
            "vendor": version.vendor.rawValue,
        ]
        if let image = version.image { identity["image"] = image }
        var proto: [String: Any] = ["name": "persistent-daemon", "version": identity]
        if let maxRequestLineBytes {
            precondition(maxRequestLineBytes > 0)
            proto["maxRequestLineBytes"] = String(maxRequestLineBytes)
        }
        if !capabilities.isEmpty {
            proto["capabilities"] = capabilities
        }
        return (try? JSONSerialization.data(withJSONObject: ["protocol": proto], options: []))
            ?? Data("{}".utf8)
    }

    /// Parse a handshake line. Returns the structured `Version` on
    /// success, nil if the line is not a v2-shaped handshake (legacy
    /// string-only format, malformed JSON, missing fields, or unknown
    /// vendor all return nil so the client treats the daemon as
    /// incompatible and falls back).
    static func decodeHandshakeVersion(_ line: Data) -> Version? {
        decodeHandshake(line)?.version
    }
}

private extension String {
    /// Returns nil when the receiver is empty so `?? "default"` chains
    /// in `resolveCurrentVersion` treat empty env values as unset.
    var nonEmpty: String? { isEmpty ? nil : self }
}
