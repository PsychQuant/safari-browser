## Why

The second review of #387 and #398 found that the refusal of a blank `--profile` stands in no requirement, that two sentences about the report after a press contradict each other when no scope is given, and that three tests are too wide.

## What Changes

- One requirement says which options are refused before Safari is asked.
- The report after a press names the window when a scope was selected.
- The tests compare the window that is named and the options that are advised.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `scoped-dialog-inspection`: the options that are refused, and when the report after a press names a window

## Impact

- Affected specs: scoped-dialog-inspection
- Affected code:
  - Modified: Tests/SafariBrowserTests/DialogScopeTests.swift, Tests/SafariBrowserTests/OpenNewTabWindowTests.swift, CHANGELOG.md
  - New: (none)
  - Removed: (none)
