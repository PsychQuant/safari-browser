import Foundation
import XCTest
@testable import SafariBrowser

/// One request as the daemon writes it to its log: through `DaemonLog.formatRequest`, which
/// `DaemonServer` calls. What must not reach the log is looked for in `line`, the whole of it; what
/// stays is looked for in the field it belongs to, because the line also holds a time and a UUID.
struct LoggedRequest {
    let line: String
    let row: [String: Any]

    init(method: String = "", params: String = "{}", result: Data? = nil, logFull: Bool = false) throws {
        line = DaemonLog.formatRequest(
            timestamp: Date(timeIntervalSince1970: 1_700_000_000), requestToken: UUID(), method: method,
            requestId: 1, durationMs: 0, params: Data(params.utf8), result: result, logFull: logFull, errorLog: nil)
        row = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any], line)
    }

    /// A field as JSON text.
    private func text(_ field: String) throws -> String {
        let value = try XCTUnwrap(row[field], field)
        return String(decoding: try JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed]), as: UTF8.self)
    }

    func params() throws -> String { try text("params") }
    func result() throws -> String { try text("result") }
}
