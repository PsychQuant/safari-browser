## Why

The third review of #289 found that the command that the refusal of `mcp` proposes left out the numbers that the user gave, that an error about the numbers proposed flags that a run without pacing refuses, that two scenarios of `script-exec` about an older daemon did not leave out a paced step, and that no test had a run with `off` and a paced step.

## What Changes

- The refusal of `mcp` proposes a command with the variables of all flags that were given.
- The error about numbers that do not fit together names the four variables, and says that the flags need `--pacing cauchy`.
- The help says that `exec` waits after each step, and which commands get no wait.
- Two scenarios about an older daemon leave out a script with a paced step.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `command-pacing`: the command that is proposed for `mcp`, the error about the numbers, and the help
- `script-exec`: two scenarios about an older daemon leave out a paced step

## Impact

- Affected specs: command-pacing, script-exec
- Affected code:
  - Modified: Sources/SafariBrowser/Utilities/CLIExecution.swift, Sources/SafariBrowser/Utilities/CommandPacing.swift, Sources/SafariBrowser/SafariBrowser.swift, Tests/SafariBrowserTests/PacingFlagTests.swift, README.md
  - New: (none)
  - Removed: (none)
