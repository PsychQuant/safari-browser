import Foundation

/// Why `save-pdf` stopped (#338). A closed list; none of these falls back to another request.
enum SavePDFFailure: Equatable, Sendable {
    /// What a failure after the fetch can say about a service worker (#390 fix2, fix3).
    enum ServiceWorkerPart: Equatable, Sendable {
        /// A read made without `--allow-service-worker`, or one on a tab the page recorded as uncontrolled: no
        /// service worker could have had it, and no request was sent.
        case none
        /// A read made with the flag whose record of control could not be read back from the page.
        case unknown
        /// A read made with the flag on a tab a service worker controls, and the read's verdict: from the timing entries
        /// there were when the read failed, or, for a failure after the body was read, the one worked out then.
        case verdict(TabPDFReader.ServiceWorkerVerdict)
    }

    /// The tab's document is something else, for example an HTML page embedding a PDF.
    case notPDF(contentType: String)
    /// A service worker controls the tab and `--allow-service-worker` was not given (#390, comment 7201248012):
    /// refused before the fetch, so nothing was read and the service worker saw nothing.
    case serviceWorker
    /// The `only-if-cached` fetch rejected. WebKit does not hold the whole document (it was dropped, or the
    /// load stopped) or the page's policy blocked the read; the page cannot tell these apart (all are a
    /// `TypeError`). `detail` is the error's name, never its message. A read made with `--allow-service-worker` on a
    /// tab a service worker controls goes to the service worker when WebKit does not hold the document, so this
    /// and the failures after it say what `serviceWorker` knows: nothing for a read made without the flag or on a tab
    /// the page recorded as uncontrolled, the read's verdict on a controlled tab, and the conditional sentence when the
    /// record could not be read back (#390 fix3). A read made without the flag
    /// never reaches a service worker, and its message says plainly that no request was sent (#390 fix2).
    case notHeld(detail: String, serviceWorker: ServiceWorkerPart = .none)
    /// The fetch answered with something other than 200. On WebKit a PDF document answers 200 whatever the
    /// server sent, so this is for an engine that does not.
    case badStatus(code: Int, serviceWorker: ServiceWorkerPart = .none)
    /// The fetch answered and a later step in the page failed (reading the body, encoding it).
    case readFailed(detail: String, serviceWorker: ServiceWorkerPart = .none)
    /// Over `TabPDFReader.maxBytes`, reported before the bytes are encoded. The verdict is known by then (#390 fix4).
    case tooLarge(bytes: Int, serviceWorker: ServiceWorkerPart = .none)
    /// The start script did not run: the document is still loading, or its policy forbids scripts.
    case notScriptable
    /// What the read returned does not start with `%PDF-`. With the flag that can be a service worker's answer.
    case bytesNotPDF(serviceWorker: ServiceWorkerPart = .none)
    /// With the flag on a tab a service worker controls, a copy that starts with `%PDF-` but is not a readable PDF: the
    /// failure pdf-cache reports as `unreadablePDF`, whose message it keeps word for word, plus the read's verdict.
    /// Without a verdict the pdf-cache failure is thrown as it is (#390 fix5).
    case unreadablePDF(detail: String, serviceWorker: ServiceWorkerPart)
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
        case .notHeld(let detail, let part):
            return "Could not read the PDF from the tab (\(t(detail))): WebKit does not hold the whole document (it was dropped, or the load stopped), or the page's policy blocked the read. No request for the document was sent\(Self.serviceWorkerClause(part, answered: false)) Display the PDF again, or save it by hand."
        case .badStatus(let code, let part):
            return "The tab answered with HTTP \(code), so nothing was saved. No request was sent\(Self.serviceWorkerClause(part))"
        case .readFailed(let detail, let part):
            return "WebKit answered, but the tab could not prepare the document (\(t(detail))), so nothing was saved. No request was sent\(Self.serviceWorkerClause(part))"
        case .tooLarge(let bytes, let part):
            let base = "The PDF is \(bytes) bytes, over the \(TabPDFReader.maxBytes) byte limit of save-pdf. Nothing was written."
            return Self.serviceWorkerSentence(part).map { base + " " + $0 } ?? base
        case .notScriptable:
            return "The tab is not running scripts: it is still loading, or its policy forbids them. Nothing was read and no request was sent. Run this again when it has loaded, or save the PDF by hand."
        case .bytesNotPDF(let part):
            // The opening is what a downstream skill sorts on, so it changes only where it would be untrue (#390 fix4).
            let opening = Self.mayBeTheServiceWorkersAnswer(part) ? "What the read returned" : "What the tab holds"
            return "\(opening) does not start with %PDF-, so nothing was saved. No request was sent\(Self.serviceWorkerClause(part))"
        case .unreadablePDF(let detail, let part):
            let base = PDFCacheFailure.unreadablePDF(detail: detail).message
            return Self.serviceWorkerSentence(part).map { base + " " + $0 } ?? base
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

    /// What the page could say about a service worker, as one sentence, or nothing when it could not have had the read.
    /// It reports what the timing entries for the address show, not what happened to this read: another fetch of the
    /// address counts too (#390 fix3, fix4). `answered` is false for a read WebKit refused (`notHeld`): it got no answer,
    /// so the sentence does not say the answer can be the service worker's (#390 verify r5 row 7).
    static func serviceWorkerSentence(_ part: ServiceWorkerPart, answered: Bool = true) -> String? {
        switch part {
        case .none, .verdict(.none):
            return nil
        case .unknown:
            return "This read was made with --allow-service-worker, so it may have gone to a service worker" + (answered ? ", which can answer from the network." : ".")
        case .verdict(.seen):
            return "The timing entries for this address show that the service worker controlling this tab handled a fetch of it (service worker: seen)" + (answered ? ", so the answer can be the service worker's, from the network." : ".")
        case .verdict(.notSeen):
            return "The timing entries for this address show no fetch handled by the service worker controlling this tab (service worker: not-seen)."
        case .verdict(.unconfirmed):
            return "No timing entry for this address shows whether the service worker controlling this tab handled the read (service worker: unconfirmed)" + (answered ? "; it can answer from the network." : ".")
        }
    }

    /// The end of a sentence that says no request was sent.
    static func serviceWorkerClause(_ part: ServiceWorkerPart, answered: Bool = true) -> String {
        serviceWorkerSentence(part, answered: answered).map { ", unless through a service worker. " + $0 } ?? "."
    }

    /// Whether the bytes can be a service worker's answer rather than what the tab holds.
    static func mayBeTheServiceWorkersAnswer(_ part: ServiceWorkerPart) -> Bool {
        switch part {
        case .none, .verdict(.none), .verdict(.notSeen): return false
        case .unknown, .verdict(.seen), .verdict(.unconfirmed): return true
        }
    }

    /// The same failure with what the page said about a service worker, for a read made with `--allow-service-worker`.
    /// The four failures the page reports after the fetch take the part: `notHeld`, `badStatus`, `readFailed` and
    /// `tooLarge` (#390 fix3, fix4). Everything else is returned unchanged: the failures that say nothing about a request,
    /// and `bytesNotPDF` and `unreadablePDF`, whose part comes from the read that returned the bytes (#390 fix3, fix5).
    func withServiceWorker(_ part: ServiceWorkerPart) -> SavePDFFailure {
        switch self {
        case .notHeld(let detail, _): return .notHeld(detail: detail, serviceWorker: part)
        case .badStatus(let code, _): return .badStatus(code: code, serviceWorker: part)
        case .readFailed(let detail, _): return .readFailed(detail: detail, serviceWorker: part)
        case .tooLarge(let bytes, _): return .tooLarge(bytes: bytes, serviceWorker: part)
        default: return self
        }
    }
}
