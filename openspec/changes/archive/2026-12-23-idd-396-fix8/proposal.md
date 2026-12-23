## Why

The specification says that a file that cannot be read is refused with exit status 1. One above 10 MB is refused for its size before it is opened, as it always was.

## What Changes

- The sentence names that case.
- The advice about a file above 10 MB prints the selector and the path as they were given, as before this pull request.
- A test holds that the line after an upload is one line whatever the file is called.

## Impact

- Affected specs: file-upload
- Affected code:
  - Modified: Sources/SafariBrowser/Commands/UploadCommand.swift, Tests/SafariBrowserTests/UploadFrameTests.swift, openspec/specs/save-image/spec.md
