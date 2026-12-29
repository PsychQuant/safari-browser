## Why

`dialog list` threw away a dialog that it had seen when anything else could not be read, and its error did not say which window that was (#359, #386). A panel that macOS draws, like the one that saves a file, was reported as an incomplete inspection or as a dialog without text, with the advice to name a button that nobody can see (#358). The panel that prints exposes no buttons, but names the one that cancels it, and there was no way to press that one (#339).

## What Changes

- After an incomplete inspection `dialog list` looks once more, with a share of the time for each window, prints what was seen with the note that it is incomplete, and still ends with an error. The error of both commands names the windows that could not be read whole.
- A sheet in which nothing can be read is said to be possibly the panel that saves a file, which the person has to answer.
- `dialog dismiss --cancel` presses the button that the dialog itself names as cancelling it, and no other. There is still no way to press the default button, and nothing is pressed after an incomplete inspection.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `global-dialog-inspection`: what an incomplete listing says, a panel that cannot be read, and the button that cancels
- `scoped-dialog-inspection`: an incomplete listing names windows

## Impact

- Affected specs: global-dialog-inspection, scoped-dialog-inspection
- Affected code:
  - Modified: Sources/SafariBrowser/Commands/DialogCommand.swift, Sources/SafariBrowser/Commands/DialogScope.swift, Sources/SafariBrowser/Exec/StepDialog.swift, Sources/SafariBrowser/SafariBridge.swift, Sources/SafariBrowser/Utilities/BoundedDialogProbe.swift, Sources/SafariBrowser/Utilities/DialogTreeScanner.swift, Sources/SafariBrowser/Utilities/Errors.swift, Sources/SafariBrowser/Utilities/GlobalDialogProbe.swift, Sources/SafariBrowser/Utilities/WindowDialogObservation.swift
  - New: (none)
  - Removed: (none)
