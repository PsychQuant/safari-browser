## Why

The review of #387 after its second fixes found that a test did not compare the text of the dialog that is left after a press, that a name of a profile with a control character above U+007F was not refused, and that the merge of main had doubled an entry of the changelog.

## What Changes

- The test compares the whole last line, with another text than the dialog that was pressed.
- Every control character is refused.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `scoped-dialog-inspection`: which characters a name of a profile cannot have, and the text of the dialog that is left

## Impact

- Affected specs: scoped-dialog-inspection
- Affected code:
  - Modified: Sources/SafariBrowser/Commands/DialogScope.swift, Tests/SafariBrowserTests/DialogScopeTests.swift, CHANGELOG.md
  - New: (none)
  - Removed: (none)
