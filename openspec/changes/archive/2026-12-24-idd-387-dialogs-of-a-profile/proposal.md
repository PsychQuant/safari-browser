## Why

`dialog list` and `dialog dismiss` could look at every window or at one window id (#387, #398). With several profiles open, a caller that stays in one of them had no way to say so: a dialog in a window of another profile stopped the command, and the error printed its text.

## What Changes

- Both commands take `--profile` and `--window`. They are turned into window ids once, and every scan is confined to these.
- A profile or a window that is not there is an error, not "no dialog".
- Several dialogs are quoted only when a scope was given.
- Two other messages that point at `dialog list` give the id of their window.

There is no `--url`: Safari exposes the dialog of the tab that a window shows, so it could name one tab and find the dialog of another.

## Impact

- Affected specs: scoped-dialog-inspection
- Affected code: Sources/SafariBrowser/Commands/DialogScope.swift, Sources/SafariBrowser/Commands/DialogCommand.swift, Sources/SafariBrowser/Utilities/DialogTreeScanner.swift, Sources/SafariBrowser/Utilities/GlobalDialogProbe.swift, Sources/SafariBrowser/Utilities/Errors.swift, Sources/SafariBrowser/Utilities/BackgroundTabDiagnostics.swift, Sources/SafariBrowser/Utilities/NavigationUnderDialog.swift
