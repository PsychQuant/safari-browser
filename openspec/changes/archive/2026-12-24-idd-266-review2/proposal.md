## Why

The second review of #266 found one source that does not go through the cache of the daemon, although the requirement said that all of them do, and that `daemon status` always says 0 compiled scripts.

## What Changes

- The requirement names the exception: the observation of a tab in the background.
- `daemon status` counts the compiled scripts.

## Impact

- Affected specs: persistent-daemon
- Affected code:
  - Modified: Sources/SafariBrowser/Daemon/PreCompiledScripts.swift, Sources/SafariBrowser/Daemon/DaemonServer.swift, Sources/SafariBrowser/Daemon/DaemonDispatch.swift, Tests/SafariBrowserTests/DaemonServeLoopTests.swift, Tests/SafariBrowserTests/ZeroTabWindowGuardTests.swift, Tests/daemon-executor-regression.sh, README.md, CHANGELOG.md
