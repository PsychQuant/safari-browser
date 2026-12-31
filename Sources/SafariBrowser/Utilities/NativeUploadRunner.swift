import Foundation

/// The parent holds its clipboard lease throughout this single bounded child.
enum NativeUploadRunner {
    /// `program` is this program; a test names another one.
    static func run(_ request: NativeUploadRequest, program: String? = nil,
                    warnWriter: (@Sendable (String) -> Void)? = nil) async throws {
        try await PerformanceTrace.spanAsync(.fileDialog) {
            let executable = try program ?? MCPWorkerContext.executableURL().path
            // The request has the address of the tab and the path of the file, and other programs can read arguments (#590).
            let arguments = ["__native-upload", try MCPWorkerContext.currentImageIdentifier()]
            let input = Data(try request.encoded().utf8)
            let writer = FileDialogDiagnostics.writer(warnWriter)
            do {
                _ = try await SafariBridge.runProcessWithTimeout(executable, arguments, timeout: request.timeout,
                    stderrWriter: { raw in
                        if let line = FileDialogDiagnostics.trace(raw) { writer(line) }
                    }, importOwnTiming: true, input: input)
            } catch SafariBrowserError.subprocessFailed(_, let message) {
                // Keep the established upload sentinel mapping and original error.
                throw SafariBrowserError.appleScriptFailed(message)
            }
        }
    }
}
