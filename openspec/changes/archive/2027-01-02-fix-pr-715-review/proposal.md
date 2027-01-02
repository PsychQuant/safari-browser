## Why

The review of PR #715 found that a large snapshot under `--profile` failed when the window of that profile was not in front: the parts of it were read without the profile, in another window. Safari returns such a snapshot in one answer, so the parts are not needed (#694). The review also found that no spec says what `--tail` does (#710), and that the capability `performance-snapshot` holds the text of the issues, not what the program does.

## What Changes

- `snapshot` reads a page with one call again, and in parts only when the answer is empty or is not JSON. That read stays in the profile.
- The specs say what `console --tail N` and `errors --tail N` print and refuse.
- The capability `performance-snapshot` is removed.

## Impact

- Affected specs: debug-tools, snapshot, performance-snapshot (removed)
- Affected code:
  - Modified: Sources/SafariBrowser/Commands/SnapshotCommand.swift, Sources/SafariBrowser/Commands/JSCommand.swift, Tests/SafariBrowserTests/SnapshotTransferTests.swift, Tests/SafariBrowserTests/PageLogTests.swift
