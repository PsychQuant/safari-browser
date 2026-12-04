import Foundation

/// Why `save-pdf` stopped (#338). A closed list; none of these falls back to another request.
enum SavePDFFailure: Equatable, Sendable {
    /// The tab's document is something else, for example an HTML page embedding a PDF.
    case notPDF(contentType: String)
    /// A service worker controls the tab and `--allow-service-worker` was not given (#390, comment 7201248012):
    /// refused before the fetch, so nothing was read and the service worker saw nothing.
    case serviceWorker
    /// The `only-if-cached` fetch rejected. WebKit does not hold the whole document (it was dropped, or the
    /// load stopped) or the page's policy blocked the read; the page cannot tell these apart (all are a
    /// `TypeError`). `detail` is the error's name, never its message. A read made with `--allow-service-worker` on a
    /// tab a service worker controls goes to the service worker when WebKit does not hold the document, so this
    /// and the failures after it name that exception when `serviceWorkerPossible` is set: for a read made with the
    /// flag unless the page recorded that no service worker controls the tab (#390 fix3), and for bytes that are not
    /// a PDF when the read's verdict was not `none`. A read made without the flag
    /// never reaches a service worker, and its message says plainly that no request was sent (#390 fix2).
    case notHeld(detail: String, serviceWorkerPossible: Bool = false)
    /// The fetch answered with something other than 200. On WebKit a PDF document answers 200 whatever the
    /// server sent, so this is for an engine that does not.
    case badStatus(code: Int, serviceWorkerPossible: Bool = false)
    /// The fetch answered and a later step in the page failed (reading the body, encoding it).
    case readFailed(detail: String, serviceWorkerPossible: Bool = false)
    /// Over `TabPDFReader.maxBytes`, reported before the bytes are encoded.
    case tooLarge(bytes: Int)
    /// The start script did not run: the document is still loading, or its policy forbids scripts.
    case notScriptable
    /// What the read returned does not start with `%PDF-`. With the flag that can be a service worker's answer.
    case bytesNotPDF(serviceWorkerPossible: Bool = false)
    /// The slot is gone: the page was replaced since the read started.
    case pageReplaced
    /// The page did not finish in time.
    case timedOut(seconds: Double)
    /// A reply outside the closed format, a transfer that did not check out, or a byte count that differs.
    case damagedReply(detail: String)
    /// The private temporary copy could not be written.
    case stagingFailed(detail: String)

    var message: String {
        func t(_ text: String) -> String { TerminalText.escaped(text) }
        switch self {
        case .notPDF(let contentType):
            return "The tab's document is '\(t(contentType))', not a PDF. save-pdf reads a tab that displays a PDF itself; a PDF embedded in an HTML page is not covered."
        case .serviceWorker:
            return "A service worker controls this tab, so nothing was read and no request was sent. To read it anyway, run again with --allow-service-worker: the read is the same, and when WebKit no longer holds the document the service worker receives it and can answer from the network."
        case .notHeld(let detail, let possible):
            return "Could not read the PDF from the tab (\(t(detail))): WebKit does not hold the whole document (it was dropped, or the load stopped), or the page's policy blocked the read. No request for the document was sent\(Self.serviceWorkerClause(possible)) Display the PDF again, or save it by hand."
        case .badStatus(let code, let possible):
            return "The tab answered with HTTP \(code), so nothing was saved. No request was sent\(Self.serviceWorkerClause(possible))"
        case .readFailed(let detail, let possible):
            return "WebKit answered, but the tab could not prepare the document (\(t(detail))), so nothing was saved. No request was sent\(Self.serviceWorkerClause(possible))"
        case .tooLarge(let bytes):
            return "The PDF is \(bytes) bytes, over the \(TabPDFReader.maxBytes) byte limit of save-pdf. Nothing was written."
        case .notScriptable:
            return "The tab is not running scripts: it is still loading, or its policy forbids them. Nothing was read and no request was sent. Run this again when it has loaded, or save the PDF by hand."
        case .bytesNotPDF(let possible):
            return "What the read returned does not start with %PDF-, so nothing was saved. No request was sent\(Self.serviceWorkerClause(possible))"
        case .pageReplaced:
            return "The tab's page was replaced during the read, so nothing was saved."
        case .timedOut(let seconds):
            return "The tab did not finish reading the PDF within \(seconds) seconds, so nothing was saved."
        case .damagedReply(let detail):
            return "The reply from the tab was damaged (\(t(detail))), so nothing was saved."
        case .stagingFailed(let detail):
            return "Could not write the temporary copy (\(t(detail))), so nothing was saved."
        }
    }

    /// The end of a sentence that says no request was sent: only a read made with `--allow-service-worker` can have
    /// reached a service worker, so only then does it name that exception (#390 fix2).
    static func serviceWorkerClause(_ possible: Bool) -> String {
        possible
            ? ", unless a service worker controls this tab: this read was made with --allow-service-worker, so it may have gone to the service worker, which can answer from the network."
            : "."
    }

    /// The same failure for a read made with `--allow-service-worker` on a tab a service worker may control, which
    /// is the only read that can reach one. Failures that say nothing about a request are returned unchanged, and so
    /// is `bytesNotPDF`, whose exception follows the read's verdict (#390 fix3).
    var withServiceWorkerPossible: SavePDFFailure {
        switch self {
        case .notHeld(let detail, _): return .notHeld(detail: detail, serviceWorkerPossible: true)
        case .badStatus(let code, _): return .badStatus(code: code, serviceWorkerPossible: true)
        case .readFailed(let detail, _): return .readFailed(detail: detail, serviceWorkerPossible: true)
        default: return self
        }
    }
}
