## Why

The second review of #281 found that two stamping runs could both take over the lock of a killed one and stamp at once, and that nothing held the version that the real MCP server is given.

## What Changes

- The stamping script holds a lock of the system (`flock`) in place of a lock directory. It is released when its owner ends, however it ends, so no run has to take a lock over.
- `mcp` gives the server its version explicitly. The stdio test compares it with `--version` of the same program.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `build-and-install`: the lock of the stamping script, and several runs that start after a killed one
- `mcp-cli-facade`: the version that the started server names

## Impact

- Affected specs: build-and-install, mcp-cli-facade
- Affected code:
  - Modified: scripts/stamp-version.sh, scripts/stamp-version-test.sh, Sources/SafariBrowser/MCP/MCPSession.swift, Sources/SafariBrowser/Commands/MCPCommand.swift, Tests/mcp-stdio.py, Tests/SafariBrowserTests/MCPSessionTests.swift, CHANGELOG.md
  - New: (none)
  - Removed: (none)
