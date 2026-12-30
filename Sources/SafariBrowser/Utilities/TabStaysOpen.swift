import Foundation

/// #595: Safari took the close of a tab and has not carried it out. A dialog in the window does that; the tab can still close
/// when somebody answers it, so the command says so and does not close anything a second time.
struct TabStaysOpen: LocalizedError, Equatable {
    /// Where the tab is, when Safari said it.
    let place: SafariBridge.TabPlace?

    var errorDescription: String? {
        let tab = place.map { "tab \($0.tab) of window id \($0.window)" } ?? "the tab"
        let list = "safari-browser dialog list" + (place.map { " --window-id \($0.window)" } ?? "")
        return """
            Safari has not closed \(tab). A dialog in its window can keep it open, and it can close later, when the dialog is answered.
            Look at it before you go on, and do not repeat the close: \(list)
            """
    }
}
