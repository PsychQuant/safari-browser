## Why

A tab within a profile was still looked up twice while the target was resolved. When the second lookup found a window with an id, the wait was not refused and watched that window. Without a profile, a tab by its number could become the current tab of its window. Two sentences promised more than the command does.

## What Changes

- `wait` looks a tab within a profile up once.
- Without a window id, a poll reads the target as the user gave it.
- The specification says how a regular expression is checked, and that an address the user gave can be in a script.
- One answer that does not count no longer takes the note about an unanswered condition away.

## Impact

- Affected specs: wait
- Affected code:
  - Modified: Sources/SafariBrowser/Commands/WaitCommand.swift, Sources/SafariBrowser/SafariBridge.swift, Tests/SafariBrowserTests/WaitFollowsItsTabTests.swift
