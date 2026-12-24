## Why

Pacing can only be turned on by a variable, which stays on for everything that follows (#289). Most commands need no wait; some do.

## What Changes

- `safari-browser --pacing cauchy|off <command>`, with four flags for the numbers, for that one run. The flag wins over the variable.
- A step of an `exec` script can have `"pacing": "cauchy"` or `"off"`.
- The variables stay as they are, and pacing stays off by default.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `command-pacing`: the flags and the pacing of a step
- `script-exec`: the key `pacing` of a step

## Impact

- Affected specs: command-pacing, script-exec
- Affected code:
  - Modified: Sources/SafariBrowser/Utilities/CommandPacing.swift, Sources/SafariBrowser/Utilities/CLIExecution.swift, Sources/SafariBrowser/SafariBrowser.swift, Sources/SafariBrowser/Exec/ScriptStep.swift, Sources/SafariBrowser/Exec/ScriptInterpreter.swift, Sources/SafariBrowser/Exec/CommandDispatch.swift, Sources/SafariBrowser/Commands/ExecCommand.swift, Sources/SafariBrowser/Daemon/DaemonDispatch.swift, Tests/command-pacing-test.py, README.md, CHANGELOG.md, CLAUDE.md
  - New: Tests/SafariBrowserTests/PacingFlagTests.swift
  - Removed: (none)
