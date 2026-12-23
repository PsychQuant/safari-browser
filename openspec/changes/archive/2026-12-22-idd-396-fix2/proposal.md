## Why

The review found that a scenario promised more than the requirement about what stays in the page, that the size error sent people to `--native`, which cannot reach a frame, and that names with control characters went to the terminal as they were.

## What Changes

- The scenario and the requirement say the same about what is left in the page, and when the size is checked.
- The size error with `--frame` names choosing by hand; the success line writes control characters out.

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
