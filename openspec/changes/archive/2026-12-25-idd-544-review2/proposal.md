## Why

The second review of #544, #550, #551, #552, #558 and #560 found a test that did not hold that 5 MB brings no warning, a scenario about a marked title that promised more than happens, an example under a scenario that excludes it, and placeholders in the suggested `upload` command that a shell reads as redirections.

## What Changes

- The suggested command has the words `PATTERN`, `SELECTOR` and `FILE` where something has to be filled in.
- A marked title is put back after the client left when the daemon runs the script itself, and the tab is found; the scenario, its example and the test say so.
- `upload --native --profile` has a scenario of its own.
- The test with files of 5, 6 and 11 MB holds that the first one brings no warning.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `file-upload`: the words that have to be filled in
- `persistent-daemon`: when a marked title is put back after the client left
- `document-targeting`: a scenario for the file dialog with a profile

## Impact

- Affected specs: file-upload, persistent-daemon, document-targeting
- Affected code:
  - Modified: Sources/SafariBrowser/Commands/UploadCommand.swift, Tests/SafariBrowserTests/UploadFrameTests.swift, Tests/SafariBrowserTests/MarkedTabNavigatesTests.swift, Tests/SafariBrowserTests/ForegroundTests.swift, CHANGELOG.md
  - New: (none)
  - Removed: (none)
