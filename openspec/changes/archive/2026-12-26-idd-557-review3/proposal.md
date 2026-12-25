## Why

The third review of #557, #561, #562, #563 and #564 found four points of low severity. The line of `exec --window` still counted steps that look up no window when their arguments are written in `cmd`, `documents` with an option, and commands that `exec` does not run. The mode and the access list of a file that a link at the place of the log leads to were changed. Two paragraphs of CLAUDE.md said the opposite of what the program does now, and no test held that the line comes before the first step.

## What Changes

- The line of `exec --window` counts a step by the words of its command, wherever they are written, and counts neither `documents` nor a command that `exec` does not run.
- A file that a link at the place of the log leads to keeps its mode and its access list.
- CLAUDE.md says what `exec` writes and which mode the log has.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `script-exec`: which steps count for the line of `exec --window`
- `persistent-daemon`: a link at the place of the log

## Impact

- Affected specs: script-exec, persistent-daemon
- Affected code:
  - Modified: Sources/SafariBrowser/Commands/ExecCommand.swift, Sources/SafariBrowser/Daemon/DaemonLogFile.swift, Tests/SafariBrowserTests/WindowPinCommandTests.swift, Tests/SafariBrowserTests/DaemonLogFileTests.swift, CHANGELOG.md, CLAUDE.md
  - New: (none)
  - Removed: (none)
