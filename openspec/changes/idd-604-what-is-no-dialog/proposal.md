# Proposal: idd-604-what-is-no-dialog

## Why

With Caps Lock on and the cursor in the address field, `dialog list` reported a dialog without a text and without a button, and `dialog dismiss` found two when there was a real one (#604). It was the Caps Lock indicator of macOS. And a window in another Space, or a desktop window behind one in full screen, could not be read, and nothing said why (#568).

## What Changes

- The indicator is not taken for a dialog.
- The error of an incomplete inspection, the note with "no blocking dialog found" and the warning after a timeout say that a window in a Space that is not shown is not looked at. README no longer recommends `dialog list` for such a window.

## Non-Goals

- No other window of macOS is left out: none was measured.
- No Space is changed to read a window.

## Impact

- Affected specs: `global-dialog-inspection`
- Affected code:
  - Modified: Sources/SafariBrowser/Utilities/DialogTreeScanner.swift, Sources/SafariBrowser/Utilities/BlockingDialogGate.swift, Sources/SafariBrowser/Utilities/Errors.swift, Sources/SafariBrowser/Utilities/DialogCandidate.swift, Sources/SafariBrowser/Commands/DialogCommand.swift, README.md, Tests/SafariBrowserTests/DialogTreeScannerTests.swift, Tests/SafariBrowserTests/DialogHintWithoutAccessibilityTests.swift, Tests/SafariBrowserTests/ScopedDialogCommandTests.swift, CHANGELOG.md

Refs #604, #568
