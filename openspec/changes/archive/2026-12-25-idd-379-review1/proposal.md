## Why

The first review of #377 and #379 found that an error of the daemon still had a prefix, that nobody said when `js` or `wait` in a script could not read the window, that the message of a failed step was not what the requirement said, and that no test held that nothing is sent to a socket of another user.

## What Changes

- An error of a handler is printed without a prefix.
- `js` and `wait` write the note about a window that stays a position.
- The requirements say what the message of a failed step is.
- A test counts the bytes that a socket gets.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `persistent-daemon`: what the client prints, and what a socket of another user gets
- `script-exec`: the message of a failed step
- `document-targeting`: the note of js and wait, and what a daemon logs

## Impact

- Affected specs: persistent-daemon, script-exec, document-targeting
- Affected code:
  - Modified: Sources/SafariBrowser/Daemon/DaemonClient.swift, Sources/SafariBrowser/Commands/TargetOptions.swift, Sources/SafariBrowser/Commands/JSCommand.swift, Sources/SafariBrowser/Commands/WaitCommand.swift, Sources/SafariBrowser/Exec/CommandDispatch.swift, Sources/SafariBrowser/Utilities/Errors.swift, Sources/SafariBrowser/Utilities/URLText.swift, Tests/SafariBrowserTests/DaemonMessagesTests.swift, Tests/SafariBrowserTests/WindowEnumerationDecoderTests.swift, Tests/SafariBrowserTests/AppleScriptSourceFormRenderTests.swift, CHANGELOG.md, CLAUDE.md
  - New: (none)
  - Removed: (none)
