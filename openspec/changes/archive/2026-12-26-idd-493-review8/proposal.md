## Why

The eighth review of #493 and #566 found that `daemon start` fails, instead of starting without a log, when the log cannot be opened: the way in which programs are started since #566 did not know the null device. It also found that a page can answer a step with a secret, and that this answer reached the log of the daemon when one was running. And `${raw:name}` of a parameter was refused everywhere but in `if`.

## What Changes

- A program can be started with the null device as its input or output again.
- Outside of MCP a program is started as Foundation's `Process` starts it, but for the characters of its arguments. A test tries sixteen ways with both and compares what the program sees.
- In a run with a secret no step goes to the daemon, also a step that has no secret in its arguments.
- `${raw:name}` of a parameter is refused in `if` too.
- The test of what each `script` command writes has `list --json` and `save`.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `js-execution`: the characters of the arguments are the only thing in which a program is started otherwise than Foundation starts it
- `script-library`: no step of a run with a secret goes to the daemon, and `${raw:name}` of a parameter in `if`

## Impact

- Affected specs: js-execution, script-library
- Affected code:
  - Modified: Sources/SafariBrowser/MCP/MCPCommandProcess.swift, Sources/SafariBrowser/Exec/CommandDispatch.swift, Sources/SafariBrowser/Scripts/ScriptSecrets.swift, Sources/SafariBrowser/Scripts/NamedScript.swift, Tests/SafariBrowserTests/MCPCommandProcessTests.swift, Tests/SafariBrowserTests/NamedScriptTests.swift, README.md
  - New: (none)
  - Removed: (none)
