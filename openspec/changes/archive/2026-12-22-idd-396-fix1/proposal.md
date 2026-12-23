## Why

The review of upload into a frame found that the text promised more than the code can do when the clean-up call fails too, that a field moved to another document was still given the file, and that the size warning followed a symbolic link without saying so.

## What Changes

- The field must still be the same element of the same document.
- What stays in the page when the clean-up fails, and what the 5 MB warning counts, are stated.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `file-upload`: the requirement for upload into a frame

## Impact

- Affected specs: file-upload
- Affected code:
  - New: (none)
  - Modified: Sources/SafariBrowser/Utilities/UploadFrame.swift, Sources/SafariBrowser/Commands/UploadCommand.swift, Tests/SafariBrowserTests/UploadFrameTests.swift, CHANGELOG.md
  - Removed: (none)
