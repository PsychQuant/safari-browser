## Why

The first review of #281 found that the test of the version compares with the version of the test build, which is always `unknown`, so a server that always says `unknown` passed it.

## What Changes

- The session gets the version of the build as a value, and the test gives it `v2.10.0`.
- The requirement says which build is meant when the file of the program was replaced.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `mcp-cli-facade`: which build the server names

## Impact

- Affected specs: mcp-cli-facade
- Affected code:
  - Modified: Sources/SafariBrowser/MCP/MCPSession.swift, Tests/SafariBrowserTests/MCPSessionTests.swift, CHANGELOG.md
  - New: (none)
  - Removed: (none)
