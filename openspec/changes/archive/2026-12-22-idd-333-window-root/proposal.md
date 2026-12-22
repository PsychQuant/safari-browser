## Why

Safari can give a web page window the subrole `AXDialog` (seen once, #326). `dialog list`, `dialog dismiss`, `is dialog` and `documents` then report the window itself as a dialog, with the buttons of its toolbar.

## What Changes

- A window that reports a dialog subrole is not a dialog when one of its direct children is a toolbar or a tab bar. What is inside it is still inspected.
- When its children cannot be read, the answer is incomplete, as before.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `global-dialog-inspection`: when a window root is a dialog
- `blocking-dialog-probe`: what it says about the scanner

## Impact

- Affected specs: global-dialog-inspection, blocking-dialog-probe
- Affected code:
  - New: (none)
  - Modified: Sources/SafariBrowser/Utilities/DialogTreeScanner.swift, Sources/SafariBrowser/Utilities/DialogCandidate.swift, Tests/SafariBrowserTests/DialogTreeScannerTests.swift, CHANGELOG.md
  - Removed: (none)
