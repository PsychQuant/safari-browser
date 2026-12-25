## Why

The second review of #518 found that `upload --native` spoke of a file dialog that may be open also when a step before the click had run out of time, and that the test did not run the steps of the command and did not see when the first error was dropped.

## What Changes

- Only the click on the file field and the script that drives the dialog say that a dialog may be open, each in its own words.
- The test runs the steps of the command, and compares the whole error.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `file-upload`: which steps speak of a dialog after a timeout
- `document-targeting`: which programs the process runner starts

## Impact

- Affected specs: file-upload, document-targeting
- Affected code:
  - Modified: Sources/SafariBrowser/Commands/UploadCommand.swift, Tests/SafariBrowserTests/UploadGuidanceTests.swift, CHANGELOG.md
  - New: (none)
  - Removed: (none)
