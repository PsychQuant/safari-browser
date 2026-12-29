## Why

The review of #333 found that a second read of a window's children could differ from the read the window was judged by, so that controls of a toolbar could still get into a dialog.

## What Changes

- What was read to judge a window is used for the walk and not read again.
- A child that could not be read adds nothing to the candidate.
- The toolbar of a browser window is never a dialog itself.

## Impact

- Affected specs: global-dialog-inspection
- Affected code:
  - Modified: Sources/SafariBrowser/Utilities/DialogTreeScanner.swift, Tests/SafariBrowserTests/DialogTreeScannerTests.swift
