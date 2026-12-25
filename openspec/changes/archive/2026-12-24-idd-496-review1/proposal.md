## Why

The review of #496 found that the removal of an upload was often not sent at all: for a tab named by its address the target was looked up again first, and that lookup can wait in a busy daemon for longer than the command does. It also found that the number 1 counted as `true`.

## What Changes

- The removal goes to the tab in which the last script of the upload ran, without a lookup.
- Only the literal `true` marks a clean-up, and only for a single script.

## Impact

- Affected specs: file-upload, persistent-daemon
- Affected code:
  - Modified: Sources/SafariBrowser/Commands/UploadCommand.swift, Sources/SafariBrowser/SafariBridge.swift, Sources/SafariBrowser/Daemon/DaemonServer.swift, Tests/SafariBrowserTests/UploadBufferIsolationTests.swift, Tests/SafariBrowserTests/DaemonGoneClientTests.swift, CHANGELOG.md
