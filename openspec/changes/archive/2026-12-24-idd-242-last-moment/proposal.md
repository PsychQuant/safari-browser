## Why

The daemon noticed a client that is gone only every 200 milliseconds, and asked nothing again once a request waited for its turn at Safari. A script behind another one still ran for a client that had left, and several quick steps could start before the next look (#242, first review).

## What Changes

- The daemon asks before each step and before each AppleScript whether the client is still there.
- Putting back a marked title and removing a page slot run all the same.

## Impact

- Affected specs: persistent-daemon, script-exec
- Affected code:
  - Modified: Sources/SafariBrowser/Daemon/DaemonRequestContext.swift, Sources/SafariBrowser/Daemon/PreCompiledScripts.swift, Sources/SafariBrowser/Daemon/DaemonServer.swift, Sources/SafariBrowser/Exec/ScriptInterpreter.swift, Sources/SafariBrowser/SafariBridge.swift, Tests/SafariBrowserTests/DaemonGoneClientTests.swift, CHANGELOG.md
