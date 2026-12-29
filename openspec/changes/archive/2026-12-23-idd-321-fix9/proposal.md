## Why

The decision in the issue is that the timeout of `wait` names the visibility, for both kinds of wait. `wait --for-url` did not, and neither did `wait --js` with a condition that does not parse.

## What Changes

- Both ask once, when they time out, in the tab they looked at last.

## Impact

- Affected specs: page-visibility
- Affected code:
  - Modified: Sources/SafariBrowser/Commands/WaitCommand.swift, Tests/SafariBrowserTests/PageVisibilityTests.swift, README.md, CHANGELOG.md
