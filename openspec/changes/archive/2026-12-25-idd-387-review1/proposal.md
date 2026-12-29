## Why

The first review of #387 and #398 found that a profile without a window was explained with advice about `--url`, which the commands do not have, that a locked screen could read as a missing window, and that two examples of the specification were not run whole or were wrong for `dismiss`.

## What Changes

- A scope that selects no window has an error of its own.
- `--window` and `--profile` report a locked session first.
- After a press the window that still has a dialog is named.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `scoped-dialog-inspection`: the errors of a scope, a locked session, and the report after a press

## Impact

- Affected specs: scoped-dialog-inspection
- Affected code:
  - Modified: Sources/SafariBrowser/Commands/DialogScope.swift, Sources/SafariBrowser/Commands/DialogCommand.swift, Sources/SafariBrowser/Utilities/Errors.swift, Tests/SafariBrowserTests/DialogScopeTests.swift, README.md, CHANGELOG.md
  - New: (none)
  - Removed: (none)
