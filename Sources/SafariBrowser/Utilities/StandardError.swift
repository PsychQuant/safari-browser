import Foundation

enum StandardError {
    /// `FileHandle.write(_:)` ends the process when nobody reads any more, also when SIGPIPE is ignored. Here such a line
    /// is only lost: something of the person can still have to be put back, as the clipboard during a native upload (#594).
    static func say(_ text: String, on handle: FileHandle = .standardError) {
        try? handle.write(contentsOf: Data(text.utf8))
    }
}
