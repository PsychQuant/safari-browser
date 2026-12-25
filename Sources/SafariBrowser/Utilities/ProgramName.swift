import Foundation

/// How to write this program in a shell (#379). `safari-browser` on the PATH can be another build than the one that
/// gives the advice, and the advice to restart the daemon would then start the wrong one.
enum ProgramName {
    static let running: String = (try? MCPWorkerContext.executableURL()).map { inShell(path: $0.path) } ?? "safari-browser"

    static func inShell(path: String) -> String {
        let short = (path as NSString).abbreviatingWithTildeInPath
        let plain = short.unicodeScalars.allSatisfy { $0.isASCII && ($0.properties.isAlphabetic || ("0"..."9").contains($0) || "/._-+@%~".unicodeScalars.contains($0)) }
        // A quoted `~` is not the home folder, so a path that needs quotes is written out.
        return plain ? short : "'" + path.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}
