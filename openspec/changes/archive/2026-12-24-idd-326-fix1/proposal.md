## Why

The first version of `--window-id` also changed what `dialog list` and `dialog dismiss` print without it: a listing of all windows suggested a dismissal confined to one window, which drops the check that no other window has a dialog. Warnings about a window with a known id still sent the reader to a scan of all windows, the one that fails in the reported case.

## What Changes

- Without a scope, listing and dismissal print what they printed before.
- An error about several dialogs names the scope.
- Warnings about a known window give the listing command for that window.
- The Safari tests for dialogs tell a missing permission from an incomplete scan, and accept the note on standard error.

## Impact

- Affected specs: scoped-dialog-inspection
- Affected code:
  - Modified: Sources/SafariBrowser/Commands/DialogCommand.swift, Sources/SafariBrowser/SafariBridge.swift, Sources/SafariBrowser/Utilities/BlockingDialogGate.swift, Sources/SafariBrowser/Utilities/Errors.swift, Sources/SafariBrowser/Utilities/GUISession.swift, Sources/SafariBrowser/Utilities/GlobalDialogProbe.swift, Tests/SafariBrowserTests/ScopedDialogCommandTests.swift, Tests/SafariBrowserTests/ScopedDialogInspectionTests.swift, Tests/SafariBrowserTests/GUISessionTests.swift, Tests/dialog-harness-test.py, Tests/e2e-dialog.sh, Tests/e2e-dialog-windows.py
  - Removed: Tests/portable-dialog-tests.py
