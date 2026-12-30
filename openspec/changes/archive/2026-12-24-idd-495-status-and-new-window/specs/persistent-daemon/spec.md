## MODIFIED Requirements

### Requirement: Daemon subcommand group for lifecycle management

The CLI SHALL expose a `daemon` subcommand group with exactly four operations: `start`, `stop`, `status`, `logs`. `start` SHALL fork a detached daemon process, wait until the socket is accepting connections, and exit with status 0; if a live daemon already exists for the resolved `<NAME>`, `start` SHALL be a no-op that exits 0. `stop` SHALL send a shutdown request to the socket and wait for the daemon process to exit; if no daemon is running, `stop` SHALL be a no-op that exits 0. `status` SHALL print the daemon's pid, uptime, total served request count, count of pre-compiled scripts, and wall-clock timestamp of the last request, with its offset from UTC. A request for the status SHALL NOT count as the last request, which it would always be; when there was no other, `status` SHALL say `none`, and when the daemon does not send the time, because it is of an older version, SHALL say that it is not known. `logs` SHALL tail the daemon's log file.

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
