## Why

The second review of #489 found that a timeout of the daemon prints the dialog of the target window without a requirement for it, that the navigation of `open` was left out although it runs JavaScript, and that equal shares of the time hide a dialog that could be read when many windows are open.

## What Changes

- The windows that were not read whole in their share are looked at once more with the time that is left.
- A timeout of `open` names the window with a dialog too.
- The requirement says what is printed for a dialog in the target window after a timeout of the daemon.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `blocking-dialog-probe`: the second look, the navigation of open, and a dialog in the own window

## Impact

- Affected specs: blocking-dialog-probe
- Affected code:
  - Modified: Sources/SafariBrowser/Utilities/DialogTreeScanner.swift, Sources/SafariBrowser/SafariBridge.swift, Tests/SafariBrowserTests/DialogHintWithoutAccessibilityTests.swift, README.md, CHANGELOG.md
  - New: (none)
  - Removed: (none)
