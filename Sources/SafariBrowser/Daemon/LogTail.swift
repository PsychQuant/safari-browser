import Foundation
import Darwin

enum LogTail {
    /// Freeze the end offset of the opened inode, even if the writer appends
    /// or rotates the log. Split on LF bytes before decoding complete lines.
    static func read(path: String, count: Int, blockSize: Int = 32_768) throws -> String {
        guard count > 0 else { return "" }
        guard blockSize > 0 else { throw POSIXError(.EINVAL) }
        // A link at the place of the log is followed, as `DaemonLogFile.open` does and `daemon logs` alone.
        let fd = open(path, O_RDONLY | O_CLOEXEC | O_NONBLOCK)
        guard fd >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        defer { close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG else {
            throw POSIXError(.EACCES)
        }
        var end = info.st_size
        var needed = count
        var parts = [Data]()
        while end > 0 && needed > 0 {
            let amount = Int(min(off_t(blockSize), end))
            let start = end - off_t(amount)
            var data = Data(count: amount)
            try data.withUnsafeMutableBytes { bytes in
                var readCount = 0
                while readCount < amount {
                    let n = pread(fd, bytes.baseAddress!.advanced(by:readCount), amount-readCount, start+off_t(readCount))
                    if n < 0 && errno == EINTR { continue }
                    guard n > 0 else { throw POSIXError(.EIO) }
                    readCount += n
                }
            }
            var cut = 0
            for i in data.indices.reversed() where data[i] == 10 {
                if end == info.st_size && i == amount-1 { continue }
                needed -= 1
                if needed == 0 { cut = i + 1; break }
            }
            parts.append(data.dropFirst(cut))
            end = start
        }
        var result = Data()
        for part in parts.reversed() { result.append(part) }
        guard let text = String(data:result,encoding:.utf8) else { throw POSIXError(.EILSEQ) }
        return text
    }
}
