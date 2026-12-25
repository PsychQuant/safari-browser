## Why

Six small issues that the reviews of other pull requests left. Two of them are about behaviour: `exec` ends with 0 although a step failed, which the specification forbids (#558), and `snapshot` prints what a password field holds (#560). A command that an error suggests changes its meaning with the name of the file (#552). Tests could reach the real file dialog of whoever runs them (#544), and a test of `open` depended on the Space that the person was in (#550). Four sentences of the specification say less or more than the program does (#544, #551, #552).

## What Changes

- **BREAKING**: `exec` ends with exit code 1 when an entry of the result array has the status `error`, on both paths. The array on stdout is as before. The requirement said so already.
- `snapshot` writes `value=(hidden)` for a password field that is filled in.
- The error of a file above 10 MB suggests a command with the selector and the file in single quotes.
- In a test no script of a file dialog runs unless the test says so, and a test says itself which Space is the current one.
- The sentences about the title of a marked tab, about the page in front and about the warning above 5 MB name their conditions.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `snapshot`: what a password field holds is not printed
- `file-upload`: the command that an error suggests can be copied, and when the warning above 5 MB is written
- `document-targeting`: the fourth exception from the check of the address, and the condition "without `--profile`" of the page in front
- `persistent-daemon`: how a title is put back for a client that is gone
- `tab-ownership-marker`: when the marker is not removed

## Impact

- Affected specs: snapshot, file-upload, document-targeting, persistent-daemon, tab-ownership-marker
- Affected code:
  - Modified: Sources/SafariBrowser/Commands/ExecCommand.swift, Sources/SafariBrowser/Exec/StepResult.swift, Sources/SafariBrowser/Commands/SnapshotCommand.swift, Sources/SafariBrowser/Commands/UploadCommand.swift, Sources/SafariBrowser/SafariBridge.swift, Tests/e2e-dialog.sh, README.md
  - New: Tests/SafariBrowserTests/SnapshotPasswordTests.swift
  - Removed: (none)
