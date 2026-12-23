## Why

The review of #333 found that the specification did not say what happens below a toolbar when the window stays a candidate, that the buttons of a tab bar found late could be in that candidate, and that some of the rules had no test.

## What Changes

- A tab bar that is found after the window was judged is left out of the candidate, as a toolbar is.
- The specification says that the toolbar of a window that stays a candidate is not walked, and that a slow dialog window can be reported as incomplete.

## Impact

- Affected specs: global-dialog-inspection, blocking-dialog-probe
- Affected code:
  - Modified: Sources/SafariBrowser/Utilities/DialogTreeScanner.swift, Tests/SafariBrowserTests/DialogTreeScannerTests.swift, README.md
