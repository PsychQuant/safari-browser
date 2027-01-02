import Foundation

/// Only for ASCII produced by Data.base64EncodedString(). Never split arbitrary user text here.
struct UploadChunks: Sequence {
    private let encoded: String
    private let size: Int

    init(_ encoded: String, size: Int = 200_000) {
        precondition(size > 0)
        self.encoded = encoded
        self.size = size
    }

    var count: Int {
        let bytes = encoded.utf8.count
        return bytes / size + (bytes % size == 0 ? 0 : 1)
    }

    func makeIterator() -> AnyIterator<String> {
        var start = encoded.startIndex
        return AnyIterator {
            guard start < encoded.endIndex else { return nil }
            let end = encoded.utf8.index(start, offsetBy: size, limitedBy: encoded.endIndex) ?? encoded.endIndex
            defer { start = end }
            return String(encoded[start..<end])
        }
    }

    /// Keep the typed array in the file field's realm, even for the compatibility path.
    static func decodeJS(realm: String) -> String {
        """
        var bytes, TypedBytes = \(realm).Uint8Array;
        if (typeof TypedBytes.fromBase64 === 'function') {
            bytes = TypedBytes.fromBase64(full);
            if (!(bytes instanceof TypedBytes)) throw new Error('Invalid file bytes');
        } else {
            var bin = atob(full);
            bytes = new TypedBytes(bin.length);
            for (var i = 0; i < bin.length; i++) bytes[i] = bin.charCodeAt(i);
            bin = null;
        }
        var padding = full.endsWith('==') ? 2 : (full.endsWith('=') ? 1 : 0);
        if (bytes.length !== full.length / 4 * 3 - padding) throw new Error('Incomplete file bytes');
        full = null;
        """
    }
}
