## Why

The third review of #230 found that what follows `data:` or `javascript:` stayed in the log when it stood right behind another address or behind a line break as JSON writes it.

## What Changes

- An address of the form `scheme://` ends at a `data:` or `javascript:` in it, and these two are known right behind other text.
- Not behind a letter: `metadata:x` stays as it is.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `persistent-daemon`: `data:` and `javascript:` right behind other text in the log of the daemon

## Impact

- Affected specs: persistent-daemon
- Affected code:
  - Modified: Sources/SafariBrowser/Utilities/URLText.swift, Tests/SafariBrowserTests/DaemonLogAddressTests.swift, README.md, CLAUDE.md
  - New: (none)
  - Removed: (none)
