import Foundation

/// #360: `open` was asked to replace a page whose window shows a dialog.
struct NavigationUnderDialog: LocalizedError, Equatable {
    let message: String

    var errorDescription: String? {
        """
        A dialog is open in the window of the page that would be replaced: \(BlockingDialogWarning.messageText(message))
        Nothing was navigated: the dialog, and what someone is doing in it, would go away with the page.
        Answer the dialog first (`safari-browser dialog list` shows it), or open the page with --new-tab.
        """
    }
}
