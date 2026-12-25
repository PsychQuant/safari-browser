import Foundation
import Darwin

/// Starts a child with the arguments as they are. Foundation's `Process` hands them over as if they were file names, with
/// each `é` taken apart into a letter and a mark, and the page then gets another text than the one that was typed (#566).
///
/// Inside MCP a child stays in its parent's owned process group, or it would escape cancellation. Outside it gets a group
/// of its own, and no signal is ignored in it because its parent ignores it, both as with `Process`.
final class MCPCommandProcess: @unchecked Sendable {
    var executableURL: URL?
    var arguments: [String]?
    var environment: [String: String]?
    var standardInput: Any? = FileHandle.standardInput
    var standardOutput: Any? = FileHandle.standardOutput
    var standardError: Any? = FileHandle.standardError

    private let useMCPIsolation: Bool
    private let condition = NSCondition()
    private var started = false
    private var childPID: pid_t = 0
    private var running = false
    private var status: Int32 = 0

    init(useMCPIsolation: Bool? = nil) {
        let env = ProcessInfo.processInfo.environment
        self.useMCPIsolation = useMCPIsolation ?? (env[MCPWorkerContext.directKey] == "1" && env[MCPWorkerContext.imageKey] != nil)
    }

    var processIdentifier: Int32 {
        condition.lock(); defer { condition.unlock() }
        return childPID
    }

    var terminationStatus: Int32 {
        condition.lock(); defer { condition.unlock() }
        return status
    }

    var isRunning: Bool {
        condition.lock(); defer { condition.unlock() }
        return running
    }

    private func failure(_ code: Int32, _ message: String) -> NSError {
        NSError(domain: NSPOSIXErrorDomain, code: Int(code), userInfo: [NSLocalizedDescriptionKey: message])
    }

    func run() throws {
        condition.lock(); defer { condition.unlock() }
        guard !started else { throw failure(EINVAL, "A command process can only be launched once") }
        guard let executableURL, executableURL.isFileURL else {
            throw failure(EINVAL, "Command executable must be a local file URL")
        }
        let streams = [standardInput, standardOutput, standardError]
        guard streams.allSatisfy({ $0 == nil || $0 is Pipe || $0 is FileHandle }) else {
            throw failure(EINVAL, "Command streams must be Pipe, FileHandle or nil")
        }

        // Without an environment of its own (nil) the child gets the one of its parent byte for byte: a dictionary of
        // strings has no place for bytes that are no text, for an entry without a name, or for a name that is there twice.
        var childEnvironment = environment
        var childArguments = arguments ?? []
        if useMCPIsolation {
            let inherited = ProcessInfo.processInfo.environment
            // Call-site overrides must not silently drop the current worker context.
            for key in [MCPWorkerContext.directKey, MCPWorkerContext.imageKey] where childEnvironment != nil {
                if let value = inherited[key] { childEnvironment?[key] = value }
            }
            childArguments = try MCPWorkerContext.subprocessArguments(
                executable: executableURL, arguments: childArguments, environment: childEnvironment ?? inherited)
        }
        let argv = [executableURL.path] + childArguments
        let ownEnvironment = childEnvironment?.sorted(by: { $0.key < $1.key }).map { "\($0.key)=\($0.value)" }
        // What comes after a NUL would not arrive. `Process` ends the whole program for one.
        guard (argv + (ownEnvironment ?? [])).allSatisfy({ !$0.utf8.contains(0) }) else {
            throw failure(EINVAL, "Command arguments or environment contain invalid strings")
        }

        var childPipeEnds: [FileHandle] = []
        // nil is the null device, which `Process` gives for a stream that is closed as well. All of them are looked at before
        // a descriptor is made: a new one can get the number of a closed one.
        let given: [Int32?] = streams.enumerated().map { index, stream in
            if let pipe = stream as? Pipe {
                let end = index == 0 ? pipe.fileHandleForReading : pipe.fileHandleForWriting
                childPipeEnds.append(end)
                return end.fileDescriptor
            }
            guard let handle = stream as? FileHandle, handle !== FileHandle.nullDevice else { return nil } // that one has no descriptor
            return fcntl(handle.fileDescriptor, F_GETFD) < 0 ? nil : handle.fileDescriptor
        }
        var descriptors: [Int32] = []
        defer { for fd in descriptors { Darwin.close(fd) } }
        for descriptor in given {
            let ownedOriginal = descriptor == nil
            let original = descriptor ?? Darwin.open("/dev/null", O_RDWR)
            guard original >= 0 else { throw failure(EBADF, "Command stream descriptor is invalid") }
            let duplicate = fcntl(original, F_DUPFD_CLOEXEC, 3)
            let savedError = errno
            if ownedOriginal { Darwin.close(original) }
            guard duplicate >= 0 else { throw failure(savedError, "Command stream could not be duplicated") }
            descriptors.append(duplicate)
        }
        var actions: posix_spawn_file_actions_t?
        var attributes: posix_spawnattr_t?
        var error = posix_spawn_file_actions_init(&actions)
        guard error == 0 else { throw failure(error, "Command spawn actions could not be initialized") }
        defer { posix_spawn_file_actions_destroy(&actions) }
        error = posix_spawnattr_init(&attributes)
        guard error == 0 else { throw failure(error, "Command spawn attributes could not be initialized") }
        defer { posix_spawnattr_destroy(&attributes) }
        for (index, fd) in descriptors.enumerated() {
            error = posix_spawn_file_actions_adddup2(&actions, fd, Int32(index))
            guard error == 0 else { throw failure(error, "Command stream could not be configured") }
        }
        for fd in descriptors {
            error = posix_spawn_file_actions_addclose(&actions, fd)
            guard error == 0 else { throw failure(error, "Command descriptor cleanup could not be configured") }
        }
        var emptyMask = sigset_t()
        sigemptyset(&emptyMask)
        var defaultSignals = sigset_t()
        sigemptyset(&defaultSignals)
        if useMCPIsolation {
            sigaddset(&defaultSignals, SIGPIPE)
        } else {
            sigfillset(&defaultSignals)
            for signal in [SIGKILL, SIGSTOP] { sigdelset(&defaultSignals, signal) }
        }
        error = posix_spawnattr_setsigmask(&attributes, &emptyMask)
        guard error == 0 else { throw failure(error, "Command signal mask could not be configured") }
        error = posix_spawnattr_setsigdefault(&attributes, &defaultSignals)
        guard error == 0 else { throw failure(error, "Command default signals could not be configured") }
        var flags = POSIX_SPAWN_CLOEXEC_DEFAULT | POSIX_SPAWN_SETSIGMASK | POSIX_SPAWN_SETSIGDEF
        // Inside MCP SETPGROUP is deliberately omitted: the child belongs to the
        // owned group continuously from creation, with no post-launch join race.
        if !useMCPIsolation {
            flags |= POSIX_SPAWN_SETPGROUP
            error = posix_spawnattr_setpgroup(&attributes, 0)
            guard error == 0 else { throw failure(error, "Command process group could not be configured") }
        }
        error = posix_spawnattr_setflags(&attributes, Int16(flags))
        guard error == 0 else { throw failure(error, "Command spawn flags could not be configured") }
        let argvPointers = argv.map { strdup($0) } + [nil]
        let envPointers = (ownEnvironment ?? []).map { strdup($0) } + [nil]
        defer {
            for pointer in argvPointers { free(pointer) }
            for pointer in envPointers { free(pointer) }
        }
        guard argvPointers.dropLast().allSatisfy({ $0 != nil }), envPointers.dropLast().allSatisfy({ $0 != nil }) else {
            throw failure(ENOMEM, "Command argument allocation failed")
        }
        var pid: pid_t = 0
        error = argvPointers.withUnsafeBufferPointer { argvBuffer in
            envPointers.withUnsafeBufferPointer { envBuffer in
                posix_spawn(&pid, executableURL.path, &actions, &attributes, argvBuffer.baseAddress!,
                            ownEnvironment == nil ? UnsafePointer(environ) : envBuffer.baseAddress!)
            }
        }
        guard error == 0 else { throw failure(error, "Command launch failed: \(String(cString: strerror(error)))") }
        started = true
        childPID = pid
        running = true
        // Like Foundation, Pipe transfers its child-facing end on successful
        // launch. Borrowed FileHandle objects remain open in the caller.
        for end in childPipeEnds { try? end.close() }
        // The command waits for this, so it does not run behind it on a busy Mac.
        DispatchQueue.global(qos: .userInitiated).async { [pid] in self.reap(pid) }
    }

    private func reap(_ pid: pid_t) {
        var info = siginfo_t()
        var observed: Int32
        repeat { observed = waitid(P_PID, id_t(pid), &info, WEXITED | WNOWAIT) }
        while observed < 0 && errno == EINTR
        condition.lock(); defer { condition.unlock() }
        if observed == 0 {
            // The child remains reserved until this lock is acquired. Signals
            // use the same lock, so none can race with PID release by waitpid.
            var waitStatus: Int32 = 0
            var waited: pid_t
            repeat { waited = waitpid(pid, &waitStatus, 0) } while waited < 0 && errno == EINTR
            if waited == pid {
                let signal = waitStatus & 0x7f
                status = signal == 0 ? (waitStatus >> 8) & 0xff : signal
            } else { status = 127 }
        } else { status = 127 }
        running = false
        condition.broadcast()
    }

    func waitUntilExit() {
        condition.lock(); defer { condition.unlock() }
        while running { condition.wait() }
    }

    func terminate() {
        signalOwnedChild(SIGTERM)
    }

    func forceKill() {
        signalOwnedChild(SIGKILL)
    }

    private func signalOwnedChild(_ signal: Int32) {
        condition.lock(); defer { condition.unlock() }
        if running { kill(childPID, signal) }
    }
}
