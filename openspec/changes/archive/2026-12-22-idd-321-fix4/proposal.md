## Why

The review of #321 found that the condition of `wait --js` ran behind the question and in a function, that `get value` asked twice behind a number, and that a read without an answer lost the state it had asked for.

## What Changes

- The condition of `wait --js` comes first and runs at the top level, as before #321.
- The state is asked for only behind a text or an empty answer; a number is asked about once, apart.
- The windows are not listed again once the 5 seconds have ended.

## Impact

- Affected specs: page-visibility
- Affected code:
  - Modified: Sources/SafariBrowser/Commands/WaitCommand.swift, Sources/SafariBrowser/SafariBridge.swift, Sources/SafariBrowser/Utilities/PageVisibility.swift, Sources/SafariBrowser/Utilities/ProfileWindow.swift, Tests/SafariBrowserTests/PageVisibilityTests.swift, CHANGELOG.md, CLAUDE.md
