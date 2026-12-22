## Why

`upload --js` collected the file in one fixed global of the page. Two uploads on one page at the same time emptied, mixed or removed each other's chunks (#454).

## What Changes

- Each upload has a buffer of its own in the page, a slot like those of large results.
- An upload whose file did not reach the page whole fails and leaves the field alone.
- A buffer that a killed upload left behind is reclaimed like any other slot.

## Impact

- Affected specs: file-upload
- Affected code:
  - Modified: Sources/SafariBrowser/Commands/UploadCommand.swift, Tests/SafariBrowserTests/CommandParsingTests.swift, Tests/SafariBrowserTests/FakePage.swift, CHANGELOG.md
  - New: Tests/SafariBrowserTests/UploadBufferIsolationTests.swift
