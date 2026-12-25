## Why

The second review of #289 found that the requirement and the command disagreed in two places (the help of `mcp`, and which names an error about a number has), that three scenarios of `script-exec` still sent a script with a paced step to the daemon, and that a test did not show that the number flags count when only the variable turns pacing on.

## What Changes

- The help of `mcp` is shown also with a pacing flag; the server is still refused.
- The requirement says which error names the flag or the variable that gave the value, and which names both.
- Three scenarios about the daemon leave out a script with a paced step.
- The answer to `--pacing` behind a command says what a step of a script has instead.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `command-pacing`: the help of `mcp`, and the names in an error about a number
- `script-exec`: three scenarios about the daemon leave out a paced step

## Impact

- Affected specs: command-pacing, script-exec
- Affected code:
  - Modified: Sources/SafariBrowser/Utilities/CommandPacing.swift, Tests/SafariBrowserTests/PacingFlagTests.swift
  - New: (none)
  - Removed: (none)
