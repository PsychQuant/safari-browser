## Why

A window without an id that closed during `wait --window N` ended the wait with a document-not-found error that listed the tabs of every profile. The specification asks for the target-tab-changed error without that list.

## What Changes

- After a poll read the window, a window number that names no window any more is a lost target.

## Impact

- Affected specs: wait
- Affected code:
  - Modified: Sources/SafariBrowser/Commands/WaitCommand.swift, Tests/SafariBrowserTests/WaitFollowsItsTabTests.swift, CHANGELOG.md
