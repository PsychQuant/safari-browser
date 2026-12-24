## Why

The third review of #496 found one script too many among what a daemon runs for a client that is gone. When the tab of a failed upload has closed, the removal finds nothing, and the windows are listed for the error message. That listing was marked as owed to the page as well.

## What Changes

- What is asked for an error message is never marked as owed to the page, for each of the four clean-ups.
- The requirement says which targets are not looked up again even when no script has answered.
- The changelog says that the removal of an upload without a target goes to the current tab.

## Impact

- Affected specs: file-upload
- Affected code:
  - Modified: Sources/SafariBrowser/SafariBridge.swift, Tests/SafariBrowserTests/UploadBufferIsolationTests.swift, CHANGELOG.md
