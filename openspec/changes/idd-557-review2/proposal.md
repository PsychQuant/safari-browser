## Why

The second review of #557, #561, #562, #563 and #564 found one MEDIUM and one LOW, both what the first round had left: the test of `daemon start` had no log with mode 0644 in the case where the daemon ends before it opens its log, and the line of `exec --window` still counted a `wait` for a time as a step that looks up the window. Two sentences of the specification were not exact.

## What Changes

- The line of `exec --window` counts only the steps that look up the window.
- The test of `daemon start` has both cases, a log that is there and none, also for a daemon that ends early.
- `persistent-daemon` says where the search of a long result ends, and `document-targeting` says that the log of a daemon prints the payload of an error.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `script-exec`: which steps count for the line of `exec --window`
- `persistent-daemon`: where the search of a long result ends; the log of a daemon that ends early
- `document-targeting`: where the payload of an error is printed

## Impact

- Affected specs: script-exec, persistent-daemon, document-targeting
- Affected code:
  - Modified: Sources/SafariBrowser/Commands/ExecCommand.swift, Tests/SafariBrowserTests/WindowPinCommandTests.swift, Tests/SafariBrowserTests/DaemonLogFileTests.swift, CHANGELOG.md
  - New: (none)
  - Removed: (none)
