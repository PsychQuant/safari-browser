## Why

The last change of #233 lets `js --large` report a navigation when its tab no longer matches. The review found that a tab that was closed while the result was read looks the same: another tab is in its place, and its address was reported as the one the code went to, with exit status 0.

## What Changes

- `js --large` compares the addresses of all tabs of the window from before and after, as `wait --for-url` does. What they do not settle is a failure.
- `upload --js` names the tab it found instead of the one that left once, not in every step.
- The message about the Accessibility permission names `--element` and `--content-only`.
- The test of `find` leaves what a real earlier `find` leaves.

## Impact

- Affected specs: document-targeting
- Affected code:
  - Modified: Sources/SafariBrowser/Commands/JSCommand.swift, Sources/SafariBrowser/Commands/UploadCommand.swift, Sources/SafariBrowser/Utilities/Errors.swift, Tests/SafariBrowserTests/ResolvedReadGuardTests.swift, Tests/SafariBrowserTests/ExecSharedTargetTests.swift, Tests/SafariBrowserTests/JSCommandRoundTripTests.swift, CLAUDE.md
