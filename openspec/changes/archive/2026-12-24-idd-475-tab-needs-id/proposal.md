## Why

Without a window id, a tab named by its place could still be taken for the current tab of its window between two steps of one poll, `--document N` was counted again in every poll, and a tab that was gone listed the tabs of all profiles. Each rule for this case led to another exception.

## What Changes

- Without a window id, `wait` refuses every target that names a tab, by its URL or by its place, or a profile. What is left is the current tab of a window.
- The error for a tab that is lost also says that it may have left the pattern.
- The specification names one more thing that the rules cannot tell apart, a tab with the same URL that slides into the place.

## Impact

- Affected specs: wait
- Affected code:
  - Modified: Sources/SafariBrowser/Commands/WaitCommand.swift, Sources/SafariBrowser/Utilities/Errors.swift, Tests/SafariBrowserTests/WaitFollowsItsTabTests.swift, CHANGELOG.md, README.md
