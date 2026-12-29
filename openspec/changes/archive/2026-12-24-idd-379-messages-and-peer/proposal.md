## Why

The reviews of #354 and #355 left small items (#377, #379). A failed step of a script starts its message with a note instead of its error. An error in the daemon reaches the user as the inside of a program. The advice to restart the daemon names whatever `safari-browser` is on the PATH. And without `TMPDIR` the CLI talks to any socket in `/tmp`, also one of another user.

## What Changes

- The message of a failed step starts with its error; notes stay on stderr.
- `exec` leaves the note about a window number to the command or the daemon that reads it again.
- An error of the daemon has the text that the command prints without it.
- The advice names the program that is running.
- The CLI does not talk to a socket of another user.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `script-exec`: the message of a failed step
- `persistent-daemon`: the text of an error, the advice, the socket of another user
- `document-targeting`: who writes the note about a window number

## Impact

- Affected specs: script-exec, persistent-daemon, document-targeting
- Affected code:
  - Modified: Sources/SafariBrowser/Exec/CommandDispatch.swift, Sources/SafariBrowser/Commands/ExecCommand.swift, Sources/SafariBrowser/Daemon/DaemonServer.swift, Sources/SafariBrowser/Daemon/DaemonClient.swift, Tests/SafariBrowserTests/WindowPinCommandTests.swift, Tests/SafariBrowserTests/SourceFormEndToEndTests.swift, Tests/SafariBrowserTests/EnumerationGateRound1Tests.swift, README.md, CHANGELOG.md, CLAUDE.md
  - New: Sources/SafariBrowser/Utilities/ProgramName.swift, Tests/SafariBrowserTests/DaemonMessagesTests.swift
  - Removed: (none)
