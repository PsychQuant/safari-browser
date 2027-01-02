# persistent-daemon Specification

## Purpose

TBD - created by archiving change 'persistent-daemon'. Update Purpose after archive.

## Requirements

### Requirement: Daemon mode is opt-in

The system SHALL NOT start a long-running daemon process as part of default CLI invocations. A daemon process SHALL be considered "enabled" for a given CLI invocation if and only if at least one of the following three signals holds: (a) the invocation carries the `--daemon` flag, (b) the environment variable `SAFARI_BROWSER_DAEMON` is set to `1`, or (c) a live daemon socket exists at the resolved namespace path and the owning daemon process is still running. When none of the three signals holds, CLI invocations MUST behave identically to the current stateless AppleScript path.

#### Scenario: Default invocation leaves no residual process

- **WHEN** the user runs `safari-browser documents` with neither flag nor env set, and no daemon socket pre-exists
- **THEN** the CLI process exits after completing the command and no `safari-browser` daemon process remains running

#### Scenario: Explicit flag opts in

- **WHEN** the user runs `safari-browser documents --daemon`
- **THEN** the CLI attempts to connect to the daemon socket, starting one if absent

#### Scenario: Live socket opts in without flag

- **WHEN** the user previously ran `safari-browser daemon start` and then runs `safari-browser documents` without any flag or env
- **THEN** the CLI detects the live daemon socket and routes through the daemon, without requiring the user to pass `--daemon` on every invocation


<!-- @trace
source: persistent-daemon
updated: 2026-04-25
code:
-->

---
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
### Requirement: IPC via Unix domain socket with JSON-lines protocol

The daemon SHALL listen on a Unix domain socket at the path `${TMPDIR:-/tmp}/safari-browser-<NAME>.sock`, where `<NAME>` is the namespace identifier. The wire format SHALL be newline-delimited JSON, one JSON object per line in each direction. Requests SHALL have the shape `{"method": string, "params": object, "requestId": number}`. Successful responses SHALL have `{"requestId": number, "result": object}`. Error responses SHALL have `{"requestId": number, "error": {"code": string, "message": string, "data": object}}`.

The server SHALL limit each complete encoded request line to 128 MiB (134,217,728 bytes), excluding its terminating LF and including all JSON envelope fields. It SHALL enforce the limit while reading, before parsing or dispatching the offending frame, and SHALL close that connection on excess without parsing a prefix to recover requestId or sending a new error envelope. This is a per-frame wire limit, not a process-memory ceiling. Previously completed frames on the same connection remain completed; the offending frame and later frames SHALL NOT be dispatched. Clients SHALL retain the existing post-send outcome-unknown and no-replay handling.

The server SHALL preserve coalesced request lines and accept a final in-limit JSON request terminated by true EOF for compatibility. EINTR SHALL retry the same unfinished frame; other read errors SHALL end the connection without treating a partial frame as EOF.

#### Scenario: Exact limit and excess requests

- **WHEN** an encoded request has exactly 134,217,728 bytes before LF
- **THEN** it is eligible for the normal JSON parsing and dispatch path
- **WHEN** the unfinished line contains one additional non-LF byte
- **THEN** the server closes the connection before parsing or dispatching that frame, without waiting for LF or EOF

#### Scenario: A rejected frame does not authorize skipping or replay

- **WHEN** a connection supplies a valid frame, an oversized frame, and another valid frame
- **THEN** only the first frame may be dispatched, the connection ends at the oversized frame, and the later frame is not processed
- **AND** a client that has transmitted request bytes keeps the outcome-unknown/no-replay classification after the connection closes

#### Scenario: EOF is distinct from a read error

- **WHEN** the peer half-closes after an in-limit final JSON object without LF
- **THEN** the server processes that final frame at most once
- **WHEN** reading an unfinished frame fails with an error other than EINTR
- **THEN** the server closes the connection without dispatching the incomplete frame

#### Scenario: Client can inspect the protocol with nc

- **WHEN** a developer runs `nc -U ${TMPDIR:-/tmp}/safari-browser-default.sock` and types a valid JSON request followed by a newline
- **THEN** the daemon responds with a single JSON line followed by a newline

#### Scenario: Request and response correlate by requestId

- **WHEN** a client sends two concurrent requests with `requestId` 1 and 2
- **THEN** each response carries the matching `requestId` so the client can pair replies without relying on order


<!-- @trace
source: persistent-daemon
updated: 2026-04-25
code:
-->

---
### Requirement: Namespace isolation via NAME

The daemon MUST namespace its socket, pid file, and log file by a `<NAME>` identifier chosen from the first non-empty of: the `--name` CLI flag, the `SAFARI_BROWSER_NAME` environment variable, or the literal string `default`. Two daemons running with different `<NAME>` values MUST NOT share any runtime state.

#### Scenario: Two agents with different NAMEs do not collide

- **WHEN** one shell runs `SAFARI_BROWSER_NAME=alpha safari-browser daemon start` and another runs `SAFARI_BROWSER_NAME=beta safari-browser daemon start`
- **THEN** two independent daemon processes exist with distinct socket, pid, and log file paths, and commands targeted at one `<NAME>` never reach the other


<!-- @trace
source: persistent-daemon
updated: 2026-04-25
code:
-->

---
### Requirement: No Safari state cache

The daemon MUST NOT cache any Safari-side state between requests, including but not limited to: window indices, tab indices, tab URLs, tab titles, current-tab-of-window pointers, and front-window index. The only data the daemon is permitted to hold across requests is: pre-compiled `NSAppleScript` object references, the incoming request queue, log buffers, and internal housekeeping counters (request count, last-activity timestamp).

#### Scenario: User closes a tab, daemon observes the new state on next request

- **WHEN** the user manually closes a Safari tab between daemon request N and request N+1
- **THEN** request N+1 re-queries Safari and observes the reduced tab list; the daemon MUST NOT return stale cached data referring to the closed tab

#### Scenario: User moves a tab across windows, daemon reflects new location

- **WHEN** the user drags a tab from window 1 to window 2 between requests
- **THEN** the next `--url` resolution finds the tab in window 2 and does not target its prior location in window 1


<!-- @trace
source: persistent-daemon
updated: 2026-04-25
code:
-->

---
### Requirement: Silent fallback to stateless path on daemon failure

The client SHALL fall back to the stateless path with a single stderr warning prefixed `[daemon fallback: <reason>]` only when no request bytes were transmitted, the handshake is incompatible, or the daemon rejects an unknown method before execution. Domain errors and handler errors SHALL propagate. After any request bytes were transmitted, timeout, EOF, malformed response, or mismatched requestId SHALL report an unknown execution outcome and MUST NOT automatically retry.

#### Scenario: Dead daemon does not break CLI
- **WHEN** connection to a stale daemon socket is refused before request transmission
- **THEN** the client prints a fallback warning and executes the stateless path.

#### Scenario: Domain errors are not treated as daemon failures
- **WHEN** the daemon reports ambiguousWindowMatch
- **THEN** the client surfaces the error without retrying.

#### Scenario: Lost response after a side effect
- **WHEN** a complete request was sent and the connection closes without a complete correlated response
- **THEN** the client reports an unknown outcome and does not execute the operation again.

---
### Requirement: Idle auto-shutdown

The daemon SHALL track the wall-clock timestamp of the most recent request arrival and SHALL exit cleanly (releasing its socket and pid file) when the time since that timestamp equals or exceeds the configured idle timeout. The idle timeout SHALL be configurable via the `SAFARI_BROWSER_DAEMON_IDLE_TIMEOUT` environment variable, interpreted as an integer number of seconds, clamped to the inclusive range `[60, 3600]`. The default timeout SHALL be 600 seconds (10 minutes).

#### Scenario: Unused daemon exits after 10 minutes

- **WHEN** a daemon receives its last request at time T, no further requests arrive, and the default timeout applies
- **THEN** the daemon process exits no later than T + 600 seconds, removes its socket file, and removes its pid file

#### Scenario: Timeout below minimum is clamped

- **WHEN** the daemon starts with `SAFARI_BROWSER_DAEMON_IDLE_TIMEOUT=10`
- **THEN** the effective timeout is 60 seconds, not 10

#### Scenario: Timeout above maximum is clamped

- **WHEN** the daemon starts with `SAFARI_BROWSER_DAEMON_IDLE_TIMEOUT=99999`
- **THEN** the effective timeout is 3600 seconds, not 99999


<!-- @trace
source: persistent-daemon
updated: 2026-04-25
code:
-->

---
### Requirement: Version handshake refuses mismatched client

Upon each new client connection, the daemon SHALL send a handshake message containing its build identifier: the version stamped into the binary and, since #320, the `LC_UUID` of the running binary (`image`, 32 lowercase hexadecimal digits, read from the image in memory, because `self-update` replaces the file while old processes run). The binary is the program itself, not a library that `DYLD_INSERT_LIBRARIES` has loaded before it. The client SHALL compare it with its own identifier. When both sides name their binary, they SHALL match exactly when it is the same one, whatever the stamps say. When a side does not (a daemon or a client from before #320, a binary whose `LC_UUID` cannot be read, or one of the variables below set), they SHALL match when the stamps are the same and neither is dirty. The field was added to the handshake and nothing was taken from it, so a client from #304 on can still decode it; an `image` in any other form SHALL make the handshake invalid. When they do not match, the client SHALL NOT send the request and SHALL invoke the stateless fallback path with a `[daemon fallback: remote versionMismatch: daemon <identifier>, client <identifier>]` stderr warning. The comparison happens in the client only; the daemon is not told the client's identifier. Exactly two methods are exempt, because they do not depend on the build: a client SHALL send `daemon.shutdown` and `daemon.status` whatever the identifiers, as long as the handshake decodes, so its `daemon stop` and `daemon status` reach a daemon of any build; `daemon status` SHALL then add a stderr note that names both identifiers and says what is wrong (another build; a dirty daemon that does not name its binary; or a dirty CLI that does not, which runs every command stateless except these two), and when the stamps of the two are the same, this note and the warning above SHALL add the first eight digits of each `image`, and SHALL keep its stdout unchanged. The exemption is a closed list: a lifecycle method added to the daemon later is not exempt until it is added to the list. Clients from before #304 do not have the exemption, so they cannot stop or query a newer stamped daemon (a newer unstamped daemon announces the same identifier they do, and matches): stop it with a newer binary, or let it reach its idle timeout (a refused connection sends no request and does not reset the idle timer).

The build identifier SHALL come from the build version stamped into the binary (`git describe --tags --match 'v[0-9]*' --always --dirty`, see `cli-version`), read from the right: a trailing `-dirty` SHALL set the dirty flag; then `<tag>-N-g<hash>` (hash of 4 to 64 lowercase hex digits) SHALL map to semver `<tag>` without its leading `v` and commit `<hash>`; a bare hash SHALL map to semver `0.0.0` and that hash; any other stamp is the tag itself and SHALL map to semver `<tag>` without its leading `v` and commit `<tag>` (so `v2.7.0` → `2.7.0`, `v2.7.0`; `v2.8.0-rc1` → `2.8.0-rc1`, `v2.8.0-rc1`). All of these SHALL carry vendor `git`. Only an unstamped build (`unknown`) SHALL keep the identifier `1.0.0`, `unknown`, not dirty, vendor `source`; no other stamp SHALL fall back to it. Each of `SAFARI_BROWSER_BUILD_SEMVER`, `SAFARI_BROWSER_BUILD_COMMIT`, `SAFARI_BROWSER_BUILD_DIRTY` (`1` sets the flag, `0` clears it, any other value leaves it as the stamp says) and `SAFARI_BROWSER_BUILD_VENDOR` (an unknown value means `source`) that is set to a non-empty value SHALL override its own field only, and SHALL leave `image` out, because with it the binary would decide and the variable would do nothing. A `SAFARI_BROWSER_BUILD_DIRTY` other than `1` and `0` overrides nothing and SHALL NOT leave it out. (#304: before this, nothing set the variables, every build identified as `1.0.0+unknown(source)`, and an old daemon silently served a new CLI.)

Limits: two builds of the same source can get different `LC_UUID`s, and a Universal binary has one for each architecture, so a client under Rosetta and an arm64 daemon of the same file do not match: the command then runs stateless, which is slower and never wrong. What follows is about the stamp, so it holds where a side does not name its binary. All unstamped builds (a plain `swift build` such as `make build-debug`, a source tree without `.git`) share one stamp, and are not dirty unless `SAFARI_BROWSER_BUILD_DIRTY` is `1` or a stamp left behind (see below) is dirty, so the scenarios below do not detect a change between two of them. Every build from before #304, stamped or not, announces that same unstamped identifier, so it matches an unstamped build from after #304 in both directions (an old stamped daemon can serve a new `swift build` CLI with old code). Builds with the same stamp also share one identifier when they differ in what the stamp does not record: a stamp left in `BuildVersion.swift` by a stamping run killed with SIGKILL is carried by later unstamped builds until the next `make build`, or a target built on it, puts the placeholder back first (#281; `make release-signed` refuses such a tree instead), and dependency versions (`Package.resolved` is not tracked) and the toolchain are not part of it. For stamped builds, the dirty flag is that of `git describe --dirty`: it is set by any change to a tracked file anywhere in the working tree, including files that are not compiled, and it is not set by untracked source files.

#### Scenario: Two different builds mismatch

- **WHEN** a daemon stamped `v2.7.0-2-gbfc830c` receives a connection from a client stamped `v2.7.0` (or from a client of any other commit)
- **THEN** the identifiers differ, the client sends nothing, prints `[daemon fallback: remote versionMismatch: daemon 2.7.0+bfc830c(git), client 2.7.0+v2.7.0(git)]` and runs the command stateless

#### Scenario: The binary decides when both sides name it

- **WHEN** a client connects to a daemon and both handshakes name their binary
- **THEN** the client sends its request exactly when it is the same binary

##### Example: which builds match

| Daemon | Client | Match |
| ------ | ------ | ----- |
| binary A, dirty | binary A, dirty | yes |
| binary A, commit `abc1234` | binary A, commit `def5678` | yes |
| binary A, commit `abc1234` | binary B, commit `abc1234` | no |
| no binary named, commit `abc1234` | binary A, commit `abc1234` | yes |
| no binary named, dirty | binary A, dirty | no |
| binary A, commit `abc1234` | no binary named, commit `def5678` | no |

##### Example: what the handshake carries

- **GIVEN** a build whose `LC_UUID` is `a1a1…a1`
- **WHEN** it sends its handshake
- **THEN** `version` has `semver`, `commit`, `dirty`, `vendor` and `image`, and without an image it has the first four
- **AND** an `image` that is empty, longer, in capitals, a number or `null` makes the handshake invalid

##### Example: where the image comes from

- **GIVEN** no variable that overrides the stamp, or an empty one, whichever of the four it is
- **WHEN** the identifier is made
- **THEN** it has the `LC_UUID` of the running binary
- **AND** with any of the four variables set, `SAFARI_BROWSER_BUILD_DIRTY` to `1` or `0`, or an `LC_UUID` that cannot be read, it has none

##### Example: a library loaded first

- **GIVEN** `DYLD_INSERT_LIBRARIES` with a library of the system, and a build that macOS lets it be loaded into
- **WHEN** the program names its binary
- **THEN** it is the `LC_UUID` of the program's file, not that of the library

##### Example: a file that was replaced

- **GIVEN** a daemon that runs and has had no client yet
- **WHEN** another binary is put in the place of its file, and then the first client connects
- **THEN** the handshake has the `LC_UUID` of the binary that runs, not that of the file

##### Example: what the warning says

- **GIVEN** a daemon and a CLI of one stamp and two binaries
- **WHEN** `js` is sent to it
- **THEN** nothing is sent, and the warning has the first eight digits of both binaries
- **AND** when the stamps differ, nothing is sent either, and the digits are left out

##### Example: what the note says

- **GIVEN** a daemon and a CLI of one dirty stamp and two binaries
- **WHEN** the user runs `safari-browser daemon status`
- **THEN** the note names both binaries, calls the daemon another build and says to restart it, because then they match
- **AND** when the stamps differ, the digits of the binaries are left out

#### Scenario: Two prerelease builds mismatch

- **WHEN** a daemon stamped `v2.8.0-rc1` receives a connection from a client stamped `v2.8.0-rc2`, or from a client stamped `v2.8.0-rc1-3-gabc1234`
- **THEN** the identifiers differ and the client falls back to stateless

#### Scenario: Lifecycle requests cross a build mismatch

- **WHEN** a client that includes #304 runs `safari-browser daemon stop` or `safari-browser daemon status` against a daemon of another build
- **THEN** the client sends `daemon.shutdown` or `daemon.status` anyway, the daemon stops or reports its status, and `daemon status` also prints a stderr note naming both identifiers

#### Scenario: An older client cannot stop a newer stamped daemon

- **WHEN** a client from before #304 runs `safari-browser daemon stop` against a stamped daemon that includes #304
- **THEN** that client refuses before sending, and the daemon keeps running until a client that includes #304 stops it or its idle timeout ends it

#### Scenario: Upgrading CLI while old daemon runs

- **WHEN** the user upgrades the `safari-browser` binary, to a clean stamped build that includes #304, while a daemon from the prior version is still running
- **THEN** the first command from the new binary gets a version mismatch, falls back to stateless, and the user can run `safari-browser daemon stop` followed by `safari-browser daemon start` to bring the daemon up to date


<!-- @trace
source: persistent-daemon
updated: 2026-04-25
code:
-->

---
### Requirement: Daemon subcommand group for lifecycle management

The CLI SHALL expose a `daemon` subcommand group with exactly four operations: `start`, `stop`, `status`, `logs`. `start` SHALL fork a detached daemon process, wait until the socket is accepting connections, and exit with status 0; if a live daemon already exists for the resolved `<NAME>`, `start` SHALL be a no-op that exits 0. `stop` SHALL send a shutdown request to the socket and wait for the daemon process to exit; if no daemon is running, `stop` SHALL be a no-op that exits 0. `status` SHALL print the daemon's pid, uptime, total served request count, count of pre-compiled scripts, and wall-clock timestamp of the last request, with its offset from UTC. A request for the status SHALL NOT count as the last request, which it would always be; when there was no other, `status` SHALL say `none`, and when the daemon does not send the time, because it is of an older version, SHALL say that it is not known. `logs` SHALL print the daemon's log file, and say that there is none when there is none.

`logs --tail N` SHALL print only the last N lines, and read the file from its end, in blocks, no further back than it needs. N is a whole number from 0 to 9223372036854775807; 0 prints nothing, and a number above the lines of the file prints them all. Another value is a usage error, and nothing is read. A line is the bytes up to and with a line feed; the bytes behind the last line feed are a line as well, without one, and an empty line counts. What is printed SHALL be these bytes unchanged. The end of the file is the one it had when it was opened: what the daemon writes after that is not printed, and a file that was put in its place is not read.

When the lines to print hold bytes that are not valid UTF-8, `--tail` SHALL fail and print none of them; such bytes in the lines before SHALL NOT matter. Like `logs` alone, and like the daemon that writes there, `--tail` SHALL follow a symbolic link at the place of the log. What is not a regular file, a link to it included, SHALL be refused.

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

##### Example: the last request

- **GIVEN** a daemon that was only asked for its status
- **WHEN** it runs a script at time T, and is asked for its status twice after that
- **THEN** it has no last request before the script, and T is its last request in both answers

##### Example: what the command prints

- **GIVEN** a daemon named `work` that has just started
- **WHEN** `daemon status --name work` runs, then a script, then `daemon status --name work` again
- **THEN** the line `last request:` says `none` the first time, and the time of the script the second time

#### Scenario: The last lines of the log

- **WHEN** the user runs `safari-browser daemon logs --tail N`
- **THEN** the last N lines of the log are printed as they are in the file

##### Example: which lines

| Log | N | Printed |
| --- | - | ------- |
| `first\n\nlast\n` | 0 | nothing |
| `first\n\nlast\n` | 1 | `last\n` |
| `first\n\nlast\n` | 2 | `\nlast\n` |
| `first\n\nlast` | 1 | `last` |
| `first\n\nlast` | 9223372036854775807 | `first\n\nlast` |
| empty | 1 | nothing |

##### Example: values that are refused

- **WHEN** N is `-1`, `9223372036854775808`, `1.5` or `x`
- **THEN** the command line is refused

##### Example: the log grows and is replaced

- **GIVEN** a log `one\n` that a daemon has open
- **WHEN** it writes `second\n`, and then the file is renamed, a new one with `new` is put in its place, and the daemon writes `old writer\n`
- **THEN** `--tail 1` prints `second\n` after the first write, and `new` at the end

##### Example: a link at the place of the log

- **GIVEN** a symbolic link at the place of the log, through which the daemon wrote `one\n` and `two\n`
- **WHEN** `--tail 1` reads it
- **THEN** it prints `two\n`

##### Example: not a regular file

- **WHEN** a folder, a named pipe or `/dev/null` is at the place of the log, or a link to one
- **THEN** `--tail 1` fails at once

##### Example: bytes that are not valid UTF-8

- **GIVEN** a log of the line FF and the line `two`
- **WHEN** `--tail 1` and `--tail 2` read it
- **THEN** the first prints `two\n`, and the second fails


<!-- @trace
source: fix-pr-720-review
updated: 2027-01-02
code:
  - Sources/SafariBrowser/Daemon/DaemonLog.swift
  - Tests/SafariBrowserTests/DaemonWorkTests.swift
  - Tests/SafariBrowserTests/LoggedRequest.swift
  - Tests/SafariBrowserTests/DaemonLogOutcomeFormatTests.swift
  - Tests/SafariBrowserTests/DaemonLogRedactionTests.swift
  - Sources/SafariBrowser/Daemon/LogTail.swift
  - Tests/SafariBrowserTests/DaemonLogAddressTests.swift
-->

---
### Requirement: Phase 1 command coverage

The initial daemon implementation SHALL serve at least the following commands through the daemon path when daemon mode is enabled: `snapshot`, `click`, `fill`, `type`, `press`, `js`, `documents`, `get url`, `get title`, `wait`, `storage`. Commands outside this list MAY bypass the daemon and invoke the stateless path even when daemon mode is enabled.

#### Scenario: Phase 1 command uses the daemon

- **WHEN** daemon mode is enabled and the user runs `safari-browser snapshot --url plaud`
- **THEN** the request is served by the daemon process, not by spawning `osascript` from the CLI invocation

#### Scenario: Non-Phase-1 command still works without daemon coverage

- **WHEN** daemon mode is enabled and the user runs `safari-browser screenshot --url plaud`
- **THEN** the command completes successfully by routing through the stateless path, without requiring daemon coverage


<!-- @trace
source: persistent-daemon
updated: 2026-04-25
code:
-->

---
### Requirement: Socket and pid file permissions

The daemon SHALL constrain filesystem permissions on its socket file and pid file to prevent cross-UID access. Specifically:

1. The directory containing the socket and pid file SHALL be per-user private. When `$TMPDIR` is set (macOS's `/var/folders/.../T/` default), the daemon SHALL use `${TMPDIR}/safari-browser-<NAME>.sock`. When `$TMPDIR` is unset, the daemon SHALL refuse to start and require `--socket-dir <path>` to be passed explicitly. Silent fallback to the world-writable `/tmp` SHALL NOT occur.
2. After bind, the socket file permissions SHALL be `0600` (owner read/write only), achieved via `umask(0077)` before bind or `fchmod(fd, 0600)` after.
3. The pid file SHALL be written with `O_CREAT | O_WRONLY | O_TRUNC` and mode `0600` using `open(2)` directly, not via `FileManager` (which ignores umask on some paths).
4. On start, the daemon SHALL stat the containing directory and refuse to start if the world-writable bit is set, unless `--allow-unsafe-socket-dir` is explicitly passed to override.

#### Scenario: TMPDIR set binds with 0600 socket

- **WHEN** `$TMPDIR=/var/folders/xx/T/` (a per-user private directory) and the daemon starts
- **THEN** the socket file at `${TMPDIR}/safari-browser-default.sock` exists with mode `0600` and is owned by the invoking user

#### Scenario: TMPDIR unset refuses to start

- **WHEN** `$TMPDIR` is unset and no `--socket-dir` is passed
- **THEN** `safari-browser daemon start` exits non-zero with stderr explaining that `$TMPDIR` must be set OR `--socket-dir <path>` passed; the daemon SHALL NOT bind to `/tmp/` silently

#### Scenario: World-writable socket-dir refused

- **WHEN** the caller passes `--socket-dir /tmp` without `--allow-unsafe-socket-dir`
- **THEN** the daemon refuses to start with stderr explaining the world-writable directory risk

#### Scenario: Other-uid cannot connect to 0600 socket

- **WHEN** user A starts the daemon in `$TMPDIR` and user B (different uid, same host) attempts `nc -U <user-A-socket-path>`
- **THEN** the connect attempt fails with `EACCES`; user B cannot drive user A's Safari via the daemon


<!-- @trace
source: persistent-daemon
updated: 2026-04-25
code:
-->

---
### Requirement: IPC trust model — filesystem permissions only

The daemon SHALL rely on filesystem permissions as its sole authentication mechanism for incoming requests. Specifically:

1. The daemon SHALL NOT perform any caller-identity check, capability handshake, or secret exchange beyond the OS-enforced filesystem permissions on the socket file defined by the Socket and pid file permissions requirement. The `capabilities` list of the requirement "Daemon announces its capabilities in the handshake" is not such a handshake: it lists daemon features, is not caller authentication and authorizes nothing (safari-browser#379).
2. The daemon MUST NOT expose its IPC interface over TCP, UDP, WebSocket, HTTP, Unix abstract-namespace sockets, or any transport other than the filesystem-backed Unix domain socket.
3. Any future proposal to add network-accessible transports (SSH forwarding, TLS tunnel, etc.) SHALL first require a separate authentication design approved via `/spectra-propose`; the current spec SHALL treat network exposure as out-of-scope and blocking at the implementation level.
4. The client SHALL ask the system for the user at the other end of the socket before it reads or writes a byte, and SHALL NOT talk to one of another user (#379): without `TMPDIR` it looks for the socket in `/tmp`, where anyone can put one. It SHALL then run the command without the daemon, as when there is no socket. This is the system's answer about a process, not a check that the daemon makes of its caller.

#### Scenario: A socket of another user

- **WHEN** the socket that the client finds belongs to a process of another user
- **THEN** the client sends nothing and runs the command without the daemon

##### Example: what the CLI does

- **GIVEN** a live daemon whose user is not the one that the client expects
- **WHEN** the client asks it
- **THEN** the request fails with "the socket belongs to another user" before anything is sent, and the command falls back

##### Example: nothing is sent

- **GIVEN** a socket that greets as a daemon and counts the bytes that it gets
- **WHEN** the client asks it, once as the user of that socket and once as another one
- **THEN** it gets the request the first time, and nothing the second time

#### Scenario: TCP binding attempt rejected

- **WHEN** an operator tries to start the daemon with a hypothetical `--listen-tcp :9999` option
- **THEN** the CLI rejects the option at parse time; no such option exists in the spec and none SHALL be added without a separate network-auth proposal

#### Scenario: Unix abstract namespace rejected

- **WHEN** an operator attempts to bind on `@safari-browser-default` (Linux abstract namespace) via `--socket-path`
- **THEN** the daemon rejects the path; only filesystem-backed paths are permitted, because abstract sockets bypass the filesystem permission model that this spec relies on


<!-- @trace
source: persistent-daemon
updated: 2026-04-25
code:
-->

---
### Requirement: Daemon log redaction

The daemon SHALL redact or truncate sensitive payloads in its log file at `${TMPDIR:-${_refuse_per_permissions_requirement}}/safari-browser-<NAME>.log`. Specifically:

1. For `applescript.execute` / `Safari.js` / any method whose params include arbitrary user-provided code or text, the `params.code` / `params.source` field SHALL be replaced with the literal string `<redacted N bytes>` in the log (where N is the original byte length). The raw code SHALL NEVER be written to the log. For `exec.runScript`, the request is logged whether or not the handler accepts it, so the replacement SHALL apply to every value of a step under a key other than `cmd`, `var` and `onError`, whatever its type (a string by its byte count, a number, a boolean or null by the bare marker, an array or object element by element), and to a `steps` value, or a step, that is not the expected shape, whole: a step carries what a person typed (`fill`, `type`, `storage ... set`), a stored value, the code of a `js` step, or the literals of an `if` expression, and a typo'd key or an `args` that is not an array must not turn a password into a logged value. The step's command name, its `var` name and its `onError` value, and the envelope's `targetArgs`, SHALL be kept, since they show which step failed (a `--url` inside a step's own `args` is redacted with the rest).
2. For methods whose `result` returns DOM content, cookies, storage values, page source, or text extraction, the result SHALL be truncated to at most 256 bytes in the log with a trailing `…(truncated)` marker. Metadata about the result (byte count, content type) MAY be logged in full. For `exec.runScript`, whose result carries what each step returned and error messages that can quote a selector or typed text, each step's `value` and `error.message` SHALL be replaced by their size (`<redacted N bytes>`) instead; the step number, status, variable name, skip reason and error code SHALL be kept, and a result that is not that shape SHALL be replaced whole. A result of any method that is not valid JSON SHALL be replaced by its size.
   An address in a result, and in what is left of the params (the target of `exec.runScript`, for example), SHALL lose its query, fragment, credentials and path parameters, each replaced by `…` (#230), and for a result that SHALL happen before it is cut, because credentials that are cut in two are not known for what they are. An address is a scheme followed by a colon and two slashes, up to the next white space, control character (below U+0020, or U+007F), double quote or angle bracket, or to a `data:` or `javascript:` before that. A backslash counts as a slash, because JSON can write `https:\/\/`; so `x:\\srv\share?a` is shortened as well, and in `file:///a@b.pdf` the text before the `@` reads as credentials (see document-targeting). `data:` or `javascript:` with something behind it is an address up to the end of the line, because what follows can hold white space, quotes and angle brackets; when a double quote stands right before it, it ends at the next double quote that no backslash stands before. It can stand right behind other text, such as a comma, a bracket or a line break as JSON writes it (`\n`), but not behind an ASCII letter, or behind a digit, `+`, `-` or `.` that follows one: `metadata:x` is text. `data:` with white space, a double quote or an angle bracket behind it (`data: none`) is text; a single quote does not make it one, because it can begin what the address holds. Of a long result only the start SHALL be searched, 65,536 characters (Unicode scalars) and what follows them up to the next character that ends an address, and what is behind that SHALL NOT be logged, also when the start is far below the limit once its addresses are shortened. A large result is read back in pieces, each a request of its own: a piece after the first can begin in the middle of an address and SHALL be replaced by its size (`<redacted N bytes>`). The visibility of the tabs in front, which `documents --json` asks for, is no such piece, whatever the ids of the windows are. The scheme, host and path SHALL NOT be shortened for their length; only the limit of 256 bytes applies to them. An address without a scheme (`/p?token=…`) or without the slashes (`about:blank#…`, `mailto:…`), and a secret that is part of a path, are not told from other text and stay. The `error` field of a line is not touched: it can have the address that the caller gave (`--url-exact …`) as it is, and an error of a script can quote a piece of the code in the `result`. A message inside a result (`errorKind` and `message` of `applescript.execute`) loses the same parts of an address as any other result, and nothing else is taken from it but by the limit. What the caller receives SHALL NOT change.
3. Metadata about every request SHALL be preserved in the log: method name, `requestId`, client-visible error codes, wall-clock timestamps, and duration. This metadata SHALL NOT be redacted because it is the primary debugging surface.
4. An operator-controlled environment variable `SAFARI_BROWSER_DAEMON_LOG_FULL=1` MAY disable redaction for local-debugging sessions. When disabled, the daemon SHALL emit a single startup warning line to stderr stating that sensitive content is being logged verbatim.

#### Scenario: js reading cookies does not leak into log

- **WHEN** the daemon serves `safari-browser js "document.cookie" --daemon` and the result is a 512-byte cookie string
- **THEN** the log contains the method, requestId, duration, result-byte-count, and the first 256 bytes of the result with `…(truncated)` appended; it SHALL NOT contain the full 512-byte cookie

#### Scenario: An address in the log has no query

- **WHEN** a request whose result or target holds an address is logged without `SAFARI_BROWSER_DAEMON_LOG_FULL=1`
- **THEN** the `params` and the `result` of its line have the scheme, the host and the path of the address, and nothing of its query, fragment or credentials

##### Example: what the result of a request keeps

| Result | In the log |
| ------ | ---------- |
| `https://h.example/p?sig=SECRET` | `https://h.example/p?…` |
| `https://h.example/p#token=SECRET` | `https://h.example/p#…` |
| `https://me:SECRET@h.example/p` | `https://…@h.example/p` |
| `data:text/html,SECRET` | `data:…` |
| `data:text/html,<p title='a'>SECRET</p>` | `data:…` |
| `data:text/html,<input value="SECRET"> SECRET` | `data:…` |
| `data:text/html,SECRET` and a second line `end` | `data:…` and the second line |
| `javascript:go('SECRET')` | `javascript:…` |
| `JavaScript:go("a","SECRET")` | `JavaScript:…` |
| `javascript: go('SECRET')` | `javascript:…` |
| `{data:'SECRET', id: 7}` | `{data:…` |
| `https://a.example/x,javascript:login('SECRET')` | `https://a.example/x,javascript:…` |
| `{"a":"x\ndata:text/plain,SECRET"}` | `{"a":"x\ndata:…` |
| `https://h.example/metadata:x and x-data:y` | the same |
| `<a href=https://h.example/p?x=SECRET>text</a>` | `<a href=https://h.example/p?…>text</a>` |
| `https://h.example/p?x=SECRET<br>text` | `https://h.example/p?…<br>text` |
| `{"next":"https:\/\/h.example\/p?sig=SECRET","n":1}` | `{"next":"https:\/\/h.example\/p?…","n":1}` |
| `x:\\srv\share?SECRET rest` | `x:\\srv\share?… rest` |
| `https://h.example/p?a=SECRET`, U+3000 or U+00A0, `hello` | `https://h.example/p?…`, that character and `hello` |
| `https://h.example/p?a=SECRET`, U+007F, `hello` | `https://h.example/p?…\x7Fhello` |
| `https://h.example/` with a folder name of 200 characters and `/report.pdf` | the same |
| `Can't open https://h.example/p?page=SECRET (-1728)` | `Can't open https://h.example/p?… (-1728)` |
| a list of windows with `"https://a.example/x?k=SECRET"` in it | the same list with `"https://a.example/x?…"` |
| `plain text, 3:4, data: none` | the same |

##### Example: the message of a failed request

- **GIVEN** a result with the `errorKind` `executeFailed` and the `message` `Can't open https://h.example/p?page=SECRET (-1728)`
- **WHEN** it is logged
- **THEN** the message is `Can't open https://h.example/p?… (-1728)`, and the kind stays

##### Example: an address at the limit

- **GIVEN** a result with an address whose credentials lie across its 256th byte, or across the place up to which a long result is searched for addresses
- **WHEN** it is logged
- **THEN** no part of the credentials is in the log

##### Example: a large result that is read back in pieces

- **GIVEN** a result above 262,144 UTF-16 units, whose second piece begins with `f.pdf?X-Amz-Signature=SECRET`
- **WHEN** the two pieces are logged
- **THEN** the first one is logged as any result is, and of the second one the log has the size
- **AND** the answer `300000:visible`, U+001D, `https://h.example/p?sig=SECRET` and U+001E, about the tab in front of window 300000, keeps its scheme, host and path

##### Example: the target of a request

- **GIVEN** an `exec.runScript` request with `--url-exact https://h.example/p?sig=SECRET`
- **WHEN** it is logged
- **THEN** the log names `--url-exact` and the host, and not `SECRET`

##### Example: a request through the socket

- **GIVEN** a daemon whose `applescript.execute` answers `https://h.example/p?sig=SECRET`
- **WHEN** a client asks it
- **THEN** the client gets the whole address, and the line in the log does not have `SECRET`

#### Scenario: AppleScript compile errors stay visible

- **WHEN** the daemon serves `applescript.execute` with a malformed source and the result is a compile error
- **THEN** the error code and message are logged, because error metadata aids debugging; of the message only the parts of an address that the list above names are taken away, and what is beyond the limit of 256 bytes

#### Scenario: LOG_FULL opt-out emits warning

- **WHEN** the daemon starts with `SAFARI_BROWSER_DAEMON_LOG_FULL=1`
- **THEN** stderr shows a single line warning that redaction is disabled; subsequent log entries contain un-truncated params and results

#### Scenario: A result that is not JSON

- **WHEN** the result of a request is not valid JSON
- **THEN** the log holds its size and nothing of its text

##### Example: a result that is not JSON

- **GIVEN** the result `s3cr3t {`, 8 bytes, of `applescript.execute`, of `exec.runScript` or of another method
- **WHEN** the request is logged
- **THEN** the line holds `<redacted 8 bytes` and does not hold `s3cr3t`

#### Scenario: a malformed exec step does not leak into the log

- **WHEN** the daemon is sent an `exec.runScript` request with a step `{"cmd":"fill","arg":["#pw","hunter2"]}` (a typo'd key) or `{"cmd":"fill","args":"hunter2"}` or a step that is a bare string, and rejects it
- **THEN** the log entry for the request SHALL NOT contain `hunter2` or `#pw`

#### Scenario: an exec script's results are redacted in the log

- **WHEN** an `exec.runScript` request returns a step with `value` `s3cr3t-token` and a failing step whose error message quotes the selector `#password`
- **THEN** the log SHALL contain the step numbers, the statuses and the error code, and SHALL NOT contain `s3cr3t-token` or `#password`

#### Scenario: an exec script's typed text does not leak into the log

- **WHEN** the daemon serves an `exec.runScript` request whose steps are `fill "#password" "hunter2"` and `storage local set token "s3cr3t"`
- **THEN** the log contains the method, the step command names and the target arguments, and `<redacted 7 bytes>` and `<redacted 6 bytes>` in place of the arguments; it SHALL NOT contain `hunter2` or `s3cr3t`


<!-- @trace
source: fix-pr-720-review
updated: 2027-01-02
code:
  - Sources/SafariBrowser/Daemon/DaemonLog.swift
  - Tests/SafariBrowserTests/DaemonWorkTests.swift
  - Tests/SafariBrowserTests/LoggedRequest.swift
  - Tests/SafariBrowserTests/DaemonLogOutcomeFormatTests.swift
  - Tests/SafariBrowserTests/DaemonLogRedactionTests.swift
  - Sources/SafariBrowser/Daemon/LogTail.swift
  - Tests/SafariBrowserTests/DaemonLogAddressTests.swift
-->

---
### Requirement: Stale-pid file liveness detection

The `daemon start` command SHALL use more than a `kill(-0, pid)` probe to determine whether a prior daemon is still running before declaring "already running" or overwriting the pid file. Specifically:

1. The pid file SHALL record three fields: `(pid, executable_absolute_path, boot_timestamp_unix_seconds)`. The executable path SHALL be obtained from `_NSGetExecutablePath()` on the writing side. The boot timestamp SHALL be the daemon's own start time in seconds since epoch.
2. The liveness check SHALL:
   a. Read the stored `(pid, executable_path, boot_timestamp)` triple.
   b. Send `kill(pid, 0)` — if it returns `ESRCH` the stored pid has no live process, treat as stale.
   c. Query the target process's executable path via `proc_pidpath(pid, …)` on Darwin; if it does not match `executable_path`, treat as stale (pid was recycled to an unrelated process).
   d. Query the target process's start time via `proc_pidinfo(pid, PROC_PIDTBSDINFO, …)` on Darwin; if it does not match `boot_timestamp` within ±2 seconds, treat as stale.
3. Stale detection SHALL cause the pid file to be overwritten with the new daemon's details; no error SHALL be raised. Non-stale detection (all three checks match) SHALL cause `start` to exit 0 as a no-op (idempotent per the lifecycle requirement).

#### Scenario: Recycled pid not treated as live

- **WHEN** the daemon crashed at pid 12345 leaving a stale pid file, and the OS has since recycled pid 12345 to an unrelated `ruby` process
- **THEN** `daemon start` reads the pid file, observes `proc_pidpath(12345) == /usr/bin/ruby` (not matching the recorded `safari-browser` executable), treats the pid file as stale, overwrites it, and starts a fresh daemon

#### Scenario: Live daemon from same binary is detected

- **WHEN** a daemon is genuinely running at pid 12345 from the same binary path and boot timestamp recorded in the pid file
- **THEN** `daemon start` confirms all three liveness fields and exits 0 as a no-op; only one daemon runs

#### Scenario: Start-time mismatch treated as stale

- **WHEN** the pid file records `(12345, /path/to/safari-browser, 1700000000)` but `proc_pidinfo(12345)` reports start time `1700100000` (later reboot recycled pid + binary path coincidence)
- **THEN** the start-time delta exceeds the ±2s tolerance, pid file is treated as stale, overwritten, and a fresh daemon starts


<!-- @trace
source: persistent-daemon
updated: 2026-04-25
code:
-->

---
### Requirement: Version handshake treats dirty builds as always-mismatched

The build identifier compared during client/daemon handshake (see Requirement: Version handshake refuses mismatched client) SHALL include a `dirty` boolean flag that is `true` when the stamped build version ends in `-dirty` (that is, `git describe --dirty` saw a change to a tracked file in the working tree) and `false` otherwise, unless `SAFARI_BROWSER_BUILD_DIRTY` is `1` or `0`. When both sides name their binary (`image`), the binary alone decides (see Requirement: Version handshake refuses mismatched client), and nothing in this requirement applies. When a side does not name its binary, the handshake SHALL compare as **mismatched** whenever either side has `dirty=true`, even if the commit hashes are byte-identical, so a stamped developer rebuild (`make build` or `make install` from a changed tree) never reuses a potentially-stale pre-compiled script cache. An unstamped `swift build` is not dirty unless `SAFARI_BROWSER_BUILD_DIRTY` is `1` or a dirty stamp was left behind (see the limits above), so this does not cover it.

When a binary is built without git metadata (tarball install, Homebrew bottle, `swift build` from an untracked source tree, Nix build), the identifier SHALL include a `vendor:<vendor-id>` tag (e.g., `vendor:homebrew`, `vendor:tarball`, `vendor:unknown`). When a side does not name its binary, vendor-built binaries with identical `(version, vendor, commit_or_nil)` SHALL compare as matched, and client and daemon with differing vendor tags SHALL compare as mismatched.

#### Scenario: Dirty client always mismatches clean daemon

- **WHEN** the daemon was built from a clean git tree at commit `abc1234` and the client was just rebuilt with uncommitted changes (same commit `abc1234`, dirty flag true)
- **THEN** the handshake reports mismatch, by the binary when both name it and by the dirty flag when one does not, and the client falls back to stateless with the `remote versionMismatch` warning; `daemon stop` still stops the daemon

##### Example: a dirty build and the daemon it started

- **GIVEN** a daemon and a client of one dirty build
- **WHEN** they compare
- **THEN** they match when both name their binary
- **AND** they do not when one of them does not, for instance because `SAFARI_BROWSER_BUILD_DIRTY` is `1`

#### Scenario: Homebrew bottle and source build mismatch

- **WHEN** the user upgrades `safari-browser` via Homebrew (vendor:homebrew, commit `def5678`) while a source-built daemon is still running (vendor:source, commit `def5678`)
- **THEN** they do not match: they are two binaries, and where one does not name its binary the vendor tag differs, same as a commit mismatch

#### Scenario: Two Homebrew bottles of same version compare equal

- **WHEN** both daemon and client are the same Homebrew bottle of `safari-browser` 2.7.0 (same commit, same vendor, same bottle rebuild count)
- **THEN** the handshake reports matched and the client uses the daemon path


<!-- @trace
source: persistent-daemon
updated: 2026-04-25
code:
-->

---
### Requirement: Lifecycle commands bypass the main-request actor

The daemon SHALL serve `daemon.status` and `daemon.shutdown` method requests on a path that is NOT serialized behind the main Safari-request actor. A long-running Safari request (e.g., a `wait --for-url ... --timeout 300` issued through the daemon) SHALL NOT block concurrent `daemon.status` queries or `daemon.shutdown` commands. Specifically:

1. The daemon SHALL maintain a second task / dispatch queue dedicated to lifecycle methods, OR it SHALL inspect each incoming request's `method` at the socket-accept layer and route any method in the allowlist `{daemon.status, daemon.shutdown}` to a lifecycle-only handler that does not contend for the main actor's lock.
2. `daemon.status` SHALL always return within 100 ms of arrival regardless of main-request contention, because its fields (pid, uptime, request count, etc.) are read-only counters that do not touch Safari.
3. `daemon.shutdown` SHALL cooperatively cancel any in-flight Safari request — the main-actor's current AppleScript subprocess SHALL receive `SIGTERM`, the request SHALL return `{error: {code: "cancelled", ...}}` to its original client, and the daemon SHALL proceed with the orderly shutdown sequence (remove socket, remove pid file, exit 0) within 5 seconds of the `daemon.shutdown` request's arrival.

#### Scenario: Long-running wait does not block daemon stop

- **WHEN** the daemon is serving a `wait --for-url /dashboard --timeout 300` request that has been in-flight for 90 seconds, and the user runs `safari-browser daemon stop`
- **THEN** the `daemon.shutdown` request is accepted within 100 ms, the in-flight `wait` receives `SIGTERM` and its client receives a `cancelled` error, and the daemon process exits within 5 seconds (not 210 seconds)

#### Scenario: daemon status never blocks on Safari

- **WHEN** three concurrent `daemon.status` requests arrive while the main actor is mid-AppleScript
- **THEN** each status response returns within 100 ms; no status request waits for the Safari subprocess to complete

#### Scenario: Cancelled client receives domain-level signal

- **WHEN** a client's long-running `wait` is cancelled by a concurrent `daemon.shutdown`
- **THEN** the client surfaces `{"error": {"code": "cancelled", "message": "cancelled by daemon shutdown"}}` — this is a domain error (not a transport error) per Requirement: Silent fallback to stateless path, so the client SHALL NOT retry via fallback; it surfaces the cancellation to the caller

<!-- @trace
source: persistent-daemon
updated: 2026-04-25
code:
-->

---
### Requirement: Bounded daemon diagnostic events

Each Instance logging session SHALL share one diagnostic token bucket with capacity 8 and refill rate 2 tokens per second of monotonic elapsed time. Every admitted diagnostic line, including suppression summaries, SHALL consume one token at admission. The bound SHALL apply to admission, not to downstream writer or disk flush timing. Ordinary events SHALL leave at least one token reserved for terminal evidence; terminal events and summaries containing terminal evidence SHALL consume that reserved token when needed. No event SHALL bypass the bucket. Incident recovery, quiet gaps, and stop/start SHALL NOT reset the bucket. An explicit writer replacement SHALL begin a new logging session.

#### Scenario: Alternating failures cannot replenish the burst

- **WHEN** 100 ordinary diagnostic candidates alternate between failures and recovery at one clock instant
- **THEN** only the first 7 lines are emitted and 93 candidates are retained in suppression accounting
- **AND** a following terminal candidate consumes the reserved token and carries the pending suppression summary

#### Scenario: Monotonic refill and clock regression

- **WHEN** ordinary events exhaust their available burst and 500 ms elapses
- **THEN** one further ordinary line can be emitted while preserving the terminal reserve
- **WHEN** the injected clock moves backwards
- **THEN** no additional credit is granted

---
### Requirement: Bounded and private suppression summaries

Suppression SHALL retain a saturating total and counters for a fixed set of seven event kinds: accept_error, accept_wait_error, accept_recovered, connection_setup_failed, connection_setup_recovered, request_too_long, and request_read_failed. It SHALL also retain saturating counts for the five fixed dispositions retry, backoff, stop, closed, and recovered, so an intervening backoff does not disappear when later recovery evidence replaces it. It SHALL retain the first suppressed candidate and the latest suppressed recovery and terminal evidence. Evidence SHALL contain only fixed event and disposition values plus integer errno and count. Suppressed counts SHALL count eligible log candidates, not underlying syscall failures. No payload, URL, requestId, source, or request prefix SHALL enter diagnostic records, including when full request logging is enabled.

#### Scenario: Summary without new clients

- **WHEN** suppressed candidates remain while logging stays enabled and the writer is available
- **THEN** a single periodic flusher attempts an aggregate diagnostics_suppressed line every 500 ms until credit allows emission
- **AND** the aggregate consumes the same bucket and carries the withheld counts and retained evidence

#### Scenario: Aggregate alongside a later event

- **WHEN** a new candidate is admitted after suppression
- **THEN** its single JSON line includes the pending suppressed object and the pending state is cleared
- **AND** concurrent preparation cannot emit the same withheld counters twice

---
### Requirement: Diagnostic logging preserves daemon lifecycle behavior

Diagnostic state preparation SHALL run on the Instance actor, and writer invocation SHALL run outside that actor. Stop SHALL NOT wait for refill, flusher completion, or a diagnostic writer. Stop and writer disablement SHALL invalidate stale timers and discard unsent pending summaries; the daemon SHALL NOT claim durable delivery for those summaries. Already prepared emissions SHALL retain their original writer and SHALL NOT be redirected to a replacement writer. At most one flusher task SHALL remain owned by an Instance at a time, including while its writer is blocked; restarting or replacing a writer SHALL NOT create another flusher before the existing one completes.

A failed scheduling source SHALL end that flush attempt without self-rescheduling in the same logging generation. A later diagnostic candidate or replacement logging session SHALL permit a fresh attempt.

#### Scenario: Failed scheduler does not spin

- **WHEN** the scheduling source throws while a summary remains pending
- **THEN** that attempt ends without an automatic retry loop, the pending state remains bounded, and RPC behavior is unchanged

#### Scenario: Stop while a writer is blocked

- **WHEN** an admitted diagnostic writer is blocked
- **THEN** Instance.stop completes its existing cancellation and socket cleanup without awaiting that writer
- **AND** no stale timer delivers old suppressed state to a subsequently installed writer

#### Scenario: Logger disabled with pending suppression

- **WHEN** the writer is disabled before a summary is admitted
- **THEN** no later timer emission is prepared for that pending summary and no suppression state leaks into a new logging session

---
### Requirement: Private request rejection diagnostics

Oversized request lines and non-EINTR read failures SHALL produce eligible fixed diagnostic candidates using the shared bucket. The server SHALL close the rejected client connection and release its request buffer before diagnostic writer invocation. Diagnostics SHALL NOT parse the rejected frame or alter dispatch, client responses, or post-send no-replay classification. Normal EOF SHALL NOT be reported as a read failure.

#### Scenario: Rejection under diagnostic backpressure

- **WHEN** a client exceeds the request line limit while the diagnostic writer is blocked or its budget is exhausted
- **THEN** the client connection closes without dispatch or replay and the diagnostic candidate contains no request prefix
- **AND** another valid client retains the existing RPC result behavior

---
### Requirement: Permanent listener failure terminates its owning run

An accept or poll error classified as permanently invalid by the existing accept disposition policy SHALL end that listener generation without retry or automatic replacement. The listener owner SHALL close its listener and wake-read descriptors before failure delivery. Notification SHALL carry only a typed operation (accept or poll) and integer errno. A blocked diagnostic writer SHALL NOT delay failure delivery. Wake, cancellation, and recoverable errors SHALL NOT be reported as permanent listener failure.

#### Scenario: Permanent accept or poll error

- **WHEN** a running listener receives an injected EBADF from accept or EINVAL from poll
- **THEN** it stops using that listener, closes its descriptors, and notifies the owning generation with the matching operation and errno
- **AND** it does not restart the listener or replay any request

#### Scenario: Normal cancellation while a callback is delayed

- **WHEN** a listener generation has been stopped and a previous failure callback is delivered later
- **THEN** the callback cannot stop or clean resources of a newer generation

---
### Requirement: Daemon run cleanup is generation owned

The outer Server SHALL bind startup, shutdown hooks, listener notifications, watchdog decisions, resource handles, and stop waiters to a Run identity. Connections SHALL capture their shutdown generation and hook when admitted; a shutdown request suspended across stop/start SHALL NOT obtain the replacement run's hook, in-flight snapshot, or process watchdog. Each new run SHALL begin a fresh idle interval. Concurrent starts SHALL share the same startup operation. A new start during teardown SHALL wait for that teardown before binding paths. Concurrent stops SHALL share one cleanup operation. Startup failures and listener failures SHALL clean the owning run without waiting for its accept loop or diagnostic writer. PID cleanup SHALL remove only an entry whose captured device/inode still matches; replaced or unconfirmed entries SHALL be retained.

#### Scenario: Failure before startup completes

- **WHEN** a listener fails before the startup operation returns
- **THEN** startup does not later restore running state, the owning pid and socket are cleaned, and the failure remains observable

#### Scenario: Concurrent stop and restart

- **WHEN** two stop callers and a subsequent start overlap
- **THEN** both stop callers await the same old cleanup, and the new run binds its paths only after that cleanup finishes
- **AND** delayed old listener, shutdown, or watchdog callbacks cannot stop the new run

#### Scenario: Shutdown resumes after a replacement run starts

- **WHEN** an accepted shutdown request is paused in logging while its run stops and a replacement run starts
- **THEN** the old transport is revoked and the resumed request cannot invoke a shutdown hook or process watchdog for the replacement run
- **AND** a missing or partial reply remains an outcome-unknown result without replay; a complete cancelled envelope retains its domain-error meaning
- **AND** a hook-free embedded instance applies the same generation guard before fallback stop

#### Scenario: PID entry replaced before old cleanup

- **WHEN** the recorded pid entry is replaced after its identity was captured
- **THEN** cleanup retains the replacement rather than unlinking by path alone

---
### Requirement: Stop completion preserves a typed reason

Stop completion SHALL distinguish requested stop, idle timeout, startup failure, and permanent listener failure. Every waiter registered to a run SHALL receive that run's first accepted stop reason after cleanup. A later run SHALL NOT change an earlier waiter's result. The daemon __serve command SHALL exit nonzero with a fixed operation/errno diagnostic after permanent listener failure; ordinary stop and idle timeout SHALL keep normal exit behavior.

#### Scenario: Multiple stop waiters

- **WHEN** multiple callers wait for a run that ends with a listener failure
- **THEN** all receive the same typed listener failure after its cleanup

#### Scenario: Normal and failure process outcomes

- **WHEN** __serve completes after a requested or idle stop
- **THEN** it completes normally
- **WHEN** __serve completes after permanent listener failure
- **THEN** it reports only the listener operation and errno and exits nonzero

---
### Requirement: Accepted connection revocation prevents new dispatch

Each accepted connection SHALL have a unique identity and owning daemon generation. Stop SHALL revoke each owned connection and cancel its transport task. Reading, parsing, and buffered-frame completion SHALL NOT independently authorize handler work: the Instance SHALL check active connection identity, generation, and cancellation in the same actor turn that admits the handler task. A revoked request SHALL NOT update a replacement generation's activity or in-flight records. A revoked connection SHALL NOT admit another handler, including a complete frame received after stop or a buffered second frame. Cancellation SHALL NOT be classified as a successful EOF-terminated request.

#### Scenario: Input arrives after stop

- **WHEN** a connection passes its read-loop check, is stopped, and then receives a complete fixture.sideEffect request
- **THEN** the handler invocation count remains zero
- **AND** the transport closes without replaying that request

#### Scenario: Waiting peer sends no data

- **WHEN** an accepted client is waiting for its first request and the Instance stops
- **THEN** revocation closes the transport without requiring the peer to send data
- **AND** a controlled local fixture observes transport completion within two seconds

#### Scenario: Buffered request after revocation

- **WHEN** two request frames arrive together and stop revokes the connection while the first handler is active
- **THEN** the second handler is not admitted
- **AND** side effects already started by the first handler are not represented as undone

---
### Requirement: Connection descriptor access and closure have one owner

A connection owner SHALL configure its socket for nonblocking I/O, close-on-exec, and SIGPIPE suppression. The owner SHALL serialize each stream-I/O descriptor access and shutdown/close against revocation with one short lock; it SHALL NOT wait for I/O while holding that lock or publish a raw descriptor for use after suspension. Revocation and final close SHALL be idempotent. Would-block retries SHALL await native readiness asynchronously outside the lock and respond to cancellation; interrupted retries SHALL yield without busy spinning. Reuse of a retired descriptor number SHALL NOT permit an old read, write, cancellation response, or completion callback to affect a replacement connection.

Native readiness notifications SHALL use a privately owned close-on-exec duplicate that performs no stream I/O and is never published in request snapshots. The duplicate SHALL close only in the dispatch source cancellation handler. Revocation SHALL cancel and wake pending readiness waits, and completed/cancelled sources SHALL retire their duplicate descriptors without one-per-wait accumulation.

#### Scenario: Readiness notification completes or is cancelled

- **WHEN** a read/write wait is completed by peer input, peer EOF, deadline, task cancellation, or owner revocation
- **THEN** exactly one outcome completes the wait
- **AND** its native monitor is cancelled and its private descriptor is closed in the cancellation handler

#### Scenario: Descriptor number is reused

- **WHEN** a revoked connection closes its descriptor and a new owned fixture receives that same descriptor number
- **THEN** resuming the old connection's read/write or completion path leaves the replacement descriptor and contents untouched

#### Scenario: Slow reader and writer

- **WHEN** a peer stops providing request data or consuming response bytes
- **THEN** the daemon releases its lock while awaiting readiness
- **AND** stop revokes the owner and allows its transport task to finish without waiting for the peer

---
### Requirement: Completed transport and request work retires by identity

Completed transport tasks SHALL be removed from the Instance registry while the daemon remains running. A transport waiting for a handler SHALL use single-completion cancellation arbitration so transport cancellation does not wait for a noncooperative handler. Its reader and frame ownership SHALL end when the transport task ends. Already admitted handler work SHALL retain separate unfinished-work tracking until it actually returns; completed operation handles SHALL then retire by connection and request identity. Late results after cancellation SHALL be discarded rather than retained or written. A prior generation's completion SHALL NOT remove a replacement generation's records. Verification SHALL distinguish logical byte ownership from measured process memory and SHALL NOT infer Foundation buffer capacity from Data.count.

#### Scenario: Repeated connection completion

- **WHEN** three clients connect and disconnect normally without stopping the daemon
- **THEN** all three transport tasks retire and the active transport registry returns to zero

#### Scenario: Handler ignores cancellation

- **WHEN** a handler has started and deliberately waits on a fixture gate while its connection is stopped
- **THEN** the transport finishes and closes its socket before that gate opens
- **AND** the handler remains identified as unfinished until it returns
- **AND** its late result produces no reply and cannot retire a new connection

#### Scenario: Large request churn

- **WHEN** owned large-request connections repeatedly complete and close
- **THEN** completed transport/operation counts return to baseline and ownership-release observations are recorded
- **AND** a process-footprint measurement is reported as observed evidence, without claiming a fixed whole-process memory bound

---
### Requirement: Shutdown replies preserve framing and bounded progress

Each request SHALL claim at most one response frame across normal completion and shutdown cancellation. Once a frame write begins, another result SHALL NOT be interleaved into it. The shutdown caller's acknowledgement SHALL be attempted before the connection-revocation plan, with a total write budget of 250 milliseconds. In-flight cancellation replies SHALL share a separate 250-millisecond absolute deadline across all clients; the deadline SHALL NOT reset per client or partial write. A failed or expired reply attempt SHALL NOT prevent revocation and stop. Cancellation snapshots SHALL refer to connection/request identities through their owners rather than delayed writes to raw descriptor numbers. Existing cancelled envelopes SHALL remain domain errors, and interrupted post-send replies SHALL retain the client's outcome-unknown/no-replay behavior. Normal requests SHALL retain their existing execution-time policy and framing limits.

#### Scenario: Normal result races cancellation

- **WHEN** normal handler completion and shutdown cancellation compete for one request's response
- **THEN** only one response frame is claimed
- **AND** cancellation never appends JSON inside a partially written normal frame

#### Scenario: Shutdown client does not consume the acknowledgement

- **WHEN** the shutdown caller or another in-flight client does not read response data
- **THEN** acknowledgement/cancellation attempts consume only their respective shared deadlines
- **AND** the daemon continues revocation without waiting indefinitely for those clients

#### Scenario: Existing request framing remains compatible

- **WHEN** clients send exact-limit lines, coalesced lines, valid EOF-terminated final lines, or over-limit frames
- **THEN** the existing 128 MiB request-line policy and parser/dispatch boundaries remain intact
- **AND** connection revocation cannot convert a partial cancelled frame into a new handler invocation

---
### Requirement: Daemon advertises an optional request line limit
The daemon SHALL include protocol.maxRequestLineBytes in its existing v2 handshake, as a canonical positive decimal ASCII string equal to the active instance request-line reader limit. The value SHALL count the complete encoded JSON line excluding its LF delimiter. This field SHALL describe a transport limit, not caller authorization, and SHALL NOT add a handshake round trip.

#### Scenario: Configured server limit
- **WHEN** an instance with a 1024-byte reader limit accepts a connection
- **THEN** its handshake SHALL declare maxRequestLineBytes equal to "1024"
- **AND** the version-only legacy decoder SHALL still decode the same version

#### Scenario: Production default
- **WHEN** the daemon uses its default request-line limit
- **THEN** it SHALL advertise "134217728" bytes

---
### Requirement: Client validates request limit advertisements
The client SHALL decode the version and optional limit from one typed handshake interpretation. An absent limit SHALL represent a legacy peer. A present limit SHALL be a string matching [1-9][0-9]* whose value fits the platform Int range. Null, booleans, JSON numbers, empty strings, signs, whitespace, leading zeros, fractions, exponents, non-ASCII digits and overflow SHALL invalidate the handshake. Unknown additional fields SHALL remain ignorable.

#### Scenario: Invalid limit is rejected before transmission
- **WHEN** the handshake includes maxRequestLineBytes as null, true, 1024, 1.5, "0", "-1", "01", "1.0", "1e3" or an out-of-range decimal string
- **THEN** the client SHALL send zero request bytes on that connection and report the existing invalid-handshake protocol error

#### Scenario: Large integer precision is preserved
- **WHEN** maxRequestLineBytes is "9007199254740993"
- **THEN** the decoded limit SHALL equal exactly 9007199254740993 without floating-point rounding

---
### Requirement: Client rejects known oversize requests before transmission
After successful handshake and version validation, the client SHALL compare the full serialized request envelope byte count excluding LF with the advertised limit before writing any bytes for that RPC. A greater count SHALL produce a dedicated local request-too-large error containing only counts and fixed guidance to reduce the request. The error SHALL state that no request bytes were sent for that RPC, SHALL NOT claim earlier command steps did not execute, and SHALL NOT authorize stateless fallback.

#### Scenario: Exact boundary is accepted
- **WHEN** the encoded method, params and requestId envelope contains exactly 1024 bytes and the peer limit is 1024
- **THEN** the client SHALL send the request plus LF and the server SHALL dispatch its handler once

#### Scenario: Encoded overhead exceeds the boundary
- **WHEN** JSON escaping, UTF-8 bytes or envelope overhead makes the serialized line greater than the declared limit
- **THEN** the peer SHALL receive zero request bytes, its handler SHALL not execute and the router SHALL not invoke stateless fallback
- **AND** the diagnostic SHALL NOT include request source, URL, path or requestId

---
### Requirement: Legacy request and post-send semantics remain compatible
A client SHALL preserve existing request behavior when the peer omits the optional limit and SHALL NOT infer a limit from matching version metadata. The server SHALL independently enforce its reader limit. A failure after partial or complete request transmission SHALL preserve requestOutcomeUnknown and SHALL NOT authorize replay.

#### Scenario: Legacy peer omits the limit
- **WHEN** a valid same-version handshake omits maxRequestLineBytes
- **THEN** the client SHALL transmit a request that exceeds a limit known only to a newer server implementation
- **AND** no new local request-limit rejection SHALL occur

#### Scenario: Legacy or inaccurate peer rejects a transmitted request
- **WHEN** a peer without an accurate limit declaration rejects the request after the client sends request bytes
- **THEN** the client SHALL report an unknown request outcome and the router SHALL not replay the request through stateless execution

---
### Requirement: Request payload logs identify prepared responses
Request payload log records SHALL retain the existing ts, method, requestId, durationMs, params, result and error fields and existing redaction/truncation behavior. They SHALL additionally identify event as request_response_prepared, requestToken as the server-generated request-work UUID, and peerReceipt as unconfirmed. A result field SHALL describe the existing redacted or truncated preview of a prepared result value, not a complete wire envelope, not business success, completed shutdown, transmitted bytes or peer receipt. Consumers SHALL filter payload records by event and correlate related records by requestToken, not by client-controlled requestId alone.

#### Scenario: Existing payload content remains private
- **WHEN** an admitted request prepares a response with logging enabled
- **THEN** its payload record SHALL have the prepared event and UUID token while preserving the configured source redaction, result truncation and malformed-frame marker
- **AND** peerReceipt SHALL be unconfirmed in both normal and logFull modes

#### Scenario: Reused client identifiers do not merge operations
- **WHEN** two admitted operations use requestId 7
- **THEN** their requestToken values SHALL differ and each operation's related events SHALL use its own token

---
### Requirement: Operation candidate logs reflect reply arbitration
After the original operation offers its Reply to the single-completion arbiter, it SHALL emit a request_response_candidate record using the actual offer result. This record SHALL contain only ts, event, requestToken, peerReceipt=unconfirmed, outcome from result/parse_error/method_not_found/handler_error/cancelled, and selection from selected/not_selected/not_offered. An operation whose initial cancellation check observes cancellation SHALL cancel its pending gate before recording cancelled/not_offered. This event SHALL describe the original operation's candidate, not an exhaustive trace of other cancellation producers or a guarantee that a selected frame was written. A losing candidate SHALL NOT be reported as selected or replayed.

#### Scenario: Shutdown revoked during prepared logging
- **WHEN** shutdown prepared logging is blocked and the instance stops and restarts before the writer returns
- **THEN** the old operation SHALL report cancelled/not_selected after its existing generation guard rejects the plan
- **AND** its prepared result SHALL remain explicitly labelled as prepared while the actual post-send client outcome remains unknown

#### Scenario: Late handler result loses arbitration
- **WHEN** a noncooperative admitted handler returns a result after its transport was cancelled
- **THEN** its candidate record SHALL report result/not_selected and SHALL NOT claim the side effect was undone or a peer received that result

---
### Requirement: Shutdown handoff logs report the final guarded handoff
A shutdown with an authorized plan SHALL emit request_shutdown_handoff only after its final guarded handoff returns. Its outcome SHALL be rejected when its generation is no longer authorized, hook_returned when the captured hook returns, or instance_stopped when the instance's own stop path runs. The record SHALL contain only ts, event, requestToken, outcome and peerReceipt=unconfirmed. It SHALL NOT claim that an arbitrary hook stopped all operations or that an ACK reached its peer. Existing post-logging and final generation guards SHALL remain effective.

#### Scenario: Normal shutdown completes its own stop path
- **WHEN** a current shutdown has no external hook and reaches its final guarded handoff
- **THEN** the instance SHALL stop before recording instance_stopped
- **AND** its ACK attempt SHALL retain the existing bounded-write and no-replay semantics

#### Scenario: A prepared plan loses authority before handoff
- **WHEN** the old shutdown has prepared its plan but a replacement instance starts before the final handoff
- **THEN** the old event SHALL report rejected without invoking a replacement hook or stopping the replacement instance

---
### Requirement: Outcome logging preserves lifecycle and logger ownership
Every new request event SHALL use the writer captured when its work was admitted. Candidate writers SHALL run in the original operation outside the Instance actor after arbitration; handoff writers SHALL run in that same tracked operation after a fixed outcome is reported by the transport. Transport completion SHALL NOT wait for a handoff writer. A selected shutdown plan SHALL report its handoff outcome even when its original operation task has been cancelled; unrelated request-result cancellation semantics SHALL remain unchanged. Stop SHALL NOT wait for these writers. New events SHALL NOT allocate independent logger tasks or an unbounded queue. A request SHALL emit at most one prepared record and one original-candidate record, plus at most one handoff record for a shutdown plan. Event persistence SHALL remain best-effort: missing records SHALL NOT imply success or non-execution, and physical line order across requests SHALL NOT establish lifecycle ordering. Disabled logging SHALL remain silent.

#### Scenario: Replacement logger cannot receive old events
- **WHEN** an admitted request completes after logger replacement and stop/start
- **THEN** all of its emitted records SHALL use its captured writer and token while the replacement logger receives only newly admitted work

#### Scenario: Candidate writer blocks after selection
- **WHEN** the candidate-event writer blocks after the reply arbiter accepts a response
- **THEN** the transport SHALL still be able to complete its response and stop SHALL return without awaiting the blocked writer

#### Scenario: Handoff writer blocks after stop
- **WHEN** the handoff-event writer blocks after the instance stop path has returned
- **THEN** the instance SHALL already be stopped and a replacement instance SHALL remain independently usable

---
### Requirement: Captured file log writers retain their owned append sink
A Run SHALL release its own file-sink ownership during teardown without closing a sink still owned by captured request or diagnostic writers and without awaiting those writers. The final owner SHALL close the descriptor. File sinks SHALL append through O_APPEND and use close-on-exec descriptors, preserving existing contents across late old-run and new-run writes without reopening the current pathname for old events. The log SHALL be for its owner alone (#564), because it can hold text of pages and an address as it was given, and the folder can be one that others may enter (one of mode 0755 that `--socket-dir` or `TMPDIR` names, or any with `--allow-unsafe-socket-dir`): `daemon start`, which makes the file before the daemon runs, and the daemon SHALL create it with mode 0600, and SHALL take from a regular file of the user that is there what its group and others may do with it. In both cases they SHALL take its access list away, which a folder can hand down and which counts whatever the mode is. What the owner may do, and what the file holds, SHALL stay. A log that belongs to another user, or whose mode or list cannot be changed, is used as it is. When there is a link at the place of the log, what it leads to SHALL be written to, and its mode and its access list SHALL stay: it can be a file that has nothing to do with the daemon. When the link leads to no file yet, the one that is made has mode 0600 and the access list that its folder hands down. A log that has a second name (a hard link) is a regular file, and is changed. This ownership SHALL prevent deterministic teardown-induced loss of late records while retaining best-effort behavior for I/O errors and process termination; it SHALL NOT guarantee durable storage or peer receipt.

#### Scenario: Normal production file logger records the handoff
- **WHEN** an in-process production Server using a writable owned log file completes daemon.shutdown and the process remains alive
- **THEN** the captured writer SHALL remain usable for its candidate and hook_returned records after Run teardown returns
- **AND** the socket and PID cleanup SHALL not wait for those writes

#### Scenario: An old writer appends after a replacement Run
- **WHEN** a captured old writer is delayed across stop/start while the replacement Run writes to the same log path
- **THEN** releasing the old writer SHALL append its old-token records without overwriting the new-token records
- **AND** releasing the final captured writer SHALL close the old sink

#### Scenario: Rotation preserves the old sink identity
- **WHEN** the old log path is renamed and replaced while an old writer remains captured
- **THEN** its late records SHALL target its original descriptor rather than the replacement path

#### Scenario: The log is for its owner alone

- **WHEN** `daemon start` or the daemon opens the log
- **THEN** only its owner can read or write it

##### Example: a log that others may read

| Mode of the log that is there | After a line was written |
| ----------------------------- | ------------------------ |
| 0644 | 0600 |
| 0666 | 0600 |
| 0755 | 0700 |
| 0600 | 0600 |

##### Example: daemon start

- **GIVEN** a socket folder that others may enter, with `--allow-unsafe-socket-dir`
- **WHEN** `daemon start` runs without a log there, and with one of mode 0644
- **THEN** the log has mode 0600 both times, and in both cases also when the daemon ends before it opens the log itself
- **AND** then it has no access list either, when the folder hands one down

##### Example: an access list of the folder

- **GIVEN** a folder with an access list that lets everyone read the files made in it, and a log that is there and has it
- **WHEN** the log is opened, there or under a new name
- **THEN** it has no access list

##### Example: a link

- **GIVEN** a link at the place of the log, to a file of the same user with mode 0664 and an access list
- **WHEN** the log is opened and a line is written
- **THEN** the line is in that file, and its mode and its access list are as they were
- **AND** when the link leads to no file yet, the file that is made has mode 0600

---
### Requirement: Absolute request deadline
The client SHALL bound connect, handshake, write, and full response read by one monotonic deadline. Ordinary bridge requests SHALL use a maximum of 15 seconds; exec requests SHALL use 60 seconds. Partial progress and EINTR MUST NOT extend the deadline. Invalid timeout values SHALL be rejected. Timeout SHALL NOT be reported as an empty response or successful truncated JSON.

#### Scenario: Trickle cannot keep a request alive
- **WHEN** a peer sends one byte every 30 ms under a 100 ms deadline
- **THEN** the client stops waiting at that deadline even though no individual read was idle for 100 ms.

---
### Requirement: Request diagnostics remain visible
A completed response SHALL include captured diagnostics when nonempty on both success and handler failure. The client SHALL validate correlation and forward diagnostics to stderr before returning the result or error. Each request SHALL have its own dialog state and diagnostic collector.

#### Scenario: Concurrent requests remain isolated
- **WHEN** two interleaved handlers discover different dialogs
- **THEN** each client receives only its own warning and the stdout result shape remains unchanged.

---
### Requirement: Cached scripts execute on the main thread
Creation, compilation, and execution of cached NSAppleScript instances SHALL occur on the main thread. Identical source SHALL continue to reuse its compiled handle.

#### Scenario: Repeated delay after arithmetic
- **WHEN** the daemon executes return 42 and then a 0.3 second delay repeatedly
- **THEN** each completes normally, and repeated identical sources do not increase the cache count.

---
### Requirement: Daemon announces its capabilities in the handshake

The daemon SHALL list the features a client can depend on in an optional `capabilities` array of strings inside the `protocol` object of its existing v2 handshake. A daemon of this change SHALL list `"sourceForm"`: its `applescript.execute` accepts `resultForm: "sourceForm"`, and its `exec.runScript` enumerates windows as a structured list. It SHALL list `"valuesInCode"` as well: its `exec.runScript` puts a captured value into the code of a `js` step as a string literal (#286). A handshake without the field SHALL mean that the daemon announces nothing. A present field that is not an array of strings SHALL invalidate the handshake. Unknown entries SHALL be ignored. The field SHALL NOT add a handshake round trip, and the version-only legacy decoder SHALL still decode a handshake that carries it. The list announces daemon features; it is not caller authentication, it authorizes nothing, and it is not the caller-identity "capability handshake" that the requirement "IPC trust model — filesystem permissions only" rules out.

#### Scenario: A current daemon announces source form

- **WHEN** a daemon of this change accepts a connection
- **THEN** its handshake's `protocol.capabilities` contains `"sourceForm"`
- **AND** the version-only legacy decoder decodes the same version

#### Scenario: An invalid capabilities field

- **WHEN** the handshake carries `capabilities` as a string, a boolean, null or an array holding a number
- **THEN** the client sends no request bytes on that connection and reports the invalid-handshake protocol error

#### Scenario: A current daemon announces values in code

- **WHEN** a daemon of this change accepts a connection
- **THEN** its `protocol.capabilities` contains `"valuesInCode"` and `"sourceForm"`

##### Example: the list of this build

- **GIVEN** the list this build's daemon announces
- **WHEN** a client reads it
- **THEN** it holds `"sourceForm"` and `"valuesInCode"`

---
### Requirement: Client requires a capability before sending a request that needs it

The client SHALL check, after the version check and before writing any request byte, that the daemon announced every capability the request needs: `"sourceForm"` for an `applescript.execute` request that carries `resultForm: "sourceForm"`, and for every `exec.runScript` request; `"valuesInCode"` for an `exec.runScript` request with a `$name` or `${raw:name}` in the code of a step. The check SHALL come before the request-size check of "Client rejects known oversize requests before transmission": against a daemon without the capability, an oversize `exec` script runs step by step instead of failing with `requestTooLarge`. Without the capability the client SHALL raise a pre-send error whose fallback line says that the running daemon predates the feature and to run `safari-browser daemon stop` and then `safari-browser daemon start` (nothing starts a daemon on its own), where `safari-browser` SHALL be written as the path of the program that is running, ready for a shell, because the one on the PATH can be another build (#379); the note of `exec` about a marker that is not applied SHALL name it the same way; the router SHALL print that line and run the request on the stateless path, and `exec` SHALL run the script step by step. Each step then runs as its own command, which checks the capability again for its own requests, so an `exec` script prints one line for the withheld `exec.runScript` and, when it is `"sourceForm"` that is missing, one more for each step that enumerates windows, plus one when `exec --window N --profile P` resolves the window in the parent before routing (`pinWindowAtStart`). This covers every daemon from before this change that passes the version check: unstamped builds (#320), and installed releases from before #304, which announce the same unstamped identity. The client SHALL NOT rerun a request after it was sent: an empty answer from a daemon that announced the capability SHALL be returned as it is.

#### Scenario: A daemon from before this change is not asked

- **WHEN** daemon mode is on and the daemon's handshake has no `capabilities` field
- **THEN** a source form request sends zero request bytes to it, and so does the `exec.runScript` request of an `exec` script
- **AND** each withheld request prints one `[daemon fallback: …]` line naming `safari-browser daemon stop` and `safari-browser daemon start`
- **AND** the source form request runs with `osascript -s s`, and the `exec` script runs step by step; each step is its own command, which sends its own requests and prints its own line when it enumerates windows

##### Example: the program that the line names

| Path of the running program | Written as |
| --------------------------- | ---------- |
| `bin/safari-browser` in the home folder | `~/bin/safari-browser` |
| `/opt/tools/safari-browser` | `/opt/tools/safari-browser` |
| a path with a space or a quote | the whole path in single quotes |

#### Scenario: an oversize exec script and a daemon without the capability

- **WHEN** the daemon announces a request-line limit smaller than an `exec` script's request but does not announce `"sourceForm"`
- **THEN** the client raises the missing-capability error first, prints its fallback line, and runs the script step by step, instead of failing with `requestTooLarge`

#### Scenario: A daemon that announced the capability answers with nothing

- **WHEN** a daemon whose handshake lists `"sourceForm"` answers the enumeration with an empty output
- **THEN** no fallback line is printed and the enumeration fails with `windowEnumerationCorrupt`

#### Scenario: A script that puts a value into code

- **WHEN** the daemon announces `"sourceForm"` but not `"valuesInCode"`, and a script has a `$name` in the code of a `js` step
- **THEN** the client sends no `exec.runScript` request and prints the fallback line

##### Example: a daemon from before values in code

- **GIVEN** a daemon that announces only `"sourceForm"`
- **WHEN** the client has a script with the code `return 'a' + $t`
- **THEN** no request is sent, one line names `safari-browser daemon stop` and `safari-browser daemon start`, and the script goes to the step-by-step path

---
### Requirement: A request whose client is gone is cancelled

While a request runs, the daemon SHALL look at intervals of 200 milliseconds whether its client is still there. A client is gone when it closed the connection or its process ended. A client that only shut down its writing side is still there: it can read the reply. What the client sent after the request SHALL NOT be read for this and SHALL NOT change the answer.

When the client is gone, the daemon SHALL cancel the request, give up its connection and write no reply. A cancelled request starts nothing more: a script starts no further step, and a request that has not reached Safari yet does not reach it. Requests take turns at Safari, and a client can leave while its request waits, so the daemon SHALL ask at the last moment, before each step of a script and before each AppleScript it runs, whether the request was cancelled and whether its client is still there; it SHALL NOT wait for the next look for that. One thing is owed to the page and not to the client, and SHALL run all the same: putting back what the request changed for itself, a closed list of four, the title that an ephemeral tab marker replaced, the page slot that held a result, the page slot in which `upload --js` collected a file, and the scroll position that `screenshot` changed. A command that sends its scripts to the daemon one by one SHALL say so in the request that puts something back (`cleanup: true` in the parameters of `applescript.execute`), and the daemon SHALL run that script also when its client is gone, whether it was gone before the daemon began with the request, while the request waited its turn or while it ran; a daemon from before this ignores the parameter. Only the literal `true`, and only for `applescript.execute`, SHALL have this meaning. A tab that was named by its address can have moved by the time of its clean-up. When nothing is at its old place, the removal of a slot that held a result SHALL look the tab up once more, as every script for such a tab does; that lookup belongs to it. The putting back of a title SHALL look for the page that was marked among the tabs of its window, in the way of the tab-ownership-marker specification ("The marker stays with one tab"), also when its old place shows another tab by then; those looks belong to it. Both are made by the program that sends the script: by the daemon for the steps it runs itself, and by the command for the scripts it sends one by one, so that nobody makes them once such a command has ended. The two others SHALL NOT look a moved tab up: the slot of an upload is removed at its last place (`file-upload` has the rule and its two exceptions), and the scroll position is put back at the place where it was changed, and, when the id of the window could be read, only while the tab is still the current one there (`screenshot` has the rule). The list of the windows that an error message would hold does not, and SHALL NOT decide it: when that list cannot be made, also because the client is gone, the clean-up goes on. A daemon that ends SHALL NOT begin with such a request. What already runs in Safari SHALL NOT be interrupted, so its effect can still happen. The daemon SHALL go on serving other clients.

`daemon.status` and `daemon.shutdown` SHALL NOT be cancelled in this way: a shutdown that was asked for goes on without its client.

#### Scenario: The client of a running request is gone

- **WHEN** a client closes its connection, or its process ends, while its request runs
- **THEN** the daemon cancels that request and starts nothing more for it
- **AND** another client gets its answers as before

##### Example: a script of three steps

- **GIVEN** a script of three steps, the first with `onError: continue`, whose first step is still running
- **WHEN** the client closes its connection, and the first step fails later
- **THEN** the second and third step do not start, and the run ends as cancelled
- **AND** a new client gets the answer to `daemon.status`

##### Example: a client that only stops writing

- **GIVEN** the same script and a client that shuts down its writing side while the first step runs
- **WHEN** the first step ends after more than four intervals
- **THEN** all three steps run, and the client reads the reply

##### Example: a step that ends at once

- **GIVEN** the same script
- **WHEN** the client closes its connection and the first step ends in the same moment, before the next look
- **THEN** the second and third step do not start

#### Scenario: The client of a request that waits its turn is gone

- **WHEN** a request waits behind the script of another request and its client closes the connection
- **THEN** its script does not run when the turn comes, and the requests behind it are answered

##### Example: a script behind another

- **GIVEN** a first request whose script takes 1.5 seconds, a second whose script creates a file, and a third
- **WHEN** the client of the second closes its connection while the first script runs
- **THEN** the first and third get their replies, and the file was not created

#### Scenario: What is owed to the page still runs

- **WHEN** the client leaves while a script runs under a tab marker
- **THEN** the cleanup of an ephemeral marker runs as it does for a client that stayed (see "A title that is put back after the client left"), and a persistent one is not put on for a client that left before

##### Example: a marked title

- **GIVEN** a page titled `Title`, which does not change its title itself
- **WHEN** the client leaves during a run with the ephemeral marker, and leaves before a run with the persistent one
- **THEN** the title is `Title` after both, and it was marked during the first

##### Example: a slot with a result

- **GIVEN** a script whose result is kept in a slot of the page
- **WHEN** the client leaves as soon as the slot is there
- **THEN** the result is not read, and the slot is gone from the page

##### Example: a clean-up that a command sent by itself

- **GIVEN** a request with `cleanup: true` that waits behind a script of 1.5 seconds
- **WHEN** its client closes the connection while it waits
- **THEN** its script runs when its turn comes

##### Example: a clean-up that had not begun

- **GIVEN** a daemon that has read a request and is held up before it begins with it
- **WHEN** the client closes its connection, the daemon has seen that, and goes on
- **THEN** the script runs when the request says `cleanup: true`, and does not run when it says `false`, `1`, `"true"` or nothing

##### Example: a daemon that ends

- **GIVEN** the same request with `cleanup: true`
- **WHEN** the daemon ends before it goes on
- **THEN** the script does not run

#### Scenario: A clean-up whose tab moved

- **WHEN** a step that the daemon runs removes its result slot in a tab that was named by its address, the client is gone, and the tab moved so that nothing is at its old place
- **THEN** the tab is looked up once more by its address, and the clean-up runs there

##### Example: the tab is found by its address

- **GIVEN** a slot in tab 2 of window 7, named by `named.example`; tab 1 was closed, so the tab is tab 1 now, and Safari answers -1719 or -1728 for tab 2
- **WHEN** the slot is removed for a client that is gone
- **THEN** the removal runs in tab 1

#### Scenario: The lifecycle methods go on without their client

- **WHEN** the client of `daemon.shutdown` closes its connection before the daemon has begun with it
- **THEN** the daemon shuts down

##### Example: a shutdown

- **GIVEN** a `daemon.shutdown` request that is held up for longer than four looks
- **WHEN** its client has closed the connection
- **THEN** the socket is gone after the request goes on

#### Scenario: A title that is put back after the client left

- **WHEN** the client leaves while the daemon runs a script with `--mark-tab`
- **THEN** the cleanup of the marker runs as it does for a client that stayed: the tab-ownership-marker specification says when it puts the title back ("The marker stays with one tab", "Best-effort title-restore on race"), and no other title is touched

##### Example: the marked tab moved

- **GIVEN** tabs with `x.example`, `a.example/1` and `a.example/2`, and `exec --url a.example --first-match --mark-tab` with the step `click a`, which marks the second
- **WHEN** the first tab closes and the client leaves during the click
- **THEN** the title of `a.example/1` is put back, although the place where it was shows `a.example/2`, and that title stays as it is

---
### Requirement: An error of the daemon reads as it does without it

When a handler of the daemon fails with an error that has a text for people, the daemon SHALL send that text as the `message` of the error, so that the user reads what the command prints without the daemon, advice included (#379). The client SHALL print that text with nothing in front of it. Any other error SHALL be sent as the program describes it. The log SHALL keep the error as the program describes it.

#### Scenario: An error of a handler

- **WHEN** a request fails in the daemon because no tab matches its target
- **THEN** the message is the one of the command without the daemon

##### Example: what the client reads

- **GIVEN** a handler that fails with a document-not-found error for `plaud`, and one that fails with an error of the daemon itself
- **WHEN** the client asks both
- **THEN** the first message is the text that the error has for the user, and the second is `exec.runScript envelope: no steps`
- **AND** what the client prints for each is what the command prints for the same error without the daemon
