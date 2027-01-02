import ArgumentParser
import Foundation

/// #31: download a DOM element's raw resource to disk.
///
/// Complementary to `screenshot --element` (#30): that produces lossy
/// rasterized PNG via AX+CoreGraphics; this produces lossless original
/// bytes via JS+HTTP. Does NOT require Accessibility permission.
struct SaveImageCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "save-image",
        abstract: "Download a DOM element's raw resource (img/video/audio/picture src or inline SVG outerHTML)"
    )

    @Argument(help: "Output file path; bytes are written verbatim with no extension inference")
    var path: String

    @Option(name: .long, help: "CSS selector for the element (required; light DOM only)")
    var element: String

    @Option(name: .customLong("element-index"), help: "1-indexed match picker for --element (disambiguates multi-match)")
    var elementIndex: Int?

    @Option(name: .long, help: "Which resource attribute to read: currentSrc (default) / src / poster")
    var track: String = "currentSrc"

    @Flag(name: .long, help: "Fetch via Safari's own fetch() to inherit cookies/session (10 MB hard cap)")
    var withCookies = false

    @Flag(name: .customLong("show-url"), help: "When the download fails, also print the resource's whole address on stderr (errors shorten it: a query can be a credential). A data: address is not printed: it is the resource itself")
    var showURL = false

    @OptionGroup var target: TargetOptions

    func validate() throws {
        if let idx = elementIndex, idx < 1 {
            throw ValidationError("--element-index must be >= 1 (got \(idx))")
        }
        if SafariBridge.ResourceTrack(rawValue: track) == nil {
            throw ValidationError("--track must be one of: currentSrc, src, poster (got \"\(track)\")")
        }
    }

    func run() async throws {
        // #354: --window N becomes the id of that window, once, before anything reaches Safari.
        let target = try await self.target.pinWindowAtStart(for: .reads)
        let trackEnum = SafariBridge.ResourceTrack(rawValue: track) ?? .currentSrc
        // #51: scope to --profile up front so the concrete target carries the
        // profile resolution into resolveElementResource / fetchResourceWithCookies
        // / doJavaScript without each needing a profile: parameter.
        // #231: and `--first-match` is honoured (`resolveFirstMatchOnce` says how).
        let docTarget = try await target.resolveFirstMatchOnce()

        // The resolver that produced an identity-anchored tab already checked
        // its profile and dialog. The page read still performs its URL guard.
        switch docTarget {
        case .resolvedTab(let id, _, _, _), .anchoredCurrentTab(let id, _, _):
            BlockingDialogGate.shared.check(.id(id))
        default:
            _ = try await SafariBridge.resolveNativeTarget(from: docTarget)
        }

        // Resolve element → ElementResource (throws element errors)
        let resource = try await SafariBridge.resolveElementResource(
            selector: element,
            target: docTarget,
            track: trackEnum,
            elementIndex: elementIndex,
            // #233: a tab that navigated away is looked up again with the flag. Not when the download
            // runs in the page too: both must happen in one tab.
            firstMatch: target.firstMatch && !withCookies,
            warnWriter: TargetOptions.stderrWarnWriter
        )

        // Dispatch based on resource kind
        switch resource {
        case .inlineSVG(let outerHTML):
            try writeSVG(outerHTML, to: path)

        case .url(let urlString, let page):
            // Only the download is inside: a file that cannot be written is no failure of the address.
            let bytes = try await Self.sayingTheAddress(urlString, onFailure: showURL) {
                try await resourceBytes(urlString, docTarget: docTarget, page: page)
            }
            try writeBytes(bytes, to: path)
        }
    }

    /// Runs a download; when it fails and the person asked for it, the whole address goes to `note` (#229).
    static func sayingTheAddress<T>(
        _ urlString: String, onFailure asked: Bool, note: (String) -> Void = LocalDataOutput.writeStderr,
        _ download: () async throws -> T
    ) async throws -> T {
        do {
            return try await download()
        } catch {
            // A download that was cancelled did not fail.
            if asked, !(error is CancellationError), let line = wholeAddressLine(urlString) { note(line) }
            throw error
        }
    }

    /// The address `--show-url` prints. A `data:` address is the resource itself, so it is not printed.
    static func wholeAddressLine(_ urlString: String) -> String? {
        guard extractSchemeFrom(urlString) != "data" else { return nil }
        return "save-image: the address that failed: \(TerminalText.escaped(urlString))\n"
    }

    /// Inline SVG: serialize outerHTML to UTF-8 at user's path.
    /// No HTTP request, no network, no MIME inference.
    private func writeSVG(_ outerHTML: String, to path: String) throws {
        guard let data = outerHTML.data(using: .utf8) else {
            throw SafariBrowserError.downloadFailed(
                url: RedactedURL("(inline SVG)"),
                statusCode: nil,
                reason: "could not encode SVG outerHTML as UTF-8"
            )
        }
        let url = URL(fileURLWithPath: path)
        try data.write(to: url)
    }

    /// URL dispatch by scheme:
    ///   - data:   → Foundation decode, no network
    ///   - http:   → URLSession + stderr warn
    ///   - https:  → URLSession
    ///   - --with-cookies → JS fetch bridge (overrides scheme choice for http/https)
    ///   - other   → unsupportedURLScheme fail-closed
    private func resourceBytes(_ urlString: String, docTarget: SafariBridge.TargetDocument, page: SafariBridge.SourcePage) async throws -> Data {
        let scheme = extractScheme(urlString)

        // data: URLs bypass URLSession regardless of --with-cookies
        if scheme == "data" {
            return try decodeDataURL(urlString)
        }

        // Supported network schemes: http, https
        guard scheme == "http" || scheme == "https" else {
            throw SafariBrowserError.unsupportedURLScheme(url: RedactedURL(urlString), scheme: scheme)
        }

        // HTTP stderr warn (non-blocking)
        if scheme == "http" {
            FileHandle.standardError.write(Data(
                "⚠️  Downloading over http:// — contents and cookies traverse cleartext\n".utf8
            ))
        }

        if withCookies {
            return try await SafariBridge.fetchResourceWithCookies(url: urlString, target: docTarget)
        }
        return try await Self.fetchViaURLSession(urlString, page: page)
    }

    /// URLSession fetch with Safari-equivalent Referer + User-Agent.
    /// The first request's Referer follows `strict-origin-when-cross-origin`
    /// (`refererHeader`, #336); a cross-origin redirect drops it.
    static func fetchViaURLSession(
        _ urlString: String,
        page: SafariBridge.SourcePage,
        configuration: URLSessionConfiguration = .ephemeral
    ) async throws -> Data {
        guard let url = URL(string: urlString) else {
            throw SafariBrowserError.downloadFailed(
                url: RedactedURL(urlString), statusCode: nil, reason: "malformed URL"
            )
        }

        let request = Self.downloadRequest(for: url, page: page)
        let delegate = CrossOriginRefererDropDelegate(originalReferer: page.url)
        let session = URLSession(configuration: configuration, delegate: delegate, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }

        let data: Data, response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            if Task.isCancelled { throw CancellationError() }
            // An error of the network layer can keep the whole address in its details, and prints it (#229). Most are a
            // `URLError`, but not all.
            let name = (error as? URLError).map { "URLError \($0.code.rawValue)" } ?? "\((error as NSError).domain) \((error as NSError).code)"
            throw SafariBrowserError.downloadFailed(
                url: RedactedURL(urlString), statusCode: nil,
                reason: "\(error.localizedDescription.replacingOccurrences(of: urlString, with: RedactedURL(urlString).text)) (\(name))"
            )
        }
        guard let httpResponse = response as? HTTPURLResponse else {
            throw SafariBrowserError.downloadFailed(
                url: RedactedURL(urlString), statusCode: nil, reason: "non-HTTP response"
            )
        }
        guard (200..<300).contains(httpResponse.statusCode) else {
            throw SafariBrowserError.downloadFailed(
                url: RedactedURL(urlString),
                statusCode: httpResponse.statusCode,
                reason: HTTPURLResponse.localizedString(forStatusCode: httpResponse.statusCode)
            )
        }
        return data
    }

    static func downloadRequest(for url: URL, page: SafariBridge.SourcePage) -> URLRequest {
        var request = URLRequest(url: url)
        // #336: not the document URL as is: its fragment never, its path and query
        // only to the same origin, nothing on an https -> http downgrade.
        if let referer = refererHeader(documentURL: page.url, requestURL: url) {
            request.setValue(referer, forHTTPHeaderField: "Referer")
        }
        if !page.userAgent.isEmpty {
            request.setValue(page.userAgent, forHTTPHeaderField: "User-Agent")
        }
        return request
    }

    /// Write bytes to user path verbatim. Overwrites silently.
    /// No MIME inference, no extension check, no Content-Type reading.
    private func writeBytes(_ bytes: Data, to path: String) throws {
        let url = URL(fileURLWithPath: path)
        try bytes.write(to: url)
    }

    /// Extract URL scheme (lowercased) without relying on URLComponents.
    /// data:, blob:, javascript: URLs often fail URLComponents parsing
    /// but still start with `<scheme>:` — split on first colon.
    internal static func extractSchemeFrom(_ urlString: String) -> String {
        guard let colon = urlString.firstIndex(of: ":") else { return "" }
        // Only what can be a scheme: in an address without one, the text before a `:` can be the start of a query.
        let scheme = urlString[..<colon].utf8
        func isLetter(_ byte: UInt8) -> Bool { (0x61...0x7A).contains(byte | 0x20) }
        guard scheme.first.map(isLetter) == true,
              scheme.allSatisfy({ isLetter($0) || (0x30...0x39).contains($0) || [0x2B, 0x2D, 0x2E].contains($0) }) else { return "" }
        return String(urlString[..<colon]).lowercased()
    }

    private func extractScheme(_ urlString: String) -> String {
        Self.extractSchemeFrom(urlString)
    }

    /// Decode a `data:<mime>;base64,<payload>` URL into raw bytes.
    /// Also handles `data:<mime>,<payload>` (non-base64, percent-encoded).
    internal static func decodeDataURL(_ urlString: String) throws -> Data {
        // Strip `data:` prefix
        guard urlString.hasPrefix("data:") else {
            throw SafariBrowserError.downloadFailed(
                url: RedactedURL(urlString), statusCode: nil, reason: "not a data URL"
            )
        }
        let afterPrefix = String(urlString.dropFirst(5))

        // Split on first comma: `<mime>[;base64],<payload>`
        guard let commaIdx = afterPrefix.firstIndex(of: ",") else {
            throw SafariBrowserError.downloadFailed(
                url: RedactedURL(urlString), statusCode: nil, reason: "malformed data URL (no comma)"
            )
        }
        let metadata = afterPrefix[..<commaIdx]
        let payload = String(afterPrefix[afterPrefix.index(after: commaIdx)...])

        if metadata.contains(";base64") {
            guard let decoded = Data(base64Encoded: payload) else {
                throw SafariBrowserError.downloadFailed(
                    url: RedactedURL(urlString), statusCode: nil, reason: "invalid base64 payload in data URL"
                )
            }
            return decoded
        } else {
            // Percent-decoded text data URL
            guard let decoded = payload.removingPercentEncoding?.data(using: .utf8) else {
                throw SafariBrowserError.downloadFailed(
                    url: RedactedURL(urlString), statusCode: nil, reason: "invalid percent-encoded payload in data URL"
                )
            }
            return decoded
        }
    }

    private func decodeDataURL(_ urlString: String) throws -> Data {
        try Self.decodeDataURL(urlString)
    }
}

/// #31: URLSession delegate that drops the `Referer` header on
/// cross-origin redirects, which is stricter than Safari (it would send the
/// origin). A same-origin redirect gets the same value the first request
/// would (`refererHeader`, #336). `originalReferer` is the document URL.
private final class CrossOriginRefererDropDelegate: NSObject, URLSessionTaskDelegate {
    let originalReferer: String

    init(originalReferer: String) {
        self.originalReferer = originalReferer
        super.init()
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        var redirected = request
        if SaveImageCommand.isCrossOrigin(from: originalReferer, to: request.url) {
            redirected.setValue(nil, forHTTPHeaderField: "Referer")
        } else if let url = request.url,
                  let referer = SaveImageCommand.refererHeader(documentURL: originalReferer, requestURL: url) {
            redirected.setValue(referer, forHTTPHeaderField: "Referer")
        } else {
            redirected.setValue(nil, forHTTPHeaderField: "Referer")
        }
        completionHandler(redirected)
    }
}

extension SaveImageCommand {
    /// Origin = scheme + host + port. Returns true iff the two URLs
    /// differ in any of those three components. Used by the redirect
    /// delegate to decide whether to drop the Referer header.
    /// Exposed for unit testing.
    static func isCrossOrigin(from fromURLString: String, to toURL: URL?) -> Bool {
        guard let to = toURL else { return true }
        guard let from = URL(string: fromURLString) else { return true }
        if (from.scheme ?? "").lowercased() != (to.scheme ?? "").lowercased() { return true }
        if (from.host ?? "").lowercased() != (to.host ?? "").lowercased() { return true }
        // port: nil == default port for scheme; treat missing as equal
        // only when both are missing (same host implies same default).
        if from.port != to.port { return true }
        return false
    }

    /// #336: the `Referer` a request for `requestURL` gets from a page at
    /// `documentURL`, under `strict-origin-when-cross-origin` (Safari's default
    /// policy), or nil for none:
    ///   - same origin: the document URL without its fragment;
    ///   - an https page asking for a non-https resource: none;
    ///   - any other cross-origin request: the origin only (`https://host[:port]/`).
    /// User name and password are never sent. A document URL that is not
    /// http(s) (`about:blank`, `file:`) or does not parse gives none.
    /// Stricter than the standard in one case: an https page asking for
    /// `http://localhost` gets none, not the origin.
    static func refererHeader(documentURL: String, requestURL: URL) -> String? {
        guard var components = URLComponents(string: documentURL),
              let scheme = components.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = components.host, !host.isEmpty else { return nil }
        components.user = nil
        components.password = nil
        components.fragment = nil
        if !isCrossOrigin(from: documentURL, to: requestURL) {
            return components.string
        }
        if scheme == "https" && (requestURL.scheme ?? "").lowercased() != "https" {
            return nil
        }
        components.path = "/"
        components.query = nil
        return components.string
    }
}
