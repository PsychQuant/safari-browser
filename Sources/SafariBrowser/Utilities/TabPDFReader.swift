import Darwin
import Foundation

/// Reads the PDF a tab displays from what WebKit already holds (#338).
///
/// A response marked `no-store` never reaches the disk cache `pdf-cache` reads, but WebKit keeps the
/// displayed document in memory, and `fetch(location.href, {cache: 'only-if-cached'})` answers from there.
/// That cache mode cannot reach the network by itself (a service worker that controls the page can, see below): without a held copy it rejects. This is the only fetch in the
/// script, and a rejection is a failure: there is no second attempt in any other mode.
///
/// A service worker can see the fetches of the page it controls and answer them from the network. So a page a
/// service worker controls is refused before the fetch unless the caller passes `--allow-service-worker`
/// (#390, comment 7201248012). With the flag the same read is sent and checked afterwards: the read's
/// `PerformanceResourceTiming` entry has a `workerStart` above 0 when a service worker handled it, which it does
/// when WebKit no longer holds the document (a PDF document fetching its own URL it holds was not handed to one,
/// Safari 27.3 and WebKit). The verdict is reported and the bytes are kept for every verdict. A page no service
/// worker controls never calls `performance`.
///
/// The scripts written here contain no address, because a script is a daemon log entry; the page reports back only the protocol, host and path. Finding the tab is
/// separate: `--url` reads the tabs' URLs as every command does.
///
/// What it saves is what the fetch answers: without the flag, and with it while WebKit holds the document, that is
/// what the tab holds; when the service worker handled a read made with the flag, it is the service worker's answer.
/// A server that sent part of a document gives that part: most such files fail the page check, and a PDF with
/// incremental updates cut at an earlier revision does not.
enum TabPDFReader {
    /// Refused before encoding: base64 grows the bytes by 4/3, and each 262,144 units is one `do JavaScript`.
    static let maxBytes = 268_435_456
    /// `only-if-cached` answers from memory; this bounds a page that never settles. It runs from before the
    /// read is started until the page reports a result. The transfer back is not under it: each chunk is one
    /// `do JavaScript` with its own process timeout.
    static let deadlineSeconds: Double = 60
    private static let pollNanoseconds: UInt64 = 100_000_000
    private static let detailLimit = 200
    /// What the start script answers. A tab that runs no scripts answers nothing.
    private static let startedReply = "started"

    /// What the read says about a service worker (#390). The raw values are the status field and the output.
    enum ServiceWorkerVerdict: String, Equatable, Sendable, CaseIterable {
        /// No service worker controls the tab.
        case none
        /// One controls it, and the read's timing entries all have `workerStart` 0.
        case notSeen = "not-seen"
        /// One controls it, and it handled the read.
        case seen
        /// One controls it, and no timing entry for the read tells whether it handled it.
        case unconfirmed
    }

    struct Read: Equatable {
        let bytes: Data
        let url: String
        let serviceWorker: ServiceWorkerVerdict

        init(bytes: Data, url: String, serviceWorker: ServiceWorkerVerdict = .none) {
            self.bytes = bytes
            self.url = url
            self.serviceWorker = serviceWorker
        }
    }

    enum Status: Equatable {
        case gone
        case wait
        case ok(bytes: Int, length: Int, serviceWorker: ServiceWorkerVerdict)
        case failed(SavePDFFailure)
        case damaged(String)
    }

    // MARK: - scripts

    /// Starts the read and returns at once; `statusScript` says when it is done. Nothing is declared in the
    /// page's scope. The slot exists before anything can fail, so every outcome is recorded on it, and it exists
    /// only in this document: every later step fails if the tab shows another one by then. Only the error's name
    /// is reported, because WebKit's message text is not ours and can carry the signed URL.
    ///
    /// `allowServiceWorker` is written in as a literal. Without it a page a service worker controls is refused
    /// before the fetch (#390). With it the page is read, and the verdict is worked out after the body is read and
    /// before its size is checked or it is encoded, against the address the read fetched; when such a read fails
    /// first, `fail` works it out from the timing entries there are at that moment (#390 fix3). The page records on the
    /// slot whether a service worker controls the tab. The flag changes nothing about the fetch itself.
    static func startScript(slot: ResultSlot, maxBytes: Int = TabPDFReader.maxBytes, allowServiceWorker: Bool = false) -> String {
        let ref = "window.\(slot.key)"
        return """
            (\(ResultSlot.sweepExpression), \(ref) = { u: \(ResultSlot.stampExpression) }, (function(s){
              function fail(code, detail) {
                if (code !== 'service-worker' && s.ctl === 'yes' && s.sw === 'none') { s.sw = verdict(t0, href); }
                s.fail = code; s.detail = ('' + detail).slice(0, \(detailLimit)); s.done = true;
              }
              function named(e) { return e && e.name ? e.name : 'Error'; }
              function verdict(t0, href) {
                try {
                  if (!(t0 >= 0) || typeof performance !== 'object' || !performance || typeof performance.getEntriesByType !== 'function') { return 'unconfirmed'; }
                  var want = href.split('#')[0], list = performance.getEntriesByType('resource'), found = false, unknown = false, most = 0;
                  for (var i = 0; i < list.length; i++) {
                    var e = list[i];
                    if (('' + e.name).split('#')[0] !== want || e.initiatorType !== 'fetch' || !(e.startTime >= t0)) { continue; }
                    found = true;
                    if (typeof e.workerStart !== 'number' || !(e.workerStart >= 0)) { unknown = true; continue; }
                    if (e.workerStart > most) { most = e.workerStart; }
                  }
                  return most > 0 ? 'seen' : (!found || unknown ? 'unconfirmed' : 'not-seen');
                } catch (e) { return 'unconfirmed'; }
              }
              try {
                var type = document.contentType;
                if (type !== 'application/pdf' && type !== 'text/pdf') { fail('not-pdf', type); return; }
                var controlled = !!(navigator.serviceWorker && navigator.serviceWorker.controller), allow = \(allowServiceWorker ? "true" : "false"), t0 = -1;
                s.ctl = controlled ? 'yes' : 'no';
                if (controlled && !allow) { fail('service-worker', ''); return; }
                s.sw = 'none';
                var href = '' + location.href;
                if (controlled) { try { t0 = performance.now(); } catch (e) { t0 = -1; } }
                s.shown = location.protocol + '//' + location.host + location.pathname;
                fetch(href, { cache: 'only-if-cached', mode: 'same-origin' })
                  .then(function(r){
                    if (r.status !== 200) { fail('status', r.status); return null; }
                    return r.blob();
                  }, function(e){ fail('not-held', named(e)); return null; })
                  .then(function(b){ if (!b) { return null; } s.bytes = b.size;
                    if (controlled) { s.sw = verdict(t0, href); }
                    if (b.size > \(maxBytes)) { fail('too-large', b.size); return null; }
                    return new Promise(function(res, rej){ var f = new FileReader();
                      f.onload = function(){ res(f.result); }; f.onerror = function(){ rej(f.error); }; f.readAsDataURL(b); }); })
                  .then(function(u){ if (u === null) { return; } var i = u.lastIndexOf(','); var t = i < 0 ? '' : u.slice(i + 1); s.text = t; s.len = t.length; s.done = true; })
                  .catch(function(e){ fail('read-failed', named(e)); });
              } catch (e) { fail('read-failed', named(e)); }
            })(\(ref)), '\(startedReply)')
            """
    }

    /// One of the four closed answers `parseStatus` reads.
    static func statusScript(slot: ResultSlot) -> String {
        "(function(){ var s = window.\(slot.key); if (!s) { return 'gone'; } \(ResultSlot.touchStatement) if (!s.done) { return 'wait'; } return s.fail ? 'fail:' + s.fail + ':' + s.detail : 'ok:' + s.bytes + ':' + s.len + ':' + s.sw; })()"
    }

    // Only success carries the address. Keep the closed status grammar
    // separate and bound the optional field before it crosses the bridge.
    static func completedStatus(_ slot: ResultSlot) -> String {
        """
        (function(status) {
            if (status.slice(0,3) !== 'ok:') return status;
            var s = window.\(slot.key);
            if (!s) return 'gone';
            if (typeof s.shown !== 'string' || s.shown.length > 16384) return status;
            return 'PDF1:' + JSON.stringify([status,s.shown]);
        })(\(statusScript(slot: slot)))
        """
    }

    static func splitStatus(_ reply: String) throws -> (String, String?) {
        if !reply.hasPrefix("PDF1:") { return (reply, nil) }
        guard reply.utf8.count <= 131072,
              let pair = try? JSONDecoder().decode([String].self, from: Data(reply.utf8.dropFirst(5))),
              pair.count == 2, pair[1].utf16.count <= 16384,
              case .ok = parseStatus(pair[0]), safeAddress(pair[1]) else {
            throw SafariBrowserError.savePDF(.damagedReply(detail: "invalid completion metadata"))
        }
        return (pair[0], pair[1])
    }

    private static func safeAddress(_ value: String) -> Bool {
        guard !value.unicodeScalars.contains(where: { $0.properties.generalCategory == .control }),
              !value.contains("\\"), let url = URLComponents(string: value) else { return false }
        return url.scheme != nil && url.user == nil && url.password == nil && url.query == nil && url.fragment == nil
    }

    private static func shownScript(slot: ResultSlot) -> String {
        "(function(){ var s = window.\(slot.key); return s && s.shown ? s.shown : ''; })()"
    }

    /// Whether the page found a service worker controlling the tab (`yes`, `no`, or nothing when it did not get that
    /// far) and the read's verdict, as `<ctl>:<verdict>`. Read beside the status, like `shownScript`, so the closed
    /// status format stays as it is (#390 fix3).
    private static func controlledScript(slot: ResultSlot) -> String {
        "(function(){ var s = window.\(slot.key); return s ? (s.ctl || '') + ':' + (s.sw || '') : ''; })()"
    }

    /// The page's record for a failed read made with the flag: no service worker for a tab it recorded as
    /// uncontrolled (`no:none`, the only record the page writes for one), the verdict for a controlled one, and unknown
    /// for anything else (#390 verify r5 row 14).
    static func serviceWorkerPart(record: String) -> SavePDFFailure.ServiceWorkerPart {
        let parts = record.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
        guard parts.count == 2 else { return .unknown }
        switch String(parts[0]) {
        case "no": return parts[1] == "none" ? .none : .unknown
        case "yes":
            if let verdict = ServiceWorkerVerdict(rawValue: String(parts[1])), verdict != .none { return .verdict(verdict) }
            return .unknown
        default: return .unknown
        }
    }

    /// Anything outside the closed format is damaged, never read as a result.
    static func parseStatus(_ raw: String) -> Status {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text == "gone" { return .gone }
        if text == "wait" { return .wait }
        func number(_ part: some StringProtocol) -> Int? {
            guard !part.isEmpty, part.utf8.allSatisfy({ $0 >= 0x30 && $0 <= 0x39 }) else { return nil }
            return Int(part)
        }
        if text.hasPrefix("ok:") {
            let parts = text.dropFirst(3).split(separator: ":", omittingEmptySubsequences: false)
            if parts.count == 3, let bytes = number(parts[0]), let length = number(parts[1]),
               let verdict = ServiceWorkerVerdict(rawValue: String(parts[2])) {
                return .ok(bytes: bytes, length: length, serviceWorker: verdict)
            }
            return .damaged("unexpected status")
        }
        if text.hasPrefix("fail:") {
            // By Unicode scalar: a detail starting with a combining mark fuses with the colon into one
            // Character, and a Character search would not find that colon (#255).
            let rest = text.dropFirst(5).unicodeScalars
            guard let colon = rest.firstIndex(of: ":") else { return .damaged("unexpected status") }
            let detail = String(rest[rest.index(after: colon)...])
            switch String(rest[..<colon]) {
            case "not-pdf": return .failed(.notPDF(contentType: detail))
            case "service-worker" where detail.isEmpty: return .failed(.serviceWorker)
            case "not-held": return .failed(.notHeld(detail: detail))
            case "read-failed": return .failed(.readFailed(detail: detail))
            case "status":
                if let code = number(detail) { return .failed(.badStatus(code: code)) }
            case "too-large":
                if let bytes = number(detail) { return .failed(.tooLarge(bytes: bytes)) }
            default: break
            }
        }
        return .damaged("unexpected status")
    }

    // MARK: - reading

    /// `target` is expected to be already resolved once (`resolveToAnchoredTarget`). Until the start script
    /// runs, a position names whatever is there and a pattern whatever matches, as for every command; from
    /// then on the slot ties the steps to that document. The slot is removed at the end, unless the tab has
    /// stopped answering (`ResultSlot.removalIsWorthTrying`). An abandoned slot is reclaimed later (#193).
    static func read(
        target: SafariBridge.TargetDocument, firstMatch: Bool = false,
        deadlineSeconds: Double = TabPDFReader.deadlineSeconds, allowServiceWorker: Bool = false
    ) async throws -> Read {
        func run(_ script: String) async throws -> String {
            try await SafariBridge.doJavaScript(script, target: target, firstMatch: firstMatch)
        }
        let slot = ResultSlot.make()
        let deadline = ContinuousClock.now + .seconds(deadlineSeconds)
        do {
            guard try await run(startScript(slot: slot, allowServiceWorker: allowServiceWorker)).trimmingCharacters(in: .whitespacesAndNewlines) == startedReply else {
                throw SafariBrowserError.savePDF(.notScriptable)
            }
            var address: String?
            let probe = statusScript(slot: slot)
            let (bytes, length, verdict) = try await awaitCompletion(
                slot: slot, deadline: deadline, deadlineSeconds: deadlineSeconds,
                allowServiceWorker: allowServiceWorker) { script in
                    guard script == probe else { return try await run(script) }
                    let (status, shown) = try splitStatus(try await run(completedStatus(slot)))
                    address = shown
                    return status
                }
            let shown: String
            if let address { shown = address }
            else {
                shown = try await run(shownScript(slot: slot)).trimmingCharacters(in: .whitespacesAndNewlines)
                guard shown.isEmpty || safeAddress(shown) else {
                    throw SafariBrowserError.savePDF(.damagedReply(detail: "invalid display address"))
                }
            }
            let decoded: Data
            do {
                decoded = try await SafariBridge.readBase64(slot, length: length, bytes: bytes, dataURL: false,
                                                            target: target, firstMatch: firstMatch)
            } catch is Base64Transfer.Failure {
                throw SafariBrowserError.savePDF(.damagedReply(detail: "the bytes did not decode or the length did not match"))
            } catch where ResultSlot.isIncompleteTransfer(error) {
                // The chunk read answers nothing when the slot is gone. Ask, because the two mean different things.
                if case .gone = parseStatus(try await run(statusScript(slot: slot))) { throw SafariBrowserError.savePDF(.pageReplaced) }
                throw SafariBrowserError.savePDF(.damagedReply(detail: "\(error.localizedDescription)"))
            }
            await SafariBridge.removeResultSlot(slot, target: target, firstMatch: firstMatch)
            return Read(bytes: decoded, url: shown, serviceWorker: verdict)
        } catch {
            await SafariBridge.removeResultSlot(slot, target: target, firstMatch: firstMatch, after: error)
            throw error
        }
    }

    /// The numbers are the page's word, so they are checked before they size anything on this side: the page
    /// script enforces the limit only for a page that did not replace it. The same holds for the verdict: without
    /// the flag the page answers success only for a tab no service worker controls, so any other verdict is a reply
    /// this call could not produce, and nothing is transferred. With the flag the refusal is the reply this call could
    /// not produce. A failure of a read made with the flag carries the page's record: nothing for a tab it recorded as
    /// uncontrolled, the read's verdict for a controlled one, and unknown when the record cannot be read back.
    /// Internal, not private, so a test can drive it with a fake page (#390 verify r5 row 9).
    static func awaitCompletion(
        slot: ResultSlot, deadline: ContinuousClock.Instant, deadlineSeconds: Double, allowServiceWorker: Bool,
        run: (String) async throws -> String
    ) async throws -> (bytes: Int, length: Int, verdict: ServiceWorkerVerdict) {
        while true {
            let status = parseStatus(try await run(statusScript(slot: slot)))
            switch status {
            case .ok, .wait: break
            case .failed(let failure):
                guard allowServiceWorker else { throw SafariBrowserError.savePDF(failure) }
                if failure == .serviceWorker {
                    throw SafariBrowserError.savePDF(.damagedReply(detail: "the service-worker refusal for a read made with --allow-service-worker"))
                }
                // Only a read made with the flag on a controlled tab can have reached a service worker (#390 fix2,
                // fix3). The record is read only for the failures that report it, and only before the deadline, so the
                // read stays within it; past the deadline the part is unknown. A cancellation stays a cancellation, also
                // one that came while the record was read (#390 verify r5 row 9).
                guard failure.withServiceWorker(.unknown) != failure else { throw SafariBrowserError.savePDF(failure) }
                var record = ""
                if ContinuousClock.now < deadline {
                    do { record = try await run(controlledScript(slot: slot)) } catch {
                        if error is CancellationError || Task.isCancelled { throw error }
                    }
                    try Task.checkCancellation()
                }
                throw SafariBrowserError.savePDF(failure.withServiceWorker(serviceWorkerPart(record: record)))
            case .gone: throw SafariBrowserError.savePDF(.pageReplaced)
            case .damaged(let detail): throw SafariBrowserError.savePDF(.damagedReply(detail: detail))
            }
            if ContinuousClock.now >= deadline {
                throw SafariBrowserError.savePDF(.timedOut(seconds: deadlineSeconds))
            }
            if case .ok(let bytes, let length, let verdict) = status {
                guard bytes <= maxBytes, length == (bytes + 2) / 3 * 4 else {
                    throw SafariBrowserError.savePDF(.damagedReply(detail: "the page announced \(bytes) bytes in \(length) characters"))
                }
                guard allowServiceWorker || verdict == .none else {
                    throw SafariBrowserError.savePDF(.damagedReply(detail: "the verdict \(verdict.rawValue) for a read made without --allow-service-worker"))
                }
                return (bytes, length, verdict)
            }
            try await Task.sleep(nanoseconds: pollNanoseconds)
        }
    }

    // MARK: - publishing

    /// Writes the bytes owner-only into a private folder and hands that file to `PDFCacheOutput.copyVerified`,
    /// which is the same path a cached PDF takes: `%PDF-`, readable pages, `--force`, one anchored folder.
    /// The private folder is removed whatever happens. This command needs no Full Disk Access, so Safari's
    /// cache folder is compared by its path and never opened: without the permission that is another app's
    /// data, and touching it can raise a dialog.
    static func publish(
        _ read: Read, to destination: String, force: Bool,
        stagingRoot: URL = FileManager.default.temporaryDirectory,
        protectedFolder: URL = TabPDFReader.cacheFolderPath
    ) throws -> PDFCacheOutput.Result {
        var template = Array(stagingRoot.appendingPathComponent("safari-browser-save-pdf-XXXXXX").path.utf8CString)
        guard mkdtemp(&template) != nil else {
            throw SafariBrowserError.savePDF(.stagingFailed(detail: String(cString: strerror(errno))))
        }
        let folder = URL(fileURLWithPath: String(nulTerminated: template), isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let staged = try stage(read.bytes, in: folder)
        do {
            return try PDFCacheOutput.copyVerified(
                from: staged, to: destination, force: force, protectedFolders: [protectedFolder],
                protectedFoldersByPathOnly: true, expectedSize: Int64(read.bytes.count))
        } catch SafariBrowserError.pdfCache(.notAPDF) {
            // Its message names the staged file, which the caller never heard of.
            throw SafariBrowserError.savePDF(.bytesNotPDF(serviceWorker: read.serviceWorker == .none ? .none : .verdict(read.serviceWorker)))
        }
        catch SafariBrowserError.pdfCache(.unreadablePDF(let detail)) where read.serviceWorker != .none {
            // The bytes may be the service worker's answer, so the verdict goes with them; the message keeps its opening.
            throw SafariBrowserError.savePDF(.unreadablePDF(detail: detail, serviceWorker: .verdict(read.serviceWorker)))
        }
    }

    /// Owner-only before a byte is written: a temporary folder can hand down an inheritable ACL.
    static func stage(_ bytes: Data, in folder: URL) throws -> URL {
        let staged = folder.appendingPathComponent("tab-document.pdf")
        let fd = open(staged.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard fd >= 0 else { throw SafariBrowserError.savePDF(.stagingFailed(detail: String(cString: strerror(errno)))) }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        do {
            try PDFCacheOutput.restrictToOwner(fd, destination: staged.path)
            try handle.write(contentsOf: bytes)
            try handle.close()
        } catch {
            throw SafariBrowserError.savePDF(.stagingFailed(detail: error.localizedDescription))
        }
        return staged
    }

    /// Safari's cache folder spelled as `F_GETPATH` reports a folder under it. Only the folders above the app
    /// containers are resolved, so a relocated `~/Library/Containers` is seen and nothing inside another app's
    /// container is touched to find this out.
    static var cacheFolderPath: URL {
        let containers = FileManager.default.homeDirectoryForCurrentUser.path + "/Library/Containers"
        let resolved = realpath(containers, nil)
        defer { free(resolved) }
        let base = resolved.map { String(cString: $0) } ?? containers
        return URL(fileURLWithPath: base + WebKitCacheReader.defaultCacheRoot.path.dropFirst(containers.count))
    }
}
