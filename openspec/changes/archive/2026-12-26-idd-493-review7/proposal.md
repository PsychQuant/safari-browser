## Why

The seventh review of #493 and #566 found that no step without a secret starts when `safari-browser` is run by its name from `PATH`, which is how it is used: the program of the step was looked for in the working directory. `exec` without a daemon has done that since it was added. The review also found that the programs which the CLI starts since #566 ignore a signal that their parent ignores, which they did not before, and three Examples of which a part had no test.

## What Changes

- Each step of `exec` and `script run` is run by the program that is running.
- A program that the CLI starts outside of MCP has the usual handling of every signal again.
- The error for a name that no place has, what `script run` writes to stderr, and the address in the note of a step with a secret have tests.
- The README has the present number of commands, and the changelog says exactly what was right with a daemon.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `script-library`: which program runs a step, and the error for a name that no place has

## Impact

- Affected specs: script-library
- Affected code:
  - Modified: Sources/SafariBrowser/Exec/CommandDispatch.swift, Sources/SafariBrowser/Commands/DaemonCommand.swift, Sources/SafariBrowser/MCP/MCPCommandProcess.swift, Tests/SafariBrowserTests/MCPCommandProcessTests.swift, Tests/SafariBrowserTests/NamedScriptTests.swift, README.md, CHANGELOG.md
  - New: (none)
  - Removed: (none)
