## Why

The first review of #465 found that the new way to write a name also reaches the errors for a file that `--js` does not send, with and without `--frame`, while the specification and the changelog had it for `--frame` only.

## What Changes

- The specification says how a path is written in these errors.
- Tests hold it, the note without `--js`, and that the note comes before the first script.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `file-upload`: how the path is written in the error for a file that is not sent

## Impact

- Affected specs: file-upload
- Affected code:
  - Modified: Tests/SafariBrowserTests/UploadFrameTests.swift, CHANGELOG.md
  - New: (none)
  - Removed: (none)
