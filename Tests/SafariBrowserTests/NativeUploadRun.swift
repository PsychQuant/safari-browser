import AppKit
import Foundation
@testable import SafariBrowser

/// What one native upload did after its plan was made. It is run by `UploadCommand.runNativeUpload`, the function that
/// the command itself calls; only what leaves the process is replaced: the look at System Events, the worker, the
/// clipboard (a private pasteboard) and stderr. No file dialog can open here (#544).
final class NativeUploadRun: @unchecked Sendable {
    private(set) var warnings: [String] = []
    private(set) var requests: [NativeUploadRequest] = []
    private(set) var error: (any Error)?

    static let board = NSPasteboard.Name("safari-browser-native-upload-tests-\(ProcessInfo.processInfo.processIdentifier)")

    @MainActor static let sharedBoard = UploadTestBoards.make(name: board)

    static func plan(windowID: Int = 8128, tab: Int? = nil, constraint: NativeUploadTargetConstraint? = nil) -> UploadCommand.NativeUploadPlan {
        .init(window: .id(windowID), windowID: windowID, jsTarget: .windowID(windowID), stepChecks: nil,
              missTarget: .windowID(windowID), profile: nil, tab: tab, constraint: constraint)
    }

    /// A small file of its own directory; the caller removes the directory.
    static func file(named name: String = "檔案 ' quoted.txt", _ text: String = "owned") throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("native-upload-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        let file = directory.appendingPathComponent(name)
        try Data(text.utf8).write(to: file)
        return file
    }

    /// For a run of the whole command: the worker is `run`, and the clipboard is the private one.
    static func dialog(_ run: @escaping @Sendable (NativeUploadRequest) async throws -> Void) -> UploadCommand.FileDialog {
        .init(prepare: {}, run: run, pasteboard: { Self.sharedBoard })
    }

    @MainActor
    static func of(_ command: UploadCommand, _ plan: UploadCommand.NativeUploadPlan, file: URL? = nil, board: (any UploadTestPasteboard)? = nil,
                   prepare: @MainActor () async throws -> Void = {}, warned: @MainActor (String) -> Void = { _ in },
                   worker: @MainActor (NativeUploadRequest) async throws -> Void = { _ in }) async -> NativeUploadRun {
        let run = NativeUploadRun()
        do {
            let given = try file ?? Self.file()
            defer { if file == nil { try? FileManager.default.removeItem(at: given.deletingLastPathComponent()) } }
            let turn = try FileURLClipboard.reserve(board ?? Self.sharedBoard)
            defer { turn.release() }
            // After a timeout the windows are looked at. A test that says nothing of them gets none, and not the real ones (#544).
            let context = DaemonRequestContext.current ?? DaemonRequestContext(probe: { _ in .clear }, environment: [:])
            let windows = WindowDialogObservation.provider ?? { .unavailable(reason: "test") }
            try await DaemonRequestContext.$current.withValue(context) {
                try await WindowDialogObservation.$provider.withValue(windows) {
                    try await command.runNativeUpload(
                        plan, file: NativeUploadFile(path: given.path), turn: turn, ensureLive: prepare,
                        runRequest: { run.requests.append($0); try await worker($0) },
                        warn: { text in run.warnings.append(text); MainActor.assumeIsolated { warned(text) } })
                }
            }
        } catch {
            run.error = error
        }
        return run
    }

    /// The same for one field, without a command line.
    @MainActor
    static func of(_ selector: String = "#file", timeout: Double = 4, file: URL, board: any UploadTestPasteboard, plan: UploadCommand.NativeUploadPlan = plan(),
                   prepare: @MainActor () async throws -> Void = {}, warned: @MainActor (String) -> Void = { _ in },
                   worker: @MainActor (NativeUploadRequest) async throws -> Void = { _ in }) async throws -> NativeUploadRun {
        await of(try UploadCommand.parse(["--native", selector, file.path, "--timeout", String(timeout)]), plan,
                 file: file, board: board, prepare: prepare, warned: warned, worker: worker)
    }
}
