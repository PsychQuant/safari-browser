import ApplicationServices
import ArgumentParser
import Foundation

/// Whether this process may use Accessibility on Safari and on the dialogs of macOS that Safari shows, and the request for it.
///
/// From macOS 27.3 on, Accessibility can be given for single applications. `AXIsProcessTrusted()` says yes there as soon as
/// one application is allowed, whichever it is, so the question names whose windows are meant. Before 27.3 there is one
/// answer for all (#400).
enum AccessibilityTrust {
    static let safari = "com.apple.Safari"

    /// The dialog that chooses or saves a file is drawn by this process of macOS, also when Safari shows it (measured on 27.4).
    static let filePanels = "com.apple.appkit.xpc.openAndSavePanelService"

    static func coversSafari() -> Bool { covers(safari) }
    static func coversFilePanels() -> Bool { covers(filePanels) }
    private static func covers(_ id: String) -> Bool { AXIsProcessTrustedWithOptions(options(ask: false, for: id) as CFDictionary) }

    /// For the commands that work in such a dialog. Without it they would open one, and then be unable to read or close it.
    static func requireFilePanels(hint: String = "", safari: () -> Bool = coversSafari, filePanels: () -> Bool = coversFilePanels) throws {
        guard isForSafariAlone(safari: safari, filePanels: filePanels) else { return }
        throw ValidationError("""
            Nothing was done: this needs the dialog of macOS that chooses or saves a file. That dialog is not Safari's own, and \
            Accessibility was given for Safari alone. A person can give it for the whole Mac in System Settings, or run the \
            command from an app that has it. `safari-browser setup --check` shows who has what.\(hint)
            """)
    }

    static func isForSafariAlone(safari: () -> Bool = coversSafari, filePanels: () -> Bool = coversFilePanels) -> Bool { safari() && !filePanels() }

    /// For an error about a dialog that could not be read.
    static func unreadPanelNote(isForSafariAlone: Bool = isForSafariAlone()) -> String {
        isForSafariAlone ? "Accessibility was given for Safari alone: a dialog that chooses or saves a file is not Safari's own, and cannot be read or cancelled then. Look at Safari. " : ""
    }

    /// Up to macOS 27.2 this raises a dialog. Measured on 27.4, it raises none, and the program is then in a menu of System
    /// Settings. `setup` is the only caller.
    static func request() { _ = AXIsProcessTrustedWithOptions(options(ask: true) as CFDictionary) }

    static func options(ask: Bool, for id: String = safari, targetKey: String? = targetKey) -> [String: Any] {
        var options: [String: Any] = [promptKey: ask]
        if let targetKey { options[targetKey] = id }
        return options
    }

    /// Literal value of `kAXTrustedCheckOptionPrompt`, a global `var` in the SDK that Swift 6 refuses. An unknown key is
    /// ignored without an error, so a test compares it with the constant.
    static let promptKey = "AXTrustedCheckOptionPrompt"

    /// `kAXTrustedCheckOptionTargetBundleIdentifier`, looked up because macOS before 27.3 does not have it.
    static let targetKey: String? = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "kAXTrustedCheckOptionTargetBundleIdentifier")
        .flatMap { $0.assumingMemoryBound(to: CFString?.self).pointee as String? }
}
