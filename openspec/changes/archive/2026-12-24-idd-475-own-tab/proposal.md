## Why

`wait --js --url` could go on in another tab that matched the pattern, and end with exit status 0 (#475). With `--profile` and a window that Safari gives no id for, a window number was counted twice, and another window was watched (#480). A condition that does not parse ran to the timeout without a word about it (#481).

## What Changes

- `wait --js` follows a tab named by its URL as `wait --for-url` does, and runs the condition only while that tab shows the address that was just read.
- Without a window id, a target named by a position is resolved afresh by every poll, and a tab named by its URL is refused.
- The timeout error says when the condition was never answered. An empty condition or address is refused, and a comment at the end of a condition is allowed.

## Impact

- Affected specs: wait
- Affected code:
  - New: Tests/SafariBrowserTests/WaitFollowsItsTabTests.swift, Tests/SafariBrowserTests/WaitTargetFlagTests.swift
  - Modified: Sources/SafariBrowser/Commands/WaitCommand.swift, Sources/SafariBrowser/SafariBridge.swift, Sources/SafariBrowser/Utilities/Errors.swift, Tests/SafariBrowserTests/JSCommandRoundTripTests.swift, Tests/SafariBrowserTests/PageVisibilityTests.swift, CHANGELOG.md, README.md
