import Foundation
@testable import SafariBrowser

extension NSAppleScript {
    /// For isolated, repeatable fixtures only. A background macOS session can return
    /// procNotFound (-600) even for a list of literals. Start with fresh properties
    /// on that error alone. No Safari commands or side effects may use this helper.
    @discardableResult
    func runOfflineFixture(_ error: inout NSDictionary?) -> NSAppleEventDescriptor {
        let original = source
        var script: NSAppleScript = self
        for _ in 0..<2 {
            error = nil
            let result = script.executeAndReturnError(&error)
            guard (error?["NSAppleScriptErrorNumber"] as? NSNumber)?.intValue == -600,
                  GUISession.live.state == .unavailable,
                  let original, let fresh = NSAppleScript(source: original) else { return result }
            script = fresh
        }
        error = nil
        return script.executeAndReturnError(&error)
    }
}
