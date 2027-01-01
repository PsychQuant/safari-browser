# Proposal: idd-595-which-tab-closed

## Why

`close` looks whether the window has fewer tabs, because Safari takes a close and carries it out later while a dialog is open (#595). Another tab that closes at that moment has the same effect, and `close` then said that its own tab was closed. An answer that was cut off counted as closed too.

## What Changes

- The address of the tab has to be there less often than before.
- An answer that is not one of the script, or that did not come, is not taken for a success.
- An uncertain close takes the noted positions of its own window only, not those of all windows.
- The tests of the scan for dialogs, of the clipboard of `upload --native` and of the daemon also run on a Mac without a desktop session, and a workflow runs the tests when `close` is changed.

## Non-Goals

- The other tabs are not compared. A list that has to be the same but for one tab says "not known" after a close that worked, when a neighbour loads or two tabs have the same address.
- A tab that moved to another window is not looked for.

## Impact

- Affected specs: `document-targeting`
- Affected code:
  - New: Tests/SafariBrowserTests/CloseReceiptTests.swift, Tests/SafariBrowserTests/OfflineAppleScript.swift, Tests/SafariBrowserTests/UploadTestPasteboard.swift, Tests/close-modal-harness-test.py, Tests/close-modal-live.py, .github/workflows/close-macos.yml
  - Modified: Sources/SafariBrowser/SafariBridge+WindowLevel.swift, Sources/SafariBrowser/Utilities/TabStaysOpen.swift, Sources/SafariBrowser/Commands/CloseCommand.swift, Sources/SafariBrowser/Commands/UploadCommand.swift, Sources/SafariBrowser/Utilities/BackgroundTabs.swift, Sources/SafariBrowser/Utilities/FileURLClipboard.swift, Sources/SafariBrowser/Utilities/DialogTreeScanner.swift, Sources/SafariBrowser/Utilities/GlobalDialogProbe.swift, Sources/SafariBrowser/Utilities/NativePanel.swift, Tests/SafariBrowserTests/WindowLevelCloseTests.swift, README.md, CHANGELOG.md

Refs #595
