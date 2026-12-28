## MODIFIED Requirements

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
