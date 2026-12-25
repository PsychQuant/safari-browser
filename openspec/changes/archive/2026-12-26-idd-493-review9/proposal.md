## Why

The ninth review of #493 and #566 found that a program that the CLI starts outside of MCP got its environment through a dictionary of strings. An entry without a name, which a shell never makes but another program can, kept every program from starting; bytes that are no text were changed, and entries that a dictionary cannot hold were left out. A stream that was closed was an error. The specification says that all this is as Foundation has it. The marked test of the list of scripts did not have one half of a row.

## What Changes

- A program that is given no environment gets the one of its parent byte for byte, inside MCP as well. For a stream that is closed it gets the null device, which is now open to read and to write, as with `Process`.
- The specification names the two ways in which a program is started otherwise than `Process` starts it: the characters of its arguments and of its own environment, and an error for a NUL.
- An address is still cut at its first `?` or `#` when that is in a secret.
- Tests: the folder of the scripts inside of a link that leads nowhere, and a program that ends without reading what it is given.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `js-execution`: how a program is started outside of MCP
- `script-library`: an address whose end is in a secret

## Impact

- Affected specs: js-execution, script-library
- Affected code:
  - Modified: Sources/SafariBrowser/MCP/MCPCommandProcess.swift, Sources/SafariBrowser/Scripts/ScriptSecrets.swift, Sources/SafariBrowser/Commands/ScriptCommand.swift, Tests/SafariBrowserTests/MCPCommandProcessTests.swift, Tests/SafariBrowserTests/NamedScriptTests.swift, CHANGELOG.md
  - New: (none)
  - Removed: (none)
