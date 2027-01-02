import Foundation

enum CookieFetch {
    struct Completion: Decodable, Equatable {
        let bytes: Int
        let length: Int
        let error: String?
    }

    static func status(_ slot: ResultSlot) -> String {
        """
        (function(){ var s = \(slot.reference); if (!s) return 'gone';
            \(ResultSlot.touchStatement)
            if (!s.done) return 'wait';
            var message = s.error == null ? null : '' + s.error;
            if (message !== null && message.length > 16384) message = 'Oversized fetch error';
            return 'I1:' + JSON.stringify({bytes:s.actualBytes, length:s.len || 0, error:message});
        })()
        """
    }

    static func poll(url: String, seconds: Double, started: TimeInterval,
                     now: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
                     sleep: (UInt64) async throws -> Void = { try await Task.sleep(nanoseconds:$0) },
                     read: () async throws -> String) async throws -> Completion {
        let deadline = started + seconds
        while now() < deadline {
            try Task.checkCancellation()
            let raw = try await read()
            try Task.checkCancellation()
            let remaining = deadline - now()
            if raw == "gone" {
                throw SafariBrowserError.downloadFailed(url: RedactedURL(url), statusCode: nil,
                    reason: "the page was replaced before the fetch completed")
            }
            guard remaining > 0 else { break }
            if raw == "wait" {
                try await sleep(UInt64((min(0.1, remaining) * 1e9).rounded(.up)))
                continue
            }
            guard raw.hasPrefix("I1:"), raw.utf8.count <= 131072,
                  let result = try? JSONDecoder().decode(Completion.self, from: Data(raw.utf8.dropFirst(3))),
                  result.bytes >= 0, result.length >= 0 else {
                throw SafariBrowserError.downloadFailed(url: RedactedURL(url), statusCode: nil, reason: "invalid fetch status")
            }
            return result
        }
        throw SafariBrowserError.downloadFailed(url: RedactedURL(url), statusCode: nil,
            reason: "fetch did not complete within \(seconds) seconds")
    }
}
