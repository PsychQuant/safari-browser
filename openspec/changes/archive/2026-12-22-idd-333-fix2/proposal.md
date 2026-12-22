## Why

The next review of #333 found the same kind of gap in four more places: a second read of a node could differ from the one the window was judged by. Judging could also use up the time in which a sheet would have been found.

## What Changes

- Role, subrole and list of children are read once for each node.
- Judging a window takes half of the remaining time at most.
- No toolbar of a browser window is a dialog, whichever child made it a browser window.

## Impact

- Affected specs: global-dialog-inspection
- Affected code:
  - Modified: Sources/SafariBrowser/Utilities/DialogTreeScanner.swift, Tests/SafariBrowserTests/DialogTreeScannerTests.swift
