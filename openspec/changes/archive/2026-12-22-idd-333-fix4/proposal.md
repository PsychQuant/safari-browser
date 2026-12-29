## Why

The review of #333 found that a toolbar whose subrole could not be read was not walked, although the subrole decides nothing there.

## What Changes

- The subrole of a window's own toolbar is not asked for.
- The spec says which windows the rule is about: the listed ones.

## Impact

- Affected specs: global-dialog-inspection
- Affected code:
  - Modified: Sources/SafariBrowser/Utilities/DialogTreeScanner.swift, Tests/SafariBrowserTests/DialogTreeScannerTests.swift
