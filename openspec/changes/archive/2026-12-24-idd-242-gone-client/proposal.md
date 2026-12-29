## Why

A client that ran into its 60 second limit, or was ended with Ctrl-C, left its request running in the daemon. The remaining steps of a script, clicks and form fields among them, still ran in Safari for a caller that had been told the outcome was unknown and might run the script again (#242).

## What Changes

- The daemon looks whether the client of a running request is still there, and cancels the request when it is not.

## Impact

- Affected specs: persistent-daemon, script-exec
- Affected code:
  - New: Tests/SafariBrowserTests/DaemonGoneClientTests.swift
  - Modified: Sources/SafariBrowser/Daemon/DaemonConnection.swift, Sources/SafariBrowser/Daemon/DaemonServer.swift, Sources/SafariBrowser/Exec/ScriptInterpreter.swift, CHANGELOG.md, README.md
