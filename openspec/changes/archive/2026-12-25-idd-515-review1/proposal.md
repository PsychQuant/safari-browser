## Why

The first review of #515 found that the fifth item of the issue has no test, that the click of `upload` was still for window 1 instead of the page in front, that a sentence did not hold for `exec --mark-tab` in the daemon, and that two requirements about the mark contradicted each other.

## What Changes

- The click before the file dialog is for the same page as the look before it.
- The limit of the question, and a window whose id is known, are tested.
- The two requirements about the mark agree.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `document-targeting`: which page the file dialog is for, and what counts as one command
- `tab-ownership-marker`: when a title is not put back

## Impact

- Affected specs: document-targeting, tab-ownership-marker
- Affected code:
  - Modified: Sources/SafariBrowser/Commands/UploadCommand.swift, Sources/SafariBrowser/SafariBridge.swift, Tests/SafariBrowserTests/ZeroTabWindowGuardTests.swift
  - New: (none)
  - Removed: (none)
