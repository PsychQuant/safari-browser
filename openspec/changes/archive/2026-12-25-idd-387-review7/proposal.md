## Why

The seventh review of #387 found that the report after a press leaves out the scope when the windows cannot be looked at again, and that two cases with a profile have no test.

## What Changes

- The report after a press names the scope also when the windows cannot be looked at again.
- Tests for each report about a profile with its standard error, and for a dialog that moved to another window of the profile before the press.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `scoped-dialog-inspection`: the scope in each report after a press, and a dialog that moved within a profile

## Impact

- Affected specs: scoped-dialog-inspection
- Affected code:
  - Modified: Sources/SafariBrowser/Commands/DialogCommand.swift, Tests/SafariBrowserTests/ScopedDialogCommandTests.swift, Tests/SafariBrowserTests/DialogScopeTests.swift
  - New: (none)
  - Removed: (none)
