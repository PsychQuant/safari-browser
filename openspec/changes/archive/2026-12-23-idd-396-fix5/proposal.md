## Why

The review of #396 found that a page that had not answered a daemon in time was still asked to remove the chunks, because a daemon's client has an error of its own for a timeout. It also found that a folder, a device or a file that cannot be read ended the command with the status and the usage text of a wrong command line, which was not so before.

## What Changes

- A timeout of a request to a daemon counts as a timeout wherever a command decides whether to ask the page again.
- A file that `upload --js` does not send ends the command with status 1 and no usage text.
- Tests hold the limit after the file was read, a file behind a symbolic link, and how a framed upload treats old chunks.

## Impact

- Affected specs: file-upload
- Affected code:
  - Modified: Sources/SafariBrowser/ResultSlot.swift, Sources/SafariBrowser/Daemon/DaemonClient.swift, Sources/SafariBrowser/Commands/UploadCommand.swift, Sources/SafariBrowser/Utilities/UploadFrame.swift, Tests/SafariBrowserTests/UploadFrameTests.swift
