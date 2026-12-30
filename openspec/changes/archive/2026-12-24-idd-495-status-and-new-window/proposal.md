## Why

`daemon status` never printed the time of the last request, which the specification and the README promise. The daemon's own value was the time of the status request, so printing it would have said "now" each time (#495).

`open --new-window --profile P --allow-hid` gave up after 5 seconds. On a busy machine the window came later, and an empty window was left behind (#490).

## What Changes

- The daemon keeps the time of the last request that did not ask for its status, and `daemon status` prints it, `none`, or that an older daemon does not say.
- The new window is waited for up to 30 seconds. The error says how to find a window that came too late and open the page in it.

## Impact

- Affected specs: persistent-daemon, page-visibility
- Affected code:
  - New: Tests/SafariBrowserTests/DaemonStatusOutputTests.swift
  - Modified: Sources/SafariBrowser/Daemon/DaemonServer.swift, Sources/SafariBrowser/Daemon/DaemonServeLoop.swift, Sources/SafariBrowser/Commands/DaemonCommand.swift, Sources/SafariBrowser/Utilities/ProfileWindow.swift, scripts/benchmark-performance.py, Tests/benchmark-performance-test.py, Tests/SafariBrowserTests/DaemonServeLoopTests.swift, Tests/SafariBrowserTests/PageVisibilityTests.swift, README.md, CHANGELOG.md
