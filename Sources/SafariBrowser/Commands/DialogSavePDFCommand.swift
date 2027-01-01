import ArgumentParser
import Foundation

/// `dialog save-pdf` (#302): a page that opened the panel that prints is saved as a PDF. It presses buttons in that panel, as
/// `dialog dismiss` does, and neither brings Safari to the front nor presses a key.
struct DialogSavePDFCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "save-pdf",
        abstract: "Save the page that is being printed as a PDF, through the panel that prints, and print nothing",
        discussion: """
            For a page that opens the panel that prints by itself. It uses the "PDF" menu of the panel, which closes the panel \
            when the file is saved. When a step does not work, the panel is left as it was.

            Safari's panel first saves the file under a name of its own, such as safari-browser-3F2504E0.pdf, in the folder \
            that was used last in Safari; the command moves it from there to <path>. If that folder is synced to a cloud \
            service, the file can be there for a moment. As with any PDF that macOS makes, the file can name the owner of the \
            Mac as its author.

            Neither the cursor, the keyboard, the clipboard nor the front window is used. macOS 27.4 was measured; on another \
            version the panel can differ, and the command then says which step did not work.
            """
    )

    @Argument(help: "Where to write the PDF (the folder must exist)")
    var path: String

    @Flag(name: .long, help: "Replace the destination if it exists")
    var force = false

    @Flag(name: .long, help: "Output as JSON object")
    var json = false

    @OptionGroup var scope: DialogScopeOptions

    func validate() throws {
        guard !path.isEmpty else { throw ValidationError("The destination path must not be empty.") }
    }

    func run() async throws {
        try PDFCacheOutput.refuseExistingDestination(path, force: force)
        let scope = try await self.scope.resolve()
        let (dialog, windowID) = try SafariBridge.observeBlockingDialogs(windowIDs: scope?.windowIDs).oneDialog(scope: scope, flag: "dialog save-pdf") {
            SafariBridge.observeBlockingDialogs(sharingTime: true)
        }
        guard dialog.panel == .print else { throw PrintPanelFailure.notPrinting }
        let name = "safari-browser-\(UUID().uuidString)", watch = try SavedFileWatch(named: name + ".pdf")
        defer { watch.stop() }
        let result = try await PrintPanelPDF(windowID: windowID, name: name, controls: PrintPanelAXControls.init).save(to: path, force: force, watch: watch)
        if json { print(String(decoding: try Self.json(result, windowID: windowID), as: UTF8.self)) } else {
            print("\(LocalDataOutput.sanitizeTextField(result.path))  \(result.size) B  \(result.pages) page(s)  from the panel that prints in Safari window id \(windowID)")
        }
    }

    static func json(_ result: PDFCacheOutput.Result, windowID: Int) throws -> Data {
        try PDFCacheFormat.encode(["path": result.path, "size": result.size, "pages": result.pages, "source": "print-panel", "window_id": windowID] as [String: Any])
    }
}
