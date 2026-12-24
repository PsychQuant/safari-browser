## Why

The first review of #518 found that the advice about a file dialog that is still open came only because the script in the error had the words it looks for, so it was lost with the script. The new requirement also spoke of every program, and against one of `save-image`.

## What Changes

- When the script of the file dialog runs out of time, stderr says that the dialog may still be open and what to do.
- The requirement about the error is about the process runner of the bridge.
- The texts that said a timeout message holds the script are corrected.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `file-upload`: what is said when the time runs out in the file dialog
- `document-targeting`: which programs the requirement is about
- `save-pdf`: where a script can be seen

## Impact

- Affected specs: file-upload, document-targeting, save-pdf
- Affected code:
  - Modified: Sources/SafariBrowser/Commands/UploadCommand.swift, Sources/SafariBrowser/SafariBridge.swift, Tests/SafariBrowserTests/UploadGuidanceTests.swift, Tests/SafariBrowserTests/SafariBridgeTimeoutTests.swift, Tests/SafariBrowserTests/TabPDFReaderTests.swift, CLAUDE.md, CHANGELOG.md
  - New: (none)
  - Removed: (none)
