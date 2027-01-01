import Darwin
import Foundation

extension Data {
    /// Search only this slice. The offset returned by memchr is relative
    /// to its first byte, while Data indices can start above zero.
    var firstLineFeedIndex: Index? {
        withUnsafeBytes { bytes in
            guard !bytes.isEmpty, let base = bytes.baseAddress,
                  let match = memchr(base, 10, bytes.count) else { return nil }
            return startIndex + base.distance(to: match)
        }
    }
}
