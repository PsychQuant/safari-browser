import CoreGraphics
import Foundation

/// In which macOS Spaces a window is, and which ones can be seen (#473). No public API says it. These calls of the window
/// server do, without a permission; they are looked up by name, so a macOS that has lost one gives no answer, and the
/// program starts all the same. `CGSGetWindowWorkspace`, which was asked before, answers 0 for every window on macOS 27.
///
/// The numbers are opaque: they are only compared.
enum WindowSpaces {
    private typealias Connection = @convention(c) () -> Int32
    private typealias OfDisplays = @convention(c) (Int32) -> Unmanaged<CFArray>?
    private typealias OfWindows = @convention(c) (Int32, Int32, CFArray) -> Unmanaged<CFArray>?

    private static func symbol<T>(_ name: String, as _: T.Type) -> T? {
        dlsym(UnsafeMutableRawPointer(bitPattern: -2), name).map { unsafeBitCast($0, to: T.self) }  // -2: RTLD_DEFAULT
    }

    /// The Spaces that can be seen: each display shows one of its own. nil when that is not known for all of them.
    static func shown() -> Set<UInt64>? {
        guard let connection = symbol("CGSMainConnectionID", as: Connection.self),
              let read = symbol("CGSCopyManagedDisplaySpaces", as: OfDisplays.self) else { return nil }
        return shown(on: read(connection())?.takeRetainedValue() as? [[String: Any]] ?? [])
    }

    static func shown(on displays: [[String: Any]]) -> Set<UInt64>? {
        let spaces = displays.compactMap { (($0["Current Space"] as? [String: Any])?["id64"] as? NSNumber)?.uint64Value }
        return spaces.isEmpty || spaces.count < displays.count ? nil : Set(spaces)
    }

    /// Which Spaces are asked for: the one in front (1), the others (2), and those of a full screen (4). Without the 2 a
    /// window in another Space has none, and `open` would raise it again (#473).
    static let everyKind: Int32 = 1 | 2 | 4

    /// The Spaces of a window; one that is on all desktops has several. nil when the window server names none.
    static func of(_ window: CGWindowID) -> Set<UInt64>? {
        guard let connection = symbol("CGSMainConnectionID", as: Connection.self),
              let read = symbol("CGSCopySpacesForWindows", as: OfWindows.self) else { return nil }
        let spaces = read(connection(), everyKind, [NSNumber(value: window)] as CFArray)?.takeRetainedValue() as? [NSNumber] ?? []
        return spaces.isEmpty ? nil : Set(spaces.map(\.uint64Value))
    }
}
