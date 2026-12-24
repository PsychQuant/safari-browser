## Why

Without a window id, `--window N` is counted afresh at each poll, as before. The specification said "that window", and the error for a refused target advised `--window N` without saying that another window can have the number later.

## What Changes

- The specification and the error say that `--window N` is counted afresh at each poll for such a window.
- The error for a lost tab names the URL pattern only as a reason for a target that a pattern named.
- An empty `--js` or `--for-url` is refused with a reason that is true for each of them.

## Impact

- Affected specs: wait
- Affected code:
  - Modified: Sources/SafariBrowser/Commands/WaitCommand.swift, Sources/SafariBrowser/Utilities/Errors.swift, Tests/SafariBrowserTests/WaitFollowsItsTabTests.swift, CHANGELOG.md
