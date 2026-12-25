## Why

The first review of #557, #561, #562, #563 and #564 found two MEDIUM and seven LOW. The new line of `exec --window` named `documents` for the ids of the windows, which only `documents --json` shows, and said more than is known: that Safari did not answer, and that the steps act in different windows. An access list of the folder could still let others read the log. Two tests did not hold what they were named for.

## What Changes

- The line of `exec --window` names `documents --json`, says that the steps can act in different windows, and why the id can be missing.
- The log of the daemon has no access list.
- The test of `daemon start` has a daemon that ends before it opens its log, so it holds what `daemon start` itself does.
- `script-exec` says that `--js=${raw:name}` is sent.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `script-exec`: the line of `exec --window`, and a condition behind `--js=`
- `persistent-daemon`: the access list of the log

## Impact

- Affected specs: script-exec, persistent-daemon
- Affected code:
  - Modified: Sources/SafariBrowser/Daemon/DaemonLogFile.swift, Sources/SafariBrowser/Commands/ExecCommand.swift, Tests/SafariBrowserTests/DaemonLogFileTests.swift, Tests/SafariBrowserTests/WindowPinCommandTests.swift, Tests/SafariBrowserTests/PacingFlagTests.swift, CHANGELOG.md, README.md
  - New: (none)
  - Removed: (none)
