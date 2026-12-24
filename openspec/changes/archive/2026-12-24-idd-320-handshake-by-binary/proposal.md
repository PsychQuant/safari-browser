## Why

The handshake compares what `git describe` said about the tree, not the binary (#320). Builds without a stamp all look the same, so an old daemon serves a new CLI with old code. A dirty build never uses a daemon, not even the one that it started.

## What Changes

- The handshake also carries the `LC_UUID` of the running binary. When both sides give it, they match exactly when it is the same binary.
- When one side does not give it (a daemon or CLI from before), the stamp decides as before.
- The field is added; nothing is taken away, so a CLI from #304 on can still stop and query a new daemon.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `persistent-daemon`: what a daemon and a CLI are compared by

## Impact

- Affected specs: persistent-daemon
- Affected code:
  - Modified: Sources/SafariBrowser/Daemon/DaemonProtocol.swift, Sources/SafariBrowser/Daemon/DaemonClient.swift, Sources/SafariBrowser/SafariBridge.swift, Tests/SafariBrowserTests/DaemonBuildIdentityTests.swift, README.md, CHANGELOG.md, CLAUDE.md
  - New: Tests/SafariBrowserTests/DaemonBinaryIdentityTests.swift
  - Removed: (none)
