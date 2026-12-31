import AppKit
import ArgumentParser
import Darwin
import Foundation

/// A fixed transaction descriptor. No script source crosses the worker boundary.
struct NativeUploadRequest: Codable, Sendable, Equatable {
    var version: Int = 1
    var selector: String
    var path: String
    var fileSize: Int64
    var modificationTimeMilliseconds: Int64
    var clipboardChangeCount: Int
    var timeout: Double
    var nonce: String
    var windowID: Int
    var tabIndex: Int?
    var deadlineUptime: Double
    var targetConstraint: NativeUploadTargetConstraint? = nil

    static let maximumBytes = 128 * 1024
    static let maximumEncodedBytes = ((maximumBytes + 2) / 3) * 4
    static let maximumSelectorBytes = 65_536

    func encoded() throws -> String {
        let data = try JSONEncoder().encode(self)
        guard data.count <= Self.maximumBytes else {
            throw ValidationError("Native upload request exceeds its size limit")
        }
        return data.base64EncodedString()
    }

    static func decode(_ encoded: String) throws -> Self {
        guard encoded.utf8.count <= maximumEncodedBytes,
              let data = Data(base64Encoded: encoded), data.count <= maximumBytes else {
            throw ValidationError("Invalid native upload request encoding or size")
        }
        let allowed: Set<String> = ["version", "selector", "path", "fileSize", "modificationTimeMilliseconds",
                                   "clipboardChangeCount", "timeout", "nonce", "windowID", "tabIndex", "deadlineUptime", "targetConstraint"]
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              Set(object.keys).isSubset(of: allowed) else {
            throw ValidationError("Invalid native upload request schema")
        }
        return try JSONDecoder().decode(Self.self, from: data)
    }

    func makeScript() -> String {
        NativeUploadScript.make(selector: selector, path: path, fileSize: fileSize,
            modificationTimeMilliseconds: modificationTimeMilliseconds, clipboardChangeCount: clipboardChangeCount,
            timeout: timeout, nonce: nonce, windowID: windowID, tabIndex: tabIndex,
            deadlineUptime: deadlineUptime, targetCheckRequired: targetConstraint != nil)
    }
}

enum NativeUploadWorkerValidation {
    /// Before anything is read: who started this process.
    static func validateParent(expectedImage: String, currentImage: String, parentExecutable: String?, executable: String) throws {
        guard expectedImage.utf8.count == 32,
              expectedImage.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }),
              expectedImage == currentImage,
              let parentExecutable, parentExecutable == executable, executable.hasPrefix("/") else {
            throw ValidationError("Native upload worker requires its matching parent executable")
        }
    }

    static func validate(_ request: NativeUploadRequest, expectedImage: String, currentImage: String,
                         parentExecutable: String?, executable: String, now: Double) throws {
        try validateParent(expectedImage: expectedImage, currentImage: currentImage, parentExecutable: parentExecutable, executable: executable)
        let safeInteger: Int64 = 9_007_199_254_740_991
        guard request.version == 1,
              !request.selector.isEmpty, request.selector.utf8.count <= NativeUploadRequest.maximumSelectorBytes,
              !request.selector.contains("\0"),
              request.path.hasPrefix("/"), request.path != "/", request.path.utf8.count <= 4096,
              !request.path.contains("\0"), URL(fileURLWithPath: request.path).standardizedFileURL.path == request.path,
              (0...safeInteger).contains(request.fileSize),
              (-safeInteger...safeInteger).contains(request.modificationTimeMilliseconds),
              request.clipboardChangeCount >= 0, request.clipboardChangeCount <= Int(Int32.max),
              request.windowID > 0, request.windowID <= Int(UInt32.max),
              request.tabIndex.map({ $0 > 0 && $0 <= Int(Int32.max) }) ?? true,
              request.timeout.isFinite, (0.001...86_400).contains(request.timeout),
              UUID(uuidString: request.nonce) != nil,
              now.isFinite, now >= 0, request.deadlineUptime.isFinite,
              request.deadlineUptime - now <= request.timeout else {
            throw ValidationError("Invalid native upload transaction")
        }
        // The start of this process can take all of a short time. For the caller that is the timeout.
        guard request.deadlineUptime > now else {
            throw NativeUploadWorkerRuntimeError(message: "execution error: Native upload deadline expired (\(NativeUploadScript.deadlineOver))")
        }
    }
}

enum NativeUploadWorkerContext {
    @TaskLocal static var request: NativeUploadRequest?

    /// Pure callback boundary, so rejection can be exercised without touching AX
    /// or the user's pasteboard. Rechecking after the probe also rejects changes
    /// observed during its bounded read.
    static func selection(windowID: Int, request: NativeUploadRequest?, now: () -> Double,
                          clipboardCount: () -> Int, probe: (Int, String, Double) -> String) -> String {
        guard let request, windowID == request.windowID else { return "OWNER_CHANGED" }
        guard now() < request.deadlineUptime else { return "DEADLINE" }
        guard clipboardCount() == request.clipboardChangeCount else { return "CLIPBOARD_CHANGED" }
        let result = probe(windowID, request.path, request.deadlineUptime)
        guard now() < request.deadlineUptime else { return "DEADLINE" }
        guard clipboardCount() == request.clipboardChangeCount else { return "CLIPBOARD_CHANGED" }
        return result
    }

    static func targetMatches(windowID: Int, url: String, request: NativeUploadRequest?,
                              now: () -> Double, clipboardCount: () -> Int) -> Bool {
        guard let request, let constraint = request.targetConstraint, windowID == request.windowID,
              now() < request.deadlineUptime,
              clipboardCount() == request.clipboardChangeCount else { return false }
        return constraint.matches(url) && now() < request.deadlineUptime && clipboardCount() == request.clipboardChangeCount
    }

    /// Returning true authorizes the script to continue to its final guarded
    /// AXPress. A diagnostic alone is not evidence that any press occurred.
    static func authorizeConfirmation(title: String, request: NativeUploadRequest?, now: () -> Double,
                                      clipboardCount: () -> Int, write: (String) throws -> Void) -> Bool {
        guard let request, let line = confirmationLine(title),
              now() < request.deadlineUptime,
              clipboardCount() == request.clipboardChangeCount else { return false }
        do { try write(line) } catch { return false }
        // Writing stderr can block. Fail closed if ownership expired meanwhile.
        return now() < request.deadlineUptime && clipboardCount() == request.clipboardChangeCount
    }

    static func lookAfterwards(_ question: String, request: NativeUploadRequest, now: Double, answer: (String, Int, Double) -> String) -> String {
        answer(question, request.windowID, now + NativeUploadPanelReader.limit)
    }

    /// The press asks `authorizeConfirmation` after it has found the button, right before it presses.
    /// "OLD" when the selection was read too long ago by then: finding the button can take its time as well.
    static func press(_ title: String, readAt: Double, request: NativeUploadRequest, now: @escaping () -> Double, clipboardCount: @escaping () -> Int,
                      write: @escaping (String) throws -> Void,
                      press: (String, Int, Double, () -> Bool) -> String) -> String {
        var isOld = false
        let answer = press(title, request.windowID, request.deadlineUptime) {
            isOld = now() - readAt > freshLimit
            guard !isOld, authorizeConfirmation(title: title, request: request, now: now, clipboardCount: clipboardCount, write: write) else { return false }
            isOld = now() - readAt > freshLimit   // writing to stderr can block
            return !isOld
        }
        return isOld ? "OLD" : answer
    }

    /// What was read before Paste or before the press counts for this long, in seconds.
    static let freshLimit = 2.0

    static func confirmationLine(_ title: String) -> String? {
        guard ["Open", "Upload", "打開", "開啟", "上傳"].contains(title) else { return nil }
        return "confirming file dialog: pressing named button \"\(title)\"\n"
    }
}

@MainActor
@objc(SBNativeUploadBridge)
final class SBNativeUploadBridge: NSObject {
    @objc(selectionForWindow:)
    static func selectionForWindow(_ windowID: Int) -> NSString {
        MainActor.preconditionIsolated()
        return NativeUploadWorkerContext.selection(windowID: windowID, request: NativeUploadWorkerContext.request,
            now: { ProcessInfo.processInfo.systemUptime },
            clipboardCount: { NSPasteboard.general.changeCount }, probe: NativeUploadSelectionProbe.check) as NSString
    }

    @objc(lookAt:)
    static func lookAt(_ question: String) -> NSString {
        MainActor.preconditionIsolated()
        guard let request = NativeUploadWorkerContext.request else { return NativeUploadPanelReader.unknown as NSString }
        return NativeUploadPanelReader.answer(question, windowID: request.windowID, deadlineUptime: request.deadlineUptime) as NSString
    }

    @objc(pressButton:readAt:)
    static func pressButton(_ title: String, readAt: Double) -> NSString {
        MainActor.preconditionIsolated()
        guard let request = NativeUploadWorkerContext.request else { return "REFUSED" }
        return NativeUploadWorkerContext.press(title, readAt: readAt, request: request, now: { ProcessInfo.processInfo.systemUptime },
            clipboardCount: { NSPasteboard.general.changeCount },
            write: { try FileHandle.standardError.write(contentsOf: Data($0.utf8)) }, press: NativeUploadPanelReader.press) as NSString
    }

    /// For what is only told, after the last action: its time does not end with that of the upload.
    @objc(lookAfterwardsAt:)
    static func lookAfterwardsAt(_ question: String) -> NSString {
        MainActor.preconditionIsolated()
        guard let request = NativeUploadWorkerContext.request else { return NativeUploadPanelReader.unknown as NSString }
        return NativeUploadWorkerContext.lookAfterwards(question, request: request, now: ProcessInfo.processInfo.systemUptime,
            answer: NativeUploadPanelReader.answer) as NSString
    }

    @objc(targetMatchesWindow:urlString:)
    static func targetMatchesWindow(_ windowID: Int, urlString: String) -> Bool {
        MainActor.preconditionIsolated()
        return NativeUploadWorkerContext.targetMatches(windowID: windowID, url: urlString,
            request: NativeUploadWorkerContext.request, now: { ProcessInfo.processInfo.systemUptime },
            clipboardCount: { NSPasteboard.general.changeCount })
    }

}

/// Runtime script failures must not render ArgumentParser's usage footer: the
/// parent recognizes the final AppleScript sentinel to preserve its public error.
struct NativeUploadWorkerRuntimeError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

struct NativeUploadWorkerCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(commandName: "__native-upload", shouldDisplay: false)
    @Argument var expectedImageIdentifier: String

    mutating func run() async throws {
        let currentImage = try MCPWorkerContext.currentImageIdentifier()
        let executable = Self.real(try MCPWorkerContext.executableURL().path)
        let parentPID = getppid()
        guard parentPID > 1 else { throw ValidationError("Native upload worker has no owning parent") }
        var path = [CChar](repeating: 0, count: 4096)
        let length = proc_pidpath(parentPID, &path, UInt32(path.count))
        let parentExecutable: String? = length > 0
            ? Self.real(String(decoding: path.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)) : nil
        // Ctrl-C ends the parent and not this process, which has a group of its own. Without the parent nobody waits for
        // the upload any more, and the person stopped it: this process ends wherever it is.
        let parentWatch = Self.whenItEnds(parentPID) { _exit(1) }
        defer { parentWatch.cancel() }
        guard getppid() == parentPID else { throw ValidationError("Native upload worker parent changed") }
        try NativeUploadWorkerValidation.validateParent(expectedImage: expectedImageIdentifier, currentImage: currentImage,
            parentExecutable: parentExecutable, executable: executable)
        // Only this program as the parent gets here, and it writes the request and closes its end.
        let request = try NativeUploadRequest.decode(Self.readRequest(from: .standardInput))
        try NativeUploadWorkerValidation.validate(request, expectedImage: expectedImageIdentifier,
            currentImage: currentImage, parentExecutable: parentExecutable, executable: executable,
            now: ProcessInfo.processInfo.systemUptime)
        try await MainActor.run {
            guard getppid() == parentPID else { throw ValidationError("Native upload worker lost its parent") }
            try NativeUploadWorkerContext.$request.withValue(request) {
                // Fixed builder only: no external source, no worker clipboard lease.
                guard let script = NSAppleScript(source: request.makeScript()) else {
                    throw ValidationError("Cannot construct native upload script")
                }
                var details: NSDictionary?
                _ = script.executeAndReturnError(&details)
                if let details { throw Self.runtimeError(details) }
            }
        }
    }

    /// To the end of the pipe. One byte more than a request can have is enough to see that it is too long.
    static func readRequest(from handle: FileHandle) throws -> String {
        let data = try handle.read(upToCount: NativeUploadRequest.maximumEncodedBytes + 1) ?? Data()
        return String(decoding: data, as: UTF8.self)
    }

    /// The path as the kernel gives it for a process: `resolvingSymlinksInPath` leaves out `/private`.
    static func real(_ path: String) -> String {
        guard let real = realpath(path, nil) else { return path }
        defer { free(real) }
        return String(cString: real)
    }

    /// Runs `handler` on a thread of its own when the process ends; the main thread is in the script all the time.
    static func whenItEnds(_ pid: pid_t, _ handler: @escaping @Sendable () -> Void) -> any DispatchSourceProcess {
        let source = DispatchSource.makeProcessSource(identifier: pid, eventMask: .exit, queue: .global(qos: .userInitiated))
        source.setEventHandler(handler: handler)
        source.resume()
        return source
    }

    static func runtimeError(_ details: NSDictionary) -> any Error {
        NativeUploadWorkerRuntimeError(message: scriptError(details))
    }

    /// Preserve the marker's established suffix for the parent's element-not-found
    /// mapping; do not confuse compiler errors with that runtime sentinel.
    static func scriptError(_ details: NSDictionary) -> String {
        let message = details[NSAppleScript.errorMessage] as? String ?? "Native upload script failed"
        let number = details[NSAppleScript.errorNumber] as? Int ?? -2700
        return "execution error: \(message) (\(number))"
    }
}
