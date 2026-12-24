## Why

The second review of #464 found that the changelog names only a tab that is loaded again as one that cannot be told apart, that the requirement leaves out one case in which the mark stays, and that no test holds the tenth of a second.

## What Changes

- The requirement names the case that no read is made.
- The tenth of a second is tested.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `navigation`: when the mark stays, and the tenth of a second

## Impact

- Affected specs: navigation
- Affected code:
  - Modified: Tests/SafariBrowserTests/OpenFromPDFTests.swift, CHANGELOG.md
  - New: (none)
  - Removed: (none)
