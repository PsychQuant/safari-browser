## Why

The fifth review of #387 found two gaps in the tests, and an error that named two commands without the profile that was given.

## What Changes

- The stand-in for Safari in the tests answers the small query of one window as Safari does, with a window of any profile. `--window N --profile P` is now tested in that state.
- The test for a second dialog before the press looks for the text of both dialogs.
- The error of an incomplete inspection says to keep `--profile` in the commands it names.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `scoped-dialog-inspection`: the error of an incomplete inspection keeps the profile

## Impact

- Affected specs: scoped-dialog-inspection
- Affected code:
  - Modified: Sources/SafariBrowser/Utilities/Errors.swift, Tests/SafariBrowserTests/DialogScopeTests.swift
  - New: (none)
  - Removed: (none)
