## Why

Some messages of `dialog dismiss` had changed without being specified, and two of them did not say which window was looked at. Nothing tested that the read just before a press is confined to the given window, or that a dismissal without a scope stays with the window it first found the dialog in. One specification still said that nothing changes without expectations.

## What Changes

- Without a scope, the report that several dialogs are there after a press is what it was before.
- "No dialog found" names the window that was looked at. A dialog that has moved to another window is reported as that.
- The tests replace only what reads a window and what presses a button. The scan, its scope and the comparison of the windows are the product's.

## Impact

- Affected specs: scoped-dialog-inspection, guarded-dialog-expectations
- Affected code:
  - Modified: Sources/SafariBrowser/Commands/DialogCommand.swift, Sources/SafariBrowser/SafariBridge.swift, Sources/SafariBrowser/Utilities/Errors.swift, Sources/SafariBrowser/Utilities/GlobalDialogProbe.swift, Tests/SafariBrowserTests/ScopedDialogCommandTests.swift, Tests/dialog-harness-test.py
