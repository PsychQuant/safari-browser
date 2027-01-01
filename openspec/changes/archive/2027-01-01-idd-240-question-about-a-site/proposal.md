# Proposal: idd-240-question-about-a-site

## Why

Safari asks whether a site may download, and an agent was told that nothing is in the way (#240). Measured on macOS 27.4, the question is found by now: `dialog list` shows its text and buttons, and commands that run JavaScript in the tab stop. To cancel it stores nothing in the settings of Safari: its database had no row for the site before and after. Three things are still wrong. The error calls it a dialog of the page or a file dialog and says that JavaScript cannot run under it. `dialog dismiss` says that a dialog is still present when it is only fading out. And nothing says that the question cannot be seen while its tab is not the current one.

## What Changes

- The error for a dialog in the way names a question of Safari and a panel beside a dialog of the page, says not to repeat what was done on the page, and leaves it to the person to allow it.
- After a press, `dialog dismiss` looks again for about a second while the same dialog is still seen or the window cannot be read whole.
- The note about dialogs that cannot be found names a tab that is not the current one.

## Non-Goals

- `dialog dismiss --button` still presses the button that allows it, when it is named. A page cannot be told from Safari by the words of a button.
- A question in a tab that is not the current one is not found: nothing in the accessibility tree shows it.
- `downloads` does not list what waits for the answer: Safari does not write it to its history.

## Impact

- Affected specs: `blocking-dialog-probe`, `scoped-dialog-inspection`
- Affected code:
  - Modified: Sources/SafariBrowser/Commands/DialogCommand.swift, Sources/SafariBrowser/Utilities/Errors.swift, Tests/SafariBrowserTests/ScopedDialogCommandTests.swift, Tests/SafariBrowserTests/BlockingDialogErrorTests.swift, README.md, CHANGELOG.md

Refs #240
