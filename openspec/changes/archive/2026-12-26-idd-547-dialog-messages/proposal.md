## Why

After a timeout, and just before a press, a command says what it knows about the dialogs of Safari. In four cases that was wrong or missing: a dialog that was closed before the press was reported as changed (#547), the file dialog that `upload --native` opened was called a JavaScript dialog (#548), a target window that Accessibility does not list was passed over in silence, and a page window could be named as one with a dialog (#553). The texts did not say when a dialog replaces the timeout as the error (#540).

## What Changes

- `dialog dismiss` says that the dialog is gone, with the scope when there is one. It does not say that a dialog in another window is the one that was read.
- After a timeout of the click of `upload --native` the error stays the timeout. A dialog that is seen gets a line, and the advice about the file dialog is always given.
- The look at all windows after a timeout counts a target window that is not listed as one that was not read, and does not name a page window whose toolbar it saw. `get source` with `--url-regex` does not look.
- The steps whose failure a command ignores are named (#474).

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `scoped-dialog-inspection`: a dialog that is gone before the press, and what is said when one or several are left
- `file-upload`: the error and the lines after a timeout of the click
- `blocking-dialog-probe`: a window that is not listed, two windows with one id, a page window that calls itself a dialog, a reader that stays busy
- `global-dialog-inspection`: the look after a timeout is an exception
- `background-tab-diagnostics`: the clean-up steps by name

## Impact

- Affected specs: scoped-dialog-inspection, file-upload, blocking-dialog-probe, global-dialog-inspection, background-tab-diagnostics
- Affected code:
  - Modified: Sources/SafariBrowser/Commands/DialogCommand.swift, Sources/SafariBrowser/Commands/UploadCommand.swift, Sources/SafariBrowser/SafariBridge.swift, Sources/SafariBrowser/Utilities/BlockingDialogGate.swift, Sources/SafariBrowser/Utilities/DialogTreeScanner.swift, Sources/SafariBrowser/Utilities/Errors.swift, Sources/SafariBrowser/Utilities/WindowDialogObservation.swift, README.md, CHANGELOG.md
  - New: (none)
  - Removed: (none)
