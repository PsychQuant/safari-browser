## Why

The second review of #467 found that no test holds that the time and the address are noted before the page is read, and that the test of a window that does not answer let it answer.

## What Changes

- Each script notes the time and the address before the read, which is now tested.
- The question behind a number does not read the address of the page.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `page-visibility`: what the scripts note first, and the question behind a number

## Impact

- Affected specs: page-visibility
- Affected code:
  - Modified: Sources/SafariBrowser/SafariBridge.swift, Sources/SafariBrowser/Utilities/PageVisibility.swift, Tests/SafariBrowserTests/PageVisibilityTests.swift, README.md, CHANGELOG.md
  - New: (none)
  - Removed: (none)
