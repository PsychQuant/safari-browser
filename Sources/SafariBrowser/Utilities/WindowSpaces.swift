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

    /// Which Spaces are asked for. Measured on macOS 27.4: no window has one without the 4, and with 1 and 4 alone every
    /// window that a display shows has one. The 2 adds the Spaces that no display shows; without it a window there has none,
    /// and `open` would raise it again (#473).
    static let everyKind: Int32 = 1 | 2 | 4

    /// The Spaces of a window; one that is on all desktops has several. nil when the window server names none.
    static func of(_ window: CGWindowID, asking server: (_ kinds: Int32, _ window: CGWindowID) -> [NSNumber] = askTheWindowServer) -> Set<UInt64>? {
        let spaces = server(everyKind, window)
        return spaces.isEmpty ? nil : Set(spaces.map(\.uint64Value))
    }

    private static func askTheWindowServer(_ kinds: Int32, _ window: CGWindowID) -> [NSNumber] {
        guard let connection = symbol("CGSMainConnectionID", as: Connection.self),
              let read = symbol("CGSCopySpacesForWindows", as: OfWindows.self) else { return [] }
        return read(connection(), kinds, [NSNumber(value: window)] as CFArray)?.takeRetainedValue() as? [NSNumber] ?? []
    }
}
