## Why

The third review of #544, #550, #551, #552, #558 and #560 found, for the third time, a scenario about a marked title that left out one of the conditions under which it is put back, a sentence of `exec --help` that promised too much, and no test that a file dialog is used outside of a test (#567).

## What Changes

- The two scenarios about a marked title no longer repeat the conditions. They name the two requirements that have them.
- `exec --help` says for which steps the array has an entry.
- The specification and the changelog name the shells for which the suggested `upload` command is quoted, and what stands there for a name that cannot be shown.
- A test holds that nothing takes the place of the file dialog outside of a test.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `tab-ownership-marker`: the scenario about a failed operation names the requirements that say when a title is put back
- `persistent-daemon`: the same, for a client that left
- `file-upload`: the shells that the suggested command is quoted for

## Impact

- Affected specs: tab-ownership-marker, persistent-daemon, file-upload
- Affected code:
  - Modified: Sources/SafariBrowser/Commands/ExecCommand.swift, Sources/SafariBrowser/SafariBridge.swift, Tests/SafariBrowserTests/FileDialogDiagnosticsTests.swift, CHANGELOG.md
  - New: (none)
  - Removed: (none)
