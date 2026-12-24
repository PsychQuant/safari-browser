## Why

The first review of #320 found that an older requirement still says a dirty build never matches its own daemon, that a library loaded through `DYLD_INSERT_LIBRARIES` was taken for the program, so that two builds had one identity, and that three rules had no test.

## What Changes

- The older requirement is about the case that a side does not name its binary.
- The program is found among the loaded images by its type.
- `SAFARI_BROWSER_BUILD_DIRTY` with a value that changes nothing leaves the binary in.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `persistent-daemon`: when the stamp decides, and which image is the program

## Impact

- Affected specs: persistent-daemon
- Affected code:
  - Modified: Sources/SafariBrowser/MCP/MCPExecutableIdentity.swift, Sources/SafariBrowser/MCP/MCPWorker.swift, Sources/SafariBrowser/Daemon/DaemonProtocol.swift, Tests/SafariBrowserTests/DaemonBinaryIdentityTests.swift, Tests/SafariBrowserTests/DaemonLifecycleAcrossBuildsTests.swift, Tests/SafariBrowserTests/DaemonRequestLimitCodecTests.swift, README.md, CHANGELOG.md
  - New: (none)
  - Removed: (none)
