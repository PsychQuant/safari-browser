import ArgumentParser
import Foundation

/// Read PDFs Safari has already cached (#210).
///
/// A page-level request to a publisher can be judged automated traffic. The
/// copy Safari holds cannot: this command only reads files, so nothing leaves
/// the machine and nothing in Safari is driven. The one thing it asks Safari
/// for is the target tab's URL, and only when a tab flag is given.
///
/// Like `history` and `downloads` this exposes a record of what the user
/// viewed, so `list` carries a default limit and `get` acts only on an
/// explicit selection.
struct PDFCacheCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "pdf-cache",
        abstract: "List or copy PDFs Safari already cached, without any request (requires Full Disk Access)",
        subcommands: [PDFCacheList.self, PDFCacheGet.self]
    )
}

struct PDFCacheList: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "list",
        abstract: "List cached PDFs (key, partition, URL without query, size, time)"
    )

    @Option(name: .long, help: "Where to read: cache (default) or webkit-pdfs")
    var source: PDFCacheSource = .cache

    @Option(name: .long, help: "Maximum rows to return (default 50)")
    var limit: Int = 50

    @Flag(name: .long, help: "Output as JSON array")
    var json = false

    func validate() throws {
        guard limit > 0 else { throw ValidationError("--limit must be a positive integer.") }
    }

    func run() throws {
        try run(paths: .live, timeZone: .current)
    }

    func run(paths: PDFCachePaths, timeZone: TimeZone) throws {
        let render: () -> PDFCacheFormat.Rendered
        let jsonData: () throws -> Data
        switch source {
        case .cache:
            let scan = try WebKitCacheReader.scan(cacheRoot: paths.cacheRoot)
            if scan.unreadableRecords > 0 {
                LocalDataOutput.writeStderr(
                    "pdf-cache: \(scan.unreadableRecords) cached PDF(s) have a record this command cannot read and are not listed.\n")
            }
            if !scan.partialKeys.isEmpty {
                LocalDataOutput.writeStderr(
                    "pdf-cache: \(scan.partialKeys.count) cached PDF body(ies) hold only a byte range and are not listed.\n")
            }
            if !scan.outOfSyncKeys.isEmpty {
                LocalDataOutput.writeStderr(
                    "pdf-cache: \(scan.outOfSyncKeys.count) cached PDF(s) have a record that does not describe the body beside it (Safari was probably writing or replacing it) and are not listed.\n")
            }
            if scan.skippedFolders > 0 {
                LocalDataOutput.writeStderr(
                    "pdf-cache: \(scan.skippedFolders) folder(s) under Records/ have names this command does not recognise and were not read.\n")
            }
            render = { PDFCacheFormat.cacheListing(scan.pdfs, limit: limit, timeZone: timeZone) }
            jsonData = { try PDFCacheFormat.cacheListingJSON(scan.pdfs, limit: limit) }
            if scan.pdfs.isEmpty {
                LocalDataOutput.writeStderr("pdf-cache: no PDF found in the default profile's network cache.\n")
            }
        case .webkitPDFs:
            let listed = try WebKitTemporaryPDFs.scan(temporaryRoot: paths.temporaryRoot)
            render = { PDFCacheFormat.temporaryListing(listed, limit: limit, timeZone: timeZone) }
            jsonData = { try PDFCacheFormat.temporaryListingJSON(listed, limit: limit) }
            if listed.isEmpty { LocalDataOutput.writeStderr("pdf-cache: no PDF found in the WebKitPDFs folders.\n") }
        }
        // JSON prints no legend, and an agent reading rows is who the caution is for.
        if json {
            LocalDataOutput.writeStderr(PDFCacheFormat.listingCaution(source) + "\n")
            try LocalDataOutput.writeJSON(jsonData())
        } else {
            let rendered = render()
            LocalDataOutput.writeText(rendered.rows, legend: rendered.legend)
        }
    }
}

struct PDFCacheGet: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "get",
        abstract: "Copy one cached PDF to a file; needs an explicit selection and never picks for you",
        discussion: """
            Select exactly one of: a tab flag (--url, --url-exact, --url-endswith, --url-regex, \
            --window [--tab-in-window], --window-id [--tab-in-window], --document, --tab), --key <prefix>, or --source webkit-pdfs --file <name> (or <folder>/<name>). \
            A tab is matched by its exact URL (fragment removed); several matches stop and list the candidates, no match stops and says so. A row of `pdf-cache list` is not tied to any tab: --key and --file are for a PDF a person has identified. Only the default profile's cache is read, so --profile is refused.
            """
    )

    @Argument(help: "Where to write the PDF (the folder must exist)")
    var path: String

    @Option(name: .long, help: "Select by the start (8+ hex characters) of a key, for a PDF a person has identified in `pdf-cache list`")
    var key: String?

    @Option(name: .long, help: "Where to read: cache (default) or webkit-pdfs")
    var source: PDFCacheSource = .cache

    @Option(name: .long, help: "With --source webkit-pdfs: the file name to copy, or <folder>/<name> when several folders hold that name")
    var file: String?

    @Flag(name: .long, help: "Replace the destination if it exists")
    var force = false

    @Flag(name: .long, help: "Output as JSON object")
    var json = false

    @OptionGroup var target: TargetOptions

    func validate() throws {
        guard !path.isEmpty else { throw ValidationError("The destination path must not be empty.") }
        // The network cache this command reads is the default profile's. A named profile keeps its
        // own store, which is not read, so the flag is refused, not ignored. A tab of a named profile
        // chosen by --url or --window is looked up in the default store as well; `run` warns when the
        // name of its window begins with a profile (#243).
        if target.profileFlag != nil {
            throw ValidationError(
                "pdf-cache reads the default profile's network cache only; --profile is not supported.")
        }
        // The preferred profile (#554) says whose pages are meant. A tab of it has its address, and the copy in the cache
        // that is read can be another person's. A row of the list, by --key or --file, was picked by a person.
        if target.hasExplicitTarget, let preferred = PreferredProfile.current {
            throw ValidationError(
                "pdf-cache reads the default profile's network cache only, and \(preferred.place) names the profile \"\(TerminalText.escaped(preferred.name, limit: 254))\". "
                    + "`save-pdf` saves what the tab shows. With an empty \(PreferredProfile.key) a tab of any window can be named, and the default profile's cache is read.")
        }
        do {
            _ = try selectionForm()
        } catch let usage as PDFCacheSelection.UsageError {
            throw ValidationError(usage.message)
        } catch {
            // No selection at all is reported by run(), before anything is read.
        }
    }

    func selectionForm() throws -> PDFCacheSelection.Form {
        try PDFCacheSelection.form(hasTab: target.hasExplicitTarget, key: key, file: file, source: source)
    }

    func run() async throws {
        try await run(paths: .live)
    }

    /// Reads the URL of the target tab. Injectable so a test sees what the command asks Safari for
    /// (which target, whether `--first-match` was given) without a Safari.
    typealias TabURLReader = @Sendable (_ target: SafariBridge.TargetDocument, _ firstMatch: Bool) async throws -> (url: String, profilePrefix: Bool)

    /// `--profile` and a preferred profile are refused at parse time.
    static let liveTabURL: TabURLReader = { target, firstMatch in
        try await SafariBridge.getCurrentURLAndProfilePrefix(
            target: target, firstMatch: firstMatch, warnWriter: TargetOptions.stderrWarnWriter)
    }

    /// #243: only the default profile's cache is read, and a tab of a named profile has another one. The window's name
    /// is the only sign of a profile, and it is no proof, so this warns and refuses nothing. The name is not printed:
    /// a page can choose it.
    static let profileWarning = """
        pdf-cache: the name of this tab's window begins as a named profile's does. Only the default profile's cache is read: \
        a PDF found there can be another sign-in's copy of the same address, and finding none says nothing about this tab. \
        `save-pdf` saves what the tab shows. (A page title can look the same; the warning is then not about this tab.)

        """

    /// `paths` and `tabURL` are injectable so a test reads a synthetic cache and no Safari.
    func run(paths: PDFCachePaths, tabURL readTabURL: TabURLReader = PDFCacheGet.liveTabURL,
             note: (String) -> Void = LocalDataOutput.writeStderr) async throws {
        let form = try selectionForm()
        var tabURL: String?
        if case .tab = form {
            // #354: not pinned. The command reads one URL through the injected `readTabURL` seam and nothing
            // after it addresses the window; a pin outside the seam would reach Safari from a test (verify F22).
            let tab = try await readTabURL(target.resolve(), target.firstMatch)
            if tab.profilePrefix { note(Self.profileWarning) }
            tabURL = tab.url
        }
        let retrieved = try PDFCacheService.retrieve(
            form: form, tabURL: tabURL, paths: paths, destination: path, force: force)
        if json {
            print(String(decoding: try PDFCacheFormat.retrievedJSON(retrieved), as: UTF8.self))
        } else {
            print(PDFCacheFormat.retrievedRow(retrieved))
        }
    }
}
