import Foundation

/// Feed only complete, independently checked ResultSlot frames. Carry at
/// most three encoded bytes between frames (a data URL may shift the split).
struct Base64Transfer {
    enum Failure: Error { case invalid }
    private var remainingHeader: Bool
    private var remainder = Data()
    private let expected: Int
    private var finished = false
    private(set) var bytes = Data()

    init(expected: Int, dataURL: Bool) {
        self.expected = expected
        remainingHeader = dataURL
    }

    mutating func append(_ frame: String) throws {
        guard !finished else { throw Failure.invalid }
        // The normal PDF frame is aligned. Decode it without copying the
        // encoded bytes through a second buffer or iterating Data byte by byte.
        if !remainingHeader && remainder.isEmpty && frame.utf8.count.isMultiple(of: 4) {
            guard let decoded = Data(base64Encoded: frame), decoded.count <= expected - bytes.count else {
                throw Failure.invalid
            }
            let padding = frame.utf8.count / 4 * 3 - decoded.count
            guard (0...2).contains(padding) else { throw Failure.invalid }
            if padding != 0 {
                guard frame.utf8.suffix(padding).allSatisfy({ $0 == 61 }) else { throw Failure.invalid }
                finished = true
            }
            bytes.append(decoded)
            return
        }
        var payload = frame.utf8[...]
        if remainingHeader {
            guard let comma = payload.firstIndex(of: 44) else { return }
            payload = payload[payload.index(after: comma)...]
            remainingHeader = false
        }
        var source = remainder
        source.append(contentsOf: payload)
        let count = source.count - source.count % 4
        remainder = Data(source.dropFirst(count))
        guard count > 0 else { return }
        let block = source.prefix(count)
        if let pad = block.range(of: Data([61]))?.lowerBound {
            guard remainder.isEmpty, pad >= count - 2, block[pad...].allSatisfy({ $0 == 61 }) else { throw Failure.invalid }
            finished = true
        }
        guard let decoded = Data(base64Encoded: block), decoded.count <= expected - bytes.count else {
            throw Failure.invalid
        }
        bytes.append(decoded)
    }

    func finish() throws -> Data {
        guard !remainingHeader, remainder.isEmpty, bytes.count == expected else { throw Failure.invalid }
        return bytes
    }
}

extension SafariBridge {
    static func readBase64(_ slot: ResultSlot, length: Int, bytes: Int, dataURL: Bool,
                           target: TargetDocument, firstMatch: Bool = false) async throws -> Data {
        var transfer = Base64Transfer(expected: bytes, dataURL: dataURL)
        _ = try await visitResultSlot(slot, length: length, target: target, firstMatch: firstMatch, removeAfterRead: false) {
            try transfer.append($0)
        }
        return try transfer.finish()
    }
}
