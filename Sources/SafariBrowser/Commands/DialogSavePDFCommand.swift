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
            when the file is saved. When a step does not work, the panel is put back as it was, or the error says what may be open \
            still. Let the command end by itself: one that is stopped with Control-C can leave the menu or the panel open, and once a \
            page was sent to the printer after a program ended with that menu open.

            Safari's panel first saves the file under a name of its own, such as safari-browser-3F2504E0.pdf, in the folder \
            that was used last in Safari; the command moves it from there to <path>, or names it when it has to stay there. If that folder is synced to a cloud \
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
        try AccessibilityTrust.requireFilePanels()
        let name = "safari-browser-\(UUID().uuidString)", scope = try await self.scope.resolve()
        let windowID = try Self.window(in: scope, of: SafariBridge.observeBlockingDialogs(windowIDs: scope?.windowIDs)) {
            SafariBridge.observeBlockingDialogs(sharingTime: true)
        }
        let watch = try SavedFileWatch(named: name + ".pdf")
        defer { watch.stop() }
        let result = try await PrintPanelPDF(windowID: windowID, name: name, controls: PrintPanelAXControls.init).save(to: path, force: force, watch: watch)
        if json { print(String(decoding: try Self.json(result, windowID: windowID), as: UTF8.self)) } else {
            print("\(LocalDataOutput.sanitizeTextField(result.path))  \(result.size) B  \(result.pages) page(s)  from the panel that prints in Safari window id \(windowID)")
        }
    }

    /// The window with the panel that prints. A panel that saves can be one that is open over it: which one it is, is said by
    /// `PrintPanelPDF`, which looks at the window before it presses anything.
    static func window(in scope: DialogScope?, of observation: WindowDialogObservation, lookEverywhere: () -> WindowDialogObservation) throws -> Int {
        let (dialog, windowID) = try observation.oneDialog(scope: scope, flag: "dialog save-pdf", lookEverywhere: lookEverywhere)
        guard dialog.panel == .print || dialog.panel == .save else { throw PrintPanelFailure.notPrinting }
        return windowID
    }

    static func json(_ result: PDFCacheOutput.Result, windowID: Int) throws -> Data {
        try PDFCacheFormat.encode(["path": result.path, "size": result.size, "pages": result.pages, "source": "print-panel", "window_id": windowID] as [String: Any])
    }
}
