## Why

The second review of #496 found that the requirement promised more than the program does. The removal of a failed upload goes to the tab of the upload only when the target names a tab; for a window, or without a target, it goes to the current tab, as the upload itself does, and without a target the front window is read first.

## What Changes

- The requirement and the changelog say where the removal goes for each kind of target. The program does not change.
- The tests check the exact scripts and the tab they go to, also with `--frame`.

## Impact

- Affected specs: file-upload
- Affected code:
  - Modified: Tests/SafariBrowserTests/UploadBufferIsolationTests.swift, Tests/SafariBrowserTests/UploadFrameTests.swift, CHANGELOG.md
