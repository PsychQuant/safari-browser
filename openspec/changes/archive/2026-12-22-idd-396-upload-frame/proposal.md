## Why

`upload --js` looks for the file input only in the page itself. A picker that keeps its input in an iframe of the same origin, such as the one of a Google Forms file question, can be used only through the native file dialog, which takes the keyboard and the clipboard.

## What Changes

- `upload --js --frame <css>` looks the file input up inside one frame of the page.
- What cannot be used is named before the file is sent. Several matches are an error, not a guess.
- Without `--frame` nothing changes.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `file-upload`: a file field inside a frame of the page

## Impact

- Affected specs: file-upload
- Affected code:
  - New: Sources/SafariBrowser/Utilities/UploadFrame.swift, Tests/SafariBrowserTests/UploadFrameTests.swift
  - Modified: Sources/SafariBrowser/Commands/UploadCommand.swift, Tests/SafariBrowserTests/FakePage.swift, Tests/SafariBrowserTests/TabPDFWebKitTests.swift, Makefile, README.md, CHANGELOG.md, CLAUDE.md
  - Removed: (none)
