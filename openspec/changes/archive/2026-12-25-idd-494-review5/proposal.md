## Why

The fifth review of #494 found two examples that were not tested to their end, four checks that were missing, and three small faults.

## What Changes

- `open --new-window` says when it could not put the window that was in front back.
- A command with `--profile` is not stopped because of a page behind it when the first window of the profile has no tab.
- The error for a missing permission of `screenshot` no longer says that `upload --native` works without it.
- The level "passively interfering" is defined so that it fits the commands that a flag allows more.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `non-interference`: a front window without an id, a profile without a tab, and the definition of a level
- `file-upload`: `--frame` asks for `--js`

## Impact

- Affected specs: non-interference, file-upload
- Affected code:
  - Modified: Sources/SafariBrowser/SafariBridge.swift, Sources/SafariBrowser/Utilities/BackgroundTabs.swift, Sources/SafariBrowser/Utilities/Errors.swift, channel/command-output.js, channel/channel.ts, Tests/SafariBrowserTests/ForegroundTests.swift, Tests/SafariBrowserTests/WindowPinCommandTests.swift
  - New: (none)
  - Removed: (none)
