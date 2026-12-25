## Why

The first review of #289 found that a mistyped flag in front of the command was told to go in front of the command, that no test held the numbers and the waits of the steps, that `script-exec` still sent a script with a paced step to the daemon, and that a step was looked up by the name the program was called by.

## What Changes

- An argument in front of the command that begins with `--pacing` and is not a flag is answered with the flags that there are.
- The numbers of a paced step are checked before the first step.
- Each step runs the file of the program that runs.
- The requirements say when a script with a paced step runs step by step.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `command-pacing`: mistyped flags, and when the numbers of a step are checked
- `script-exec`: a script with a paced step, and the program of a step

## Impact

- Affected specs: command-pacing, script-exec
- Affected code:
  - Modified: Sources/SafariBrowser/Utilities/CommandPacing.swift, Sources/SafariBrowser/Utilities/CLIExecution.swift, Sources/SafariBrowser/SafariBrowser.swift, Sources/SafariBrowser/Commands/ExecCommand.swift, Sources/SafariBrowser/Daemon/DaemonDispatch.swift, Sources/SafariBrowser/Exec/CommandDispatch.swift, Tests/SafariBrowserTests/PacingFlagTests.swift, Tests/command-pacing-test.py, README.md, CHANGELOG.md
  - New: (none)
  - Removed: (none)
