import ApplicationServices
import Foundation

/// Whether this process may use Accessibility on Safari, and the request for it.
///
/// From macOS 27.3 on, Accessibility can be given for single applications, and a request for all of them raises no dialog
/// for a program without an entitlement that Apple hands out. `AXIsProcessTrusted()` says yes there as soon as one
/// application is allowed, whichever it is, so the question names Safari. Before 27.3 there is one answer for all (#400).
enum AccessibilityTrust {
    static let safari = "com.apple.Safari"

    static func coversSafari() -> Bool { AXIsProcessTrustedWithOptions(options(ask: false) as CFDictionary) }

    /// Raises the dialog of macOS, and does not wait for the answer. `setup` is the only caller.
    static func request() { _ = AXIsProcessTrustedWithOptions(options(ask: true) as CFDictionary) }

    static func options(ask: Bool, targetKey: String? = targetKey) -> [String: Any] {
        var options: [String: Any] = [promptKey: ask]
        if let targetKey { options[targetKey] = safari }
        return options
    }

    /// Literal value of `kAXTrustedCheckOptionPrompt`, a global `var` in the SDK that Swift 6 refuses. An unknown key is
    /// ignored without an error, so a test compares it with the constant.
    static let promptKey = "AXTrustedCheckOptionPrompt"

    /// `kAXTrustedCheckOptionTargetBundleIdentifier`, looked up because macOS before 27.3 does not have it.
    static let targetKey: String? = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "kAXTrustedCheckOptionTargetBundleIdentifier")
        .flatMap { $0.assumingMemoryBound(to: CFString?.self).pointee as String? }
}
