import Foundation

/// What the page still has to satisfy when the file dialog is about to open: the same comparison that the
/// tab switch and the read before it make in their scripts (`SafariBridge.tabGuardClause`), as data.
///
/// Only fixed fields cross to the worker, never script text. A tab that was named by its position, and a
/// window, have nothing to compare. A profile is not in here: the window is held by the id that one
/// resolution read from a window of that profile.
struct NativeUploadTargetConstraint: Codable, Sendable, Equatable {
    /// The flag that found the tab, for the flags that a later address may satisfy too.
    enum Flag: String, Codable, Sendable { case contains, exact, endsWith }

    let flag: Flag?
    let pattern: String?
    /// The address that the resolution read, or its first `tabGuardURLPrefixLength` characters. Without what
    /// is behind `#`, unless the whole address counts (`flag` is nil).
    let address: String
    let isCut: Bool

    static let maximumPatternBytes = 65_536

    static func from(_ named: SafariBridge.TargetDocument, resolved: SafariBridge.ResolvedWindowTarget,
                     firstMatch: Bool) throws -> Self? {
        guard case .urlMatch(let matcher) = named else { return nil }
        // Without an address the tab switch has refused already; an empty one is not the address of a page.
        let read = resolved.address ?? ""
        // One of several tabs, or a pattern that the scripts cannot evaluate: the whole address counts.
        var byFlag: (Flag, String)?
        if !firstMatch, (resolved.windowID ?? 0) > 0 {
            switch matcher {
            case .contains(let text): byFlag = (.contains, text)
            case .exact(let text): byFlag = (.exact, text)
            case .endsWith(let text): byFlag = (.endsWith, text)
            case .regex: break
            }
        }
        if let pattern = byFlag?.1, pattern.utf8.count > maximumPatternBytes {
            throw SafariBrowserError.appleScriptFailed("The URL to look for is longer than a native upload can check; no file dialog was opened")
        }
        let compared = byFlag == nil ? read : page(of: read)
        return Self(flag: byFlag?.0, pattern: byFlag?.1,
                    address: String(compared.prefix(SafariBridge.tabGuardURLPrefixLength)),
                    isCut: compared.count > SafariBridge.tabGuardURLPrefixLength)
    }

    func matches(_ url: String) -> Bool {
        let compared: String
        if let flag {
            guard let pattern else { return false }
            let matcher: SafariBridge.UrlMatcher = switch flag {
            case .contains: .contains(pattern)
            case .exact: .exact(pattern)
            case .endsWith: .endsWith(pattern)
            }
            guard matcher.matches(url) else { return false }
            compared = Self.page(of: url)
        } else {
            compared = url
        }
        // By bytes: Swift takes the composed and the decomposed form of a character for equal.
        return isCut ? compared.utf8.starts(with: address.utf8) : compared.utf8.elementsEqual(address.utf8)
    }

    private static func page(of url: String) -> String { String(url.prefix { $0 != "#" }) }
}

/// The file of a native upload, looked at before anything in Safari is touched.
struct NativeUploadFile: Sendable, Equatable {
    /// Every symbolic link followed as the file system follows it, a `..` behind one included.
    let url: URL
    let size: Int64
    let modificationTimeMilliseconds: Int64

    init(path: String) throws {
        guard let real = realpath(path, nil) else { throw SafariBrowserError.fileNotFound(path) }
        defer { free(real) }
        url = URL(fileURLWithPath: String(cString: real), isDirectory: false).standardizedFileURL
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        guard attributes[.type] as? FileAttributeType == .typeRegular,
              let size = attributes[.size] as? NSNumber, size.int64Value >= 0,
              let modified = attributes[.modificationDate] as? Date else {
            throw SafariBrowserError.appleScriptFailed("--native uploads one regular file; \(path) is something else. No file dialog was opened")
        }
        self.size = size.int64Value
        modificationTimeMilliseconds = try Self.milliseconds(modified)
    }

    static func milliseconds(_ date: Date) throws -> Int64 {
        let value = (date.timeIntervalSince1970 * 1000).rounded(.towardZero)
        guard value.isFinite, value > Double(Int64.min), value < Double(Int64.max) else {
            throw SafariBrowserError.appleScriptFailed("The modification time of the file cannot be compared; no file dialog was opened")
        }
        return Int64(value)
    }
}
