import Darwin
import Foundation

/// A Run owns one append descriptor. Captured writers retain the same owner,
/// so teardown can release its reference without racing a still-live writer.
/// The last owner closes; no queue, flush task, or path reopening is involved.
final class DaemonLogFile: @unchecked Sendable {
    private let descriptor: Int32
    private let lock = NSLock()
    private let onClose: @Sendable () -> Void

    init?(path: String, onClose: @escaping @Sendable () -> Void = {}) {
        guard let fd = Self.open(path) else { return nil }
        descriptor = fd
        self.onClose = onClose
    }

    /// Opens a log to append to, for its owner alone. `daemon start` made the file with 0644, and a file that is there
    /// keeps its mode, so what others could do with it is taken away as well (#564): the socket folder can be one that
    /// others may enter (`--allow-unsafe-socket-dir`), and the log can hold text of pages.
    static func open(_ path: String) -> Int32? {
        let flags = O_WRONLY | O_CREAT | O_APPEND | O_CLOEXEC
        var fd = Darwin.open(path, flags | O_NOFOLLOW, mode_t(0o600))
        // Somebody made a link at the place of the log. What it leads to is written to, and is not a file of the daemon.
        let isLink = fd < 0 && errno == ELOOP
        if isLink { fd = Darwin.open(path, flags, mode_t(0o600)) }
        guard fd >= 0 else { return nil }
        var info = stat()
        // A file of somebody else is left as it is: they can change it anyway. Nothing here is a reason to have no log.
        if !isLink, fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_uid == geteuid() {
            _ = fchmod(fd, info.st_mode & 0o700)
            // A folder can hand down an access list that lets others read a file whatever its mode is.
            if let empty = acl_init(0) {
                _ = acl_set_fd_np(fd, empty, ACL_TYPE_EXTENDED)
                acl_free(UnsafeMutableRawPointer(empty))
            }
        }
        return fd
    }

    var descriptorFlagsForTesting: Int32 { fcntl(descriptor, F_GETFD) }

    /// Preserve JSON-line writes within this owner. O_APPEND also prevents
    /// an old Run's offset from overwriting a replacement Run's records.
    /// I/O failure remains best-effort; this is not a durable flush contract.
    func write(_ line: String) {
        let data = Data(line.utf8)
        withExtendedLifetime(self) {
            lock.withLock {
                data.withUnsafeBytes { raw in
                    var written = 0
                    while written < raw.count {
                        let count = Darwin.write(descriptor, raw.baseAddress!.advanced(by: written), raw.count - written)
                        if count < 0 && errno == EINTR { continue }
                        guard count > 0 else { return }
                        written += count
                    }
                }
            }
        }
    }

    deinit {
        // No active write can outlive its owner. Never retry close on a
        // descriptor that the kernel could already have released/reused.
        _ = Darwin.close(descriptor)
        onClose()
    }
}
