## Why

The first review of #489 found three ways in which a dialog in another window was not named: through a daemon, beside a window that does not answer, and while an earlier check still held the reader of the windows. A dialog in the target's own window was explained as one of another window.

## What Changes

- A timeout of the daemon has the line as well.
- Each window has its share of the time of the look, and a check that still runs is waited for.
- The line holds for a dialog in the own window too, and says "may be" when not every window could be read.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `blocking-dialog-probe`: when and how all windows are looked at, and what the line says

## Impact

- Affected specs: blocking-dialog-probe
- Affected code:
  - Modified: Sources/SafariBrowser/SafariBridge.swift, Sources/SafariBrowser/Utilities/BlockingDialogGate.swift, Sources/SafariBrowser/Utilities/WindowDialogObservation.swift, Sources/SafariBrowser/Utilities/GlobalDialogProbe.swift, Sources/SafariBrowser/Utilities/DialogTreeScanner.swift, Tests/SafariBrowserTests/DialogHintWithoutAccessibilityTests.swift, README.md, CHANGELOG.md
  - New: (none)
  - Removed: (none)
