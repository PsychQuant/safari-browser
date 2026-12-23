## Why

The review of #396 found that a page whose own constructors change the field, or whose transfer object holds another file, could leave the field changed before the command failed, and that two behaviours were not written down.

## What Changes

- The transfer object is checked, and the field looked up again, before anything is assigned.
- The file is read to its end or to the limit, also when it comes in pieces.
- The warning above 5 MB and the control characters in errors are specified.

## Impact

- Affected specs: file-upload
- Affected code:
  - Modified: Sources/SafariBrowser/Utilities/UploadFrame.swift, Sources/SafariBrowser/Commands/UploadCommand.swift, Tests/SafariBrowserTests/UploadFrameTests.swift
