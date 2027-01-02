## Why

The review of #720 found three things. The masking tests of the daemon's log call functions that the daemon no longer uses, so a mistake in the path it does use would not show. `daemon logs --tail N` fails when the log is a symbolic link, which `daemon logs` reads and the daemon writes through (#698). And the capability `performance-logging` holds the text of the issues: it describes the old code and lists work to do.

## What Changes

- The masking tests go through `DaemonLog.formatRequest`, which the daemon calls; `redactParams`, `truncateResult` and `formatEntry` are gone.
- `daemon logs --tail N` reads what `daemon logs` reads: also through a link, and a file of another owner. What is not a regular file is still refused.
- The spec says what `--tail N` takes and prints, and that a result that is not JSON is logged as its size.
- The capability `performance-logging` is removed.

## Capabilities

### Modified Capabilities

- `persistent-daemon`: `daemon logs --tail N`, a result that is not JSON in the log

### Removed Capabilities

- `performance-logging`

## Impact

- Affected specs: persistent-daemon, performance-logging
- Affected code:
  - Modified: Sources/SafariBrowser/Daemon/DaemonLog.swift, Sources/SafariBrowser/Daemon/LogTail.swift, Sources/SafariBrowser/Commands/DaemonCommand.swift, Tests/SafariBrowserTests/DaemonLogRedactionTests.swift, Tests/SafariBrowserTests/DaemonLogAddressTests.swift, Tests/SafariBrowserTests/DaemonLogOutcomeFormatTests.swift, Tests/SafariBrowserTests/DaemonWorkTests.swift
  - New: Tests/SafariBrowserTests/LoggedRequest.swift
