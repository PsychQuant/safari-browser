## Why

Since #242 the daemon refuses work for a client that is gone, except for what a command owes the page. The last review of that change found that the exception had gaps: a clean-up that the daemon had read but not begun was dropped, and `upload --js` did not say that its removal is one. The content of a file could then stay in the page for ten minutes or longer.

## What Changes

- A request that says it puts the page back as it was runs whenever the daemon has read it, also when its client was gone before the daemon began. A daemon that ends does not begin with it, as before.
- The removal of the buffer of `upload --js` says so, with and without `--frame`.
- The rules of `exec` name this exception where they say that a step sends no further script.

## Impact

- Affected specs: persistent-daemon, script-exec, file-upload
- Affected code:
  - Modified: Sources/SafariBrowser/Daemon/DaemonServer.swift, Sources/SafariBrowser/Daemon/DaemonDispatch.swift, Sources/SafariBrowser/Daemon/DaemonConnection.swift, Sources/SafariBrowser/Daemon/DaemonRequestContext.swift, Sources/SafariBrowser/Utilities/BackgroundTabDiagnostics.swift, Sources/SafariBrowser/Utilities/UploadFrame.swift, Sources/SafariBrowser/Commands/UploadCommand.swift, Tests/SafariBrowserTests/DaemonGoneClientTests.swift, Tests/SafariBrowserTests/UploadBufferIsolationTests.swift, Tests/SafariBrowserTests/UploadFrameTests.swift, CHANGELOG.md
