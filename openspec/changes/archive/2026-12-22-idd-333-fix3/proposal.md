## Why

The review of #333 found that a toolbar was still taken for a dialog under a window that reports no dialog subrole, and that a node which two windows list was read once for each of them.

## What Changes

- A toolbar directly under a window is never itself a dialog.
- What was read of a node is kept for the whole scan.

## Impact

- Affected specs: global-dialog-inspection, blocking-dialog-probe
- Affected code:
  - Modified: Sources/SafariBrowser/Utilities/DialogTreeScanner.swift, Tests/SafariBrowserTests/DialogTreeScannerTests.swift
