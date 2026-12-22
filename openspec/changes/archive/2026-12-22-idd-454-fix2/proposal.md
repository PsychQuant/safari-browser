## Why

The second review of #454 left small gaps: the check for a missing chunk counted the chunks, a missing field hid a missing chunk, and the message about missing data named a cause that was not known.

## What Changes

- Each chunk is checked, before the field is looked up.
- An upload whose buffer was not made stops at once.
- The message says what may have happened.

## Impact

- Affected specs: file-upload
- Affected code:
  - Modified: Sources/SafariBrowser/Commands/UploadCommand.swift, Tests/SafariBrowserTests/UploadBufferIsolationTests.swift, Tests/SafariBrowserTests/URLTextTests.swift
