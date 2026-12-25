## Why

The fifth review of #489 found that a part of the line was not tested when it names several windows, that one of the two ways of `open` had no test, and that an older requirement contradicted the look.

## What Changes

- A dialog that two windows list counts once, and the look is then not complete.
- Tests for the line with several windows and for `open` to a tab that is named by its address.
- The older requirement names the look after a timeout as its one exception.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `blocking-dialog-probe`: a dialog that two windows list, and `open` by address
- `global-dialog-inspection`: the look after a timeout waits for the reader, and reads a window twice

## Impact

- Affected specs: blocking-dialog-probe, global-dialog-inspection
- Affected code:
  - Modified: Sources/SafariBrowser/Utilities/DialogTreeScanner.swift, Tests/SafariBrowserTests/DialogHintWithoutAccessibilityTests.swift
  - New: (none)
  - Removed: (none)
