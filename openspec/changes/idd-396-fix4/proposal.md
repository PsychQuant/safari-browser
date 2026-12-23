## Why

The review of #396 found that `upload --js` had begun to take a pipe, a device or a process substitution, which it refused before, and could wait for ever for a pipe that nobody writes to; that `--frame` asked a page for its removal after a timeout, against the requirement for `--js`; and that the requirement did not say what takes the place of the URL check with `--frame`.

## What Changes

- `upload --js` sends only a regular file that can be read, and says what else it was given.
- `--frame` does not ask the page again after a timeout.
- With `--frame`, a missing chunk is reported before a missing field, and the error for data that is gone names what may have happened.
- The requirement says that the field and its document take the place of the URL check.

## Impact

- Affected specs: file-upload
- Affected code:
  - Modified: Sources/SafariBrowser/Utilities/UploadFrame.swift, Sources/SafariBrowser/Commands/UploadCommand.swift, Tests/SafariBrowserTests/UploadFrameTests.swift, CLAUDE.md, CHANGELOG.md
