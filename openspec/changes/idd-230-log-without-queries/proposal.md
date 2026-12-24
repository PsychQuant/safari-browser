## Why

The log of the daemon keeps the first 256 bytes of each result. When that is the address of a tab, its query is in the file, and a query can be a credential: a signed link, the code of a sign-in. The file stays on disk and is what people attach to a report (#230).

## What Changes

- An address in a result, and in the target of an `exec` request, is logged with its scheme, host and path only.
- `SAFARI_BROWSER_DAEMON_LOG_FULL=1` still logs everything.
- What the caller gets does not change.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `persistent-daemon`: the redaction of the log

## Impact

- Affected specs: persistent-daemon
- Affected code:
  - Modified: Sources/SafariBrowser/Daemon/DaemonLog.swift, Sources/SafariBrowser/Utilities/URLText.swift, README.md, CHANGELOG.md, CLAUDE.md
  - New: Tests/SafariBrowserTests/DaemonLogAddressTests.swift
  - Removed: (none)
