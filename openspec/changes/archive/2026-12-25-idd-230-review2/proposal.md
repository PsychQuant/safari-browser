## Why

The second review of #230 found that what follows `data:` or `javascript:` stayed in the log behind a double quote, or when a space follows the colon; that a piece of a large result can begin in the middle of an address; and that the texts promised more than the program does for addresses without `//`.

## What Changes

- `data:` and `javascript:` run to the end of the line unless a quote stands right before them, and a space can follow `javascript:`.
- Of a large result that is read back in pieces, every piece but the first is logged as its size.
- The requirement, the changelog and the README name the forms of an address that stay as they are.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `persistent-daemon`: where a `data:` or `javascript:` address ends in the log, and the pieces of a large result

## Impact

- Affected specs: persistent-daemon
- Affected code:
  - Modified: Sources/SafariBrowser/Utilities/URLText.swift, Sources/SafariBrowser/Daemon/DaemonLog.swift, Tests/SafariBrowserTests/DaemonLogAddressTests.swift, README.md, CHANGELOG.md, CLAUDE.md
  - New: (none)
  - Removed: (none)
