## Why

The sixth review of #496 found that the merge of main had doubled two entries of the changelog, one of them with what this change corrects, that a specification still named only two exceptions from the check of the address, and that a question for an error message was marked as owed to the page.

## What Changes

- The two old entries are gone.
- The removal of the buffer of an upload is the third exception.
- What is asked for the message is not marked.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `document-targeting`: the third exception from the check of the address
- `persistent-daemon`: when the scroll position is put back
- `file-upload`: `--profile` alone, and an upload that failed because nothing is in front

## Impact

- Affected specs: document-targeting, persistent-daemon, file-upload
- Affected code:
  - Modified: Sources/SafariBrowser/SafariBridge.swift, Tests/SafariBrowserTests/UploadBufferIsolationTests.swift, CHANGELOG.md
  - New: (none)
  - Removed: (none)
