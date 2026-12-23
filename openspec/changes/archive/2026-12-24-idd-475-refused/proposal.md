## Why

The review of the change before this one found three faults in it. A target within a profile was looked up again by number in every poll, so it could still become another window when the order of the windows changed. The address of the page was sent along in each script, so an error about a time limit printed it with its query. And shared functions were changed, so other commands behaved differently without a rule that said so.

## What Changes

- Without a window id, `wait` refuses a target with `--profile` as well as one with a URL flag.
- The script brings the address of the page back and does not contain it; an answer from another address does not count. A page whose address keeps changing no longer ends the wait.
- The shared functions are as they were. What the other commands do in a window without an id is #482.

## Impact

- Affected specs: wait
- Affected code:
  - Modified: Sources/SafariBrowser/Commands/WaitCommand.swift, Sources/SafariBrowser/SafariBridge.swift, Sources/SafariBrowser/Utilities/Errors.swift, Tests/SafariBrowserTests/WaitFollowsItsTabTests.swift, Tests/SafariBrowserTests/PageVisibilityTests.swift, Tests/SafariBrowserTests/JSCommandRoundTripTests.swift, CHANGELOG.md
