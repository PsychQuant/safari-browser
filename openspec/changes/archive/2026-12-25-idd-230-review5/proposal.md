## Why

The fifth review of #230 found that the answer about the visibility of the tabs in front has the form of a piece of a large result when a window has an id above 262144, so that the log had only its size, and that two texts and two sentences of the specification did not say exactly what the program does.

## What Changes

- The answer about the visibility of the tabs in front is logged as any other, whatever the ids of the windows are.
- The README and the changelog say that `data:` with a space, a double quote or an angle bracket behind it stays.
- The specification says which control characters end an address, and that only an ASCII letter in front makes `data:` text.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `persistent-daemon`: what is a piece of a large result, and where an address ends

## Impact

- Affected specs: persistent-daemon
- Affected code:
  - Modified: Sources/SafariBrowser/Daemon/DaemonLog.swift, Tests/SafariBrowserTests/DaemonLogAddressTests.swift, README.md, CHANGELOG.md
  - New: (none)
  - Removed: (none)
