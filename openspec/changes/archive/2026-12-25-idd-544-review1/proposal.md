## Why

The first review of #544, #550, #551, #552, #558 and #560 found that a `'` with a combining accent behind it ended the quotes of the suggested `upload` command, that a file whose name begins with `-` was taken for an option there, that the size of a real file was in no test, and that three sentences of the specification said more than the program does.

## What Changes

- The quotes for the shell compare characters one scalar at a time. `upload` and `self-update` use the same function.
- The suggested command has `--` before the selector and the file.
- Files of 5, 6 and 11 MB go through `upload` in a test.
- The specification says where the title of a marked tab is looked for, and which forms of `snapshot` print a value.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `file-upload`: the suggested command, and the files that cannot be read
- `tab-ownership-marker`: a marked tab that was moved to another window
- `persistent-daemon`: a tab that moved within its window
- `snapshot`: which forms print a value

## Impact

- Affected specs: file-upload, tab-ownership-marker, persistent-daemon, snapshot
- Affected code:
  - Modified: Sources/SafariBrowser/SafariBridge.swift, Sources/SafariBrowser/Commands/UploadCommand.swift, Sources/SafariBrowser/Commands/SelfUpdateCommand.swift, Tests/SafariBrowserTests/UploadFrameTests.swift, Tests/SafariBrowserTests/SelfUpdateRound1Tests.swift, Tests/SafariBrowserTests/OpenNewTabWindowTests.swift, CHANGELOG.md
  - New: (none)
  - Removed: (none)
