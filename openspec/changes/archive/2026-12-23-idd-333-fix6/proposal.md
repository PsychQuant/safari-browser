## Why

The review of #333 found that the specification of the entry probe still says that the scanner walks every window whole, that the cost of a slow list of children is not named, and that only a slow role, not a slow subrole, is tested.

## What Changes

- The specification, the README and a comment name the window that could not be judged in time.
- A subrole that is not answered is tested.

## Impact

- Affected specs: blocking-dialog-probe, global-dialog-inspection
- Affected code:
  - Modified: Tests/SafariBrowserTests/DialogTreeScannerTests.swift, Sources/SafariBrowser/Utilities/DialogCandidate.swift, README.md
