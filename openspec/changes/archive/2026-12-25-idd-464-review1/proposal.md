## Why

The first review of #464 found that no test held the time that the page is compared with, that the note says more than is known when a page does not tell its time, and that the README and two entries of the changelog promised more or less than the command does.

## What Changes

- The note says that the page is not known to have loaded after the navigation.
- The specification names every case in which the mark stays.
- Tests hold the unit, the size and the moment of the time.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `navigation`: the wording of the note, when the mark stays, and the time that counts

## Impact

- Affected specs: navigation
- Affected code:
  - Modified: Sources/SafariBrowser/SafariBridge.swift, Tests/SafariBrowserTests/OpenFromPDFTests.swift, README.md, CHANGELOG.md
  - New: (none)
  - Removed: (none)
