## MODIFIED Requirements

### Requirement: Daemon uses pre-compiled NSAppleScript handles, not process warmth, for latency reduction

The daemon SHALL compile the AppleScript sources it receives into `NSAppleScript` objects held in memory, and SHALL run them through these cached handles rather than spawning an `osascript` subprocess per request. This holds for what goes through the daemon; a command that does not use it is not affected. That includes the sources the daemon makes itself while it runs an `exec` script. The daemon SHALL hold no scripts of its own beforehand: a source is compiled when it first arrives. The cache SHALL hold at most 256 distinct sources, distinct by the UTF-8 bytes of the source (two sources that differ only in Unicode normalisation are two entries); when a new source would exceed that bound, the least recently used handle SHALL be evicted.

#### Scenario: Repeated commands do not re-compile AppleScript

- **WHEN** the daemon gets the same source in two requests, as two consecutive `documents` commands send it
- **THEN** the source is compiled at most once — the second request reuses the cached `NSAppleScript` handle
- **AND** a script that names a result slot has a new name in every call, so it is compiled every time

##### Example: the same source again

- **GIVEN** a daemon that has served no request
- **WHEN** it runs the source `return 6 * 7` twice
- **THEN** its cache holds nothing before the first run and one handle after both, the first run compiles and the second does not, and each run answers 42

#### Scenario: Per-command latency stays below 100 ms median

- **WHEN** the daemon has warmed up and a client issues a `documents` command
- **THEN** the round-trip latency from client request send to client response receive is less than or equal to 100 ms at the 50th percentile on a reference Mac (M-series, Safari already running)

#### Scenario: Distinct sources beyond the bound

- **WHEN** the daemon has cached 256 distinct sources and compiles another
- **THEN** it SHALL evict the least recently used handle and keep the new one
