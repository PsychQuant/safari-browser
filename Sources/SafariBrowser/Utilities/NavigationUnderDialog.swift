import Foundation

/// #360: `open` was asked to replace a page whose window shows a dialog.
struct NavigationUnderDialog: LocalizedError, Equatable {
    let message: String
    /// The listing it suggests looks at this window only, when its id is known (#398).
    var window: BlockingDialogGate.WindowKey = .front

    var errorDescription: String? {
        """
        A dialog is open in the window of the page that would be replaced: \(BlockingDialogWarning.messageText(message))
        Nothing was navigated: another page can take the dialog, and what someone is doing in it, away.
        Answer the dialog first (`\(BlockingDialogWarning.listCommand(window))` shows it), or open the page with --new-tab.
        """
    }
}
