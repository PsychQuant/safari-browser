## Why

The fourth review of #489 found that the line did not say that windows were left unread when it named another one, that a window without an answer at the end of the list used up the time, and that the README promised the look for every command.

## What Changes

- The line says so when not every window could be read, also when it names one.
- The first time over the windows each has the same share, the last one too.
- A whole `exec` script in the daemon looks as well when the wait for it ends.
- The README and the changelog say which commands look.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `blocking-dialog-probe`: the shares of the time, what the line says, and a whole script in the daemon

## Impact

- Affected specs: blocking-dialog-probe
- Affected code:
  - Modified: Sources/SafariBrowser/Commands/ExecCommand.swift, Sources/SafariBrowser/Utilities/DialogTreeScanner.swift, Sources/SafariBrowser/Utilities/BlockingDialogGate.swift, Tests/SafariBrowserTests/DialogHintWithoutAccessibilityTests.swift, README.md, CHANGELOG.md
  - New: (none)
  - Removed: (none)
