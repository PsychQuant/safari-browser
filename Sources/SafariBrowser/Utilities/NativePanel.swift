import Foundation

/// A panel that macOS draws for Safari, known by its identifier, which is the same in every language (#386; macOS 27.4).
enum NativePanel: String {
    case open = "open-panel"
    case save = "save-panel"
    case print = "PDPrintPanel"

    /// The folders of the side bar and the files. They are too many to read in time, and the names are the person's. Only in
    /// the two panels that have such lists: in another dialog a list is what it asks about.
    static let lists: Set = ["AXOutline", "AXTable", "AXBrowser", "AXList", "AXGrid"]
    var hasLists: Bool { self != .print }

    /// A panel that chooses or saves a file does not name the button that cancels it; the button has this identifier.
    static let cancelButton = "CancelButton"

    /// How many levels below such a panel its own text is. Further down it, or the title of a button, can be the name of a file.
    static let textDepth = 2

    /// What of a panel is in no answer of safari-browser. So it presses only the button that cancels one.
    static let notShown = "which file is selected, the name, the folder and the printer"
    static let notShownWithPrinter = "which file is selected, the name and the folder"

    /// `nodes` with the sheets in front, which are what a person has to answer (#386). A page that waits for the answer may not
    /// answer itself, and would take all the time. At most a quarter of the time goes to this, and little to each node.
    static func sheetsFirst<Node: Hashable>(_ nodes: [Node], scanNow: () -> DispatchTime = { .now() }, remaining: () throws -> Float, role: (Node, Float) -> String?) -> [Node] {
        guard let time = try? remaining() else { return nodes }
        let end = scanNow().uptimeNanoseconds + UInt64(Double(time) / 4 * 1_000_000_000)
        var sheets = Set<Node>()
        for node in nodes {
            let now = scanNow().uptimeNanoseconds
            guard now < end else { break }
            if role(node, min(time / 16, Float(Double(end - now) / 1_000_000_000))) == "AXSheet" { sheets.insert(node) }
        }
        return sheets.isEmpty ? nodes : nodes.filter(sheets.contains) + nodes.filter { !sheets.contains($0) }
    }
}

/// The button that cancels a panel could not be read. Any other is refused, so there is nothing to press.
struct PanelCancelUnknown: LocalizedError, Equatable {
    static let note = "The button that cancels this panel could not be read, and `dialog dismiss` presses no other in it. The person at the Mac has to answer it."
    var errorDescription: String? { "Nothing was pressed. " + Self.note }
}

/// A button of a panel that would choose, save or print something, and nothing was pressed.
struct PanelButtonRefused: LocalizedError, Equatable {
    let title: String
    /// The title of the button that cancels the panel, when that is known.
    let cancel: String?

    var errorDescription: String? {
        """
        Nothing was pressed. This is a panel that macOS draws for Safari, and `dialog dismiss` does not see \(NativePanel.notShown). \
        So it presses only the button that cancels it\(cancel.map { ", " + TerminalText.quotedDialogField($0) } ?? ", which could not be read").
        The person at the Mac has to press \(TerminalText.quotedDialogField(title)).
        """
    }
}
