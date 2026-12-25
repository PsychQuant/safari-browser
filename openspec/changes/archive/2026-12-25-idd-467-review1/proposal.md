## Why

The first review of #467 found that `get count` with a selector that is not one lost the warning, that a tab without an address was no longer named by `wait --for-url` without a daemon, that the specification did not say what happens when the clock is put back and said too much about the 8 seconds, and that no test held the address in the scripts that the commands really send.

## What Changes

- `get count` leaves its mark also when the read throws.
- `wait --for-url` takes a tab without an address for one, with and without a daemon.
- `documents` stops asking after 5 seconds instead of 6, and does not name a state for a tab without an address.
- Tests run the whole scripts.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `page-visibility`: the clock, the 8 seconds, a read that throws, tabs without an address, and the time of the last window

## Impact

- Affected specs: page-visibility
- Affected code:
  - Modified: Sources/SafariBrowser/Commands/GetCommand.swift, Sources/SafariBrowser/Commands/WaitCommand.swift, Sources/SafariBrowser/Utilities/PageVisibility.swift, Tests/SafariBrowserTests/PageVisibilityTests.swift, README.md, CHANGELOG.md, CLAUDE.md
  - New: (none)
  - Removed: (none)
