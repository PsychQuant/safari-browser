## Why

While a dialog is open in one Safari window, JavaScript in the pages of the others gets no answer. The command waited for its time limit and said nothing about it: the dialog probe looks at the window of the target only (#489).

## What Changes

- After a timeout that nothing in the target's own window explains, all windows are looked at once, and a line names the window that has a dialog.
- Only its id is named, never the text of the dialog. The error stays the timeout, and nothing is pressed.

## Impact

- Affected specs: blocking-dialog-probe
- Affected code:
  - Modified: Sources/SafariBrowser/SafariBridge.swift, Sources/SafariBrowser/Utilities/BlockingDialogGate.swift, Sources/SafariBrowser/Utilities/WindowDialogObservation.swift, Tests/SafariBrowserTests/DialogHintWithoutAccessibilityTests.swift, README.md, CHANGELOG.md
