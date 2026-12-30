## Why

The error of a timeout ended with the whole AppleScript, with the address of the page and its query in it (#518). The advice that some commands add came after that.

## What Changes

- The error names the program and the number of seconds.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `document-targeting`: what the error of a program that ran out of time says

## Impact

- Affected specs: document-targeting
- Affected code:
  - Modified: Sources/SafariBrowser/SafariBridge.swift, Tests/SafariBrowserTests/SafariBridgeTimeoutTests.swift, CHANGELOG.md
  - New: (none)
  - Removed: (none)
