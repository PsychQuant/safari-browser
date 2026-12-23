## Why

`--document N` was looked up twice when its window has no id: when the order of the windows changed in between, the wait could watch another window instead of being refused. The limits of following a tab left out a tab that the user moves.

## What Changes

- `wait` looks `--document N` up once, with and without a profile.
- The error for a refused target within a profile names the place the user gave.
- The specification and the changelog name two more things that the rules for following a tab cannot tell apart.

## Impact

- Affected specs: wait
- Affected code:
  - Modified: Sources/SafariBrowser/Commands/WaitCommand.swift, Tests/SafariBrowserTests/WaitFollowsItsTabTests.swift, CHANGELOG.md
