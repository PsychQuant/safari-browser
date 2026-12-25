## Why

The fourth review of #387 found two examples whose tests did not check all of them, an error that dropped a space from the name of a profile, and one message without a test.

## What Changes

- The error for a profile without a window keeps the spaces of the name that was given.
- Tests for the second dialog of a profile, for `dialog dismiss` without a scope as a command, and for a second dialog that opens before the press.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `scoped-dialog-inspection`: the name of a profile with a space, and a second dialog before the press

## Impact

- Affected specs: scoped-dialog-inspection
- Affected code:
  - Modified: Sources/SafariBrowser/Commands/DialogScope.swift, Tests/SafariBrowserTests/DialogScopeTests.swift, Tests/SafariBrowserTests/ScopedDialogCommandTests.swift
  - New: (none)
  - Removed: (none)
