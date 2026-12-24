## Why

The second review of #320 found that two examples were not tested to their end, that nothing tested where the image is read from, and that two texts said more than is so.

## What Changes

- Tests for the request that is not sent, for the notes when the stamps differ, for each empty variable, and for a daemon whose file is replaced before its first client.
- The changelog and the README say for which builds and which daemons the change holds.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `persistent-daemon`: the image is that of the binary that runs; what the warning says when the stamps differ

## Impact

- Affected specs: persistent-daemon
- Affected code:
  - Modified: Tests/SafariBrowserTests/DaemonBinaryIdentityTests.swift, Tests/SafariBrowserTests/DaemonLifecycleAcrossBuildsTests.swift, README.md, CHANGELOG.md
  - New: (none)
  - Removed: (none)
