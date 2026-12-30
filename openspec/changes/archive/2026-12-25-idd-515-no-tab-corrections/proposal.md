## Why

The second review of #484 left small corrections (#515). `upload --native` could list the tabs of all windows when the question for the number of tabs had no answer, and `click --mark-tab` asked Safari twice for a tab that is gone.

## What Changes

- Both follow the requirement now.
- The requirement says what the error is with `--profile`.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `document-targeting`: the state without a tab in front, for a marked tab, a named target and the file dialog

## Impact

- Affected specs: document-targeting
- Affected code:
  - Modified: Sources/SafariBrowser/SafariBridge.swift, Sources/SafariBrowser/Commands/UploadCommand.swift, Tests/SafariBrowserTests/ZeroTabWindowGuardTests.swift
  - New: (none)
  - Removed: (none)
