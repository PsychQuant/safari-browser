## Why

The second review of #242 found that the rules said two different things about a step of several scripts, and that a clean-up which a command sends as a request of its own was dropped when the command had stopped waiting.

## What Changes

- The rules say it by the script: the one that is running in Safari ends, and the step sends no further one.
- A request can say that it puts a page back as it was; it runs for a client that is gone.

## Impact

- Affected specs: persistent-daemon, script-exec
- Affected code:
  - Modified: Sources/SafariBrowser/Daemon/DaemonRequestContext.swift, Sources/SafariBrowser/Daemon/DaemonRouter.swift, Sources/SafariBrowser/Daemon/DaemonDispatch.swift, Sources/SafariBrowser/Daemon/PreCompiledScripts.swift, Sources/SafariBrowser/Utilities/BackgroundTabDiagnostics.swift, Sources/SafariBrowser/Commands/ScreenshotCommand.swift, Tests/SafariBrowserTests/DaemonGoneClientTests.swift, Tests/SafariBrowserTests/SourceFormEndToEndTests.swift, CHANGELOG.md
