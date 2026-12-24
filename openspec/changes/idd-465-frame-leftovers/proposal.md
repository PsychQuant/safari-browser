## Why

`upload --js --frame` had a few leftovers from its review (#465).

## What Changes

- The note about a file above 5 MB is about the file that is read, and is written once.
- An `input` that is not an HTML element is refused as not a file field.
- A line break in a name and the characters `\u{a}` are written differently.
- The file is closed explicitly when it was read.

## Impact

- Affected specs: file-upload
- Affected code:
  - Modified: Sources/SafariBrowser/Commands/UploadCommand.swift, Sources/SafariBrowser/Utilities/UploadFrame.swift, Tests/SafariBrowserTests/UploadFrameTests.swift, CHANGELOG.md
