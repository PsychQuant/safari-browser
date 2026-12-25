## Why

A call of the MCP server that runs into its limit gets a TERM, and the KILL 0.15 seconds later. A command that ended within that time could still lose its exit code: its supervisor had yet to write it down when the KILL came. On a busy machine this made tests fail now and then (#556), and it is what a user of the server sees as well (#559).

## What Changes

- When 0.15 seconds after the TERM nothing but the supervisor is left of a call, the supervisor gets until 1 second after the TERM. A call of which anything else is left gets the KILL after 0.15 seconds, as before.
- The tests that compared one measured time with a limit ask for one good try of ten, or for what does not depend on the load.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `mcp-persistent-worker`: the scenario of a command that completes in the time after the TERM says what the supervisor gets

## Impact

- Affected specs: mcp-persistent-worker
- Affected code:
  - Modified: `Sources/SafariBrowser/MCP/MCPWorkerSupervisor.swift`, tests, `CHANGELOG.md`
  - New: (none)
  - Removed: (none)
