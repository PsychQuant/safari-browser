import Foundation

/// #595: Safari took the close of a tab, and it is not known to have carried it out. A dialog in the window does that; the tab can still close
/// when somebody answers it, so the command says so and does not close anything a second time.
struct TabStaysOpen: LocalizedError, Equatable {
    /// Where the tab is, when Safari said it.
    let place: SafariBridge.TabPlace?

    var errorDescription: String? {
        let tab = place.map { "tab \($0.tab) of window id \($0.window)" } ?? "the tab"
        let list = "safari-browser dialog list" + (place.map { " --window-id \($0.window)" } ?? "")
        return """
            It is not known that Safari closed \(tab): after one second its window has as many tabs as before, or did not answer.
            A dialog in the window can keep the tab open, and it can close later, when the dialog is answered.
            Look at the window before you go on, and do not repeat the close: \(list)
            """
    }
}
