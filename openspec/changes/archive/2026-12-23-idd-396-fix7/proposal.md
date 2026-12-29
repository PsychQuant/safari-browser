## Why

Since `--js` counts the size of the file behind a symbolic link, the name of a big file with a `/` after it is answered with the 10 MB limit instead of `File not found`.

## What Changes

- The size is taken from the path as it is given.
- An upload into a frame of which a chunk is missing says so in the words of an upload without `--frame`.
- The specification of `save-image` says which timeout is meant: one of a step that the page did not answer. A fetch that takes too long is not one.
- A test holds that every script of an upload into a frame goes to the tab that was named.

## Impact

- Affected specs: file-upload, save-image
- Affected code:
  - Modified: Sources/SafariBrowser/Commands/UploadCommand.swift, Sources/SafariBrowser/Utilities/UploadFrame.swift, Tests/SafariBrowserTests/UploadFrameTests.swift, CHANGELOG.md
