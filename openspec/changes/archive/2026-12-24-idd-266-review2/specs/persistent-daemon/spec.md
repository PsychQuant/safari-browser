## MODIFIED Requirements

### Requirement: Daemon uses pre-compiled NSAppleScript handles, not process warmth, for latency reduction

The daemon SHALL compile the AppleScript sources it receives into `NSAppleScript` objects held in memory, and SHALL run them through these cached handles rather than spawning an `osascript` subprocess per request. This holds for what goes through the daemon; a command that does not use it is not affected. That includes the sources the daemon makes itself while it runs an `exec` script, with one exception: the observation of a tab in the background (see background-tab-diagnostics) runs in an `osascript` process of its own with a time limit, and is not cached. The daemon SHALL hold no scripts of its own beforehand: a source is compiled when it first arrives. The cache SHALL hold at most 256 distinct sources, distinct by the UTF-8 bytes of the source (two sources that differ only in Unicode normalisation are two entries); when a new source would exceed that bound, the least recently used handle SHALL be evicted.

#### Scenario: Repeated commands do not re-compile AppleScript

- **WHEN** the daemon gets the same source in two requests, as two consecutive `documents` commands send it
- **THEN** the source is compiled at most once — the second request reuses the cached `NSAppleScript` handle
- **AND** a script that names a result slot has a new name in every call, so it is compiled every time

##### Example: the same source again

- **GIVEN** a daemon that has served no request
- **WHEN** it runs the source `return 6 * 7` twice
- **THEN** its cache holds nothing before the first run and one handle after both, the first run compiles and the second does not, and each run answers 42

##### Example: a daemon that has just started

- **GIVEN** a daemon that has just started and has run no script
- **WHEN** `daemon.status` is asked, then `return 1` runs twice and `return 2` once
- **THEN** it counts no compiled script before, one after `return 1` ran once and twice, and two at the end

#### Scenario: Per-command latency stays below 100 ms median

- **WHEN** the daemon has warmed up and a client issues a `documents` command
- **THEN** the round-trip latency from client request send to client response receive is less than or equal to 100 ms at the 50th percentile on a reference Mac (M-series, Safari already running)

#### Scenario: Distinct sources beyond the bound

- **WHEN** the daemon has cached 256 distinct sources and compiles another
- **THEN** it SHALL evict the least recently used handle and keep the new one

---
### Requirement: Daemon subcommand group for lifecycle management

The CLI SHALL expose a `daemon` subcommand group with exactly four operations: `start`, `stop`, `status`, `logs`. `start` SHALL fork a detached daemon process, wait until the socket is accepting connections, and exit with status 0; if a live daemon already exists for the resolved `<NAME>`, `start` SHALL be a no-op that exits 0. `stop` SHALL send a shutdown request to the socket and wait for the daemon process to exit; if no daemon is running, `stop` SHALL be a no-op that exits 0. `status` SHALL print the daemon's pid, uptime, total served request count, count of pre-compiled scripts, and wall-clock timestamp of the last request. `logs` SHALL tail the daemon's log file.

#### Scenario: Start is idempotent

- **WHEN** the user runs `safari-browser daemon start` twice in a row
- **THEN** both invocations exit with status 0, and exactly one daemon process is running

#### Scenario: Stop is idempotent

- **WHEN** the user runs `safari-browser daemon stop` and no daemon is running
- **THEN** the invocation exits with status 0 without printing an error

#### Scenario: Status includes required fields

- **WHEN** the user runs `safari-browser daemon status` against a running daemon
- **THEN** the output includes, at minimum: pid, uptime, served request count, pre-compiled script count, and last request timestamp
- **AND** the count is the number of handles in the cache; reading it does not wait for a script that is running

##### Example: the number of compiled scripts

- **GIVEN** a daemon that has just started
- **WHEN** it has run `return 1`
- **THEN** its status says 1 pre-compiled script, and 2 after `return 2`
