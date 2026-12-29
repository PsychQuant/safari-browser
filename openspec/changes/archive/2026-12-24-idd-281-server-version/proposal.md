## Why

The MCP server tells its client that it is version `1`, whatever the build (#281). A client that shows it, or a report that quotes it, says nothing about the program.

## What Changes

- `serverInfo.version` is what `safari-browser --version` prints.
- The tools keep their `help` option: a client that asks for it gets the help of the command, and the specification of the safe help routing relies on it.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `mcp-cli-facade`: the version of the server

## Impact

- Affected specs: mcp-cli-facade
- Affected code:
  - Modified: Sources/SafariBrowser/MCP/MCPSession.swift, Tests/SafariBrowserTests/MCPSessionTests.swift, CHANGELOG.md
  - New: (none)
  - Removed: (none)
