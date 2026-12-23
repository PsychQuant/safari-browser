## Why

The review of #454 found that a chunk that ran twice could hide one that was lost, and that the specification promised more about the removal of the buffer than the code can do.

## What Changes

- Each chunk goes to its own place, so a file with a missing chunk is always refused.
- When the buffer is gone at the last step, the message says so.
- The specification says when the buffer can stay in the page.

## Impact

- Affected specs: file-upload
- Affected code:
  - Modified: Sources/SafariBrowser/Commands/UploadCommand.swift, Tests/SafariBrowserTests/UploadBufferIsolationTests.swift, Tests/SafariBrowserTests/CommandParsingTests.swift
