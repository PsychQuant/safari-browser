## MODIFIED Requirements

### Requirement: A unit test run that says nothing is ended

`scripts/run-unit-tests.py` SHALL end a run that has written no output for the silence limit, and SHALL exit with status 1. It SHALL write to stderr that there was no output for that time, and the last lines that were written, also one without a line end. The processes of the run SHALL be ended with it, also those in a process group of their own. When they cannot be listed, stderr SHALL say that some of them may still run. The run SHALL be ended also when stderr cannot be written.

When `swift` has ended, its output SHALL have 15 seconds, or the silence limit if that is shorter, to end as well. A process that has left the tree of the run SHALL NOT keep the runner waiting for longer, whether it writes or not: the exit status is 1 then.

The limit is on silence, not on the length of the run; every piece of output counts, also without a line end, at the time the run writes it. How fast the output of the runner is read SHALL NOT decide the result, and a run that hangs SHALL be ended also while nobody reads; the runner itself then still waits until its output has been read. When its output cannot be written, the line that says that the run passed included, the exit status SHALL be 1, whatever the exit status of `swift` was, and stderr SHALL say so.

The output SHALL be passed on as it came, byte by byte and whatever the locale, except that CR and CR LF count as line ends and are written as LF. A byte that is no UTF-8 SHALL NOT end the run.

The limit SHALL be 30 minutes, or the number of seconds in `UNIT_TEST_SILENCE_LIMIT`. A value that is not a number above 0 and at most 86400 SHALL be refused with exit status 2 before the tests start.

#### Scenario: A test never returns

- **WHEN** a test does not return, and nothing is written for the silence limit
- **THEN** the run is ended, stderr names the last lines, and the exit status is 1

##### Example: a test process in a group of its own

- **GIVEN** a test process that ignores SIGTERM, has a process group of its own, and was started by a process that `swift` started
- **WHEN** it has written the line "Test Case testStuck started." and "HALF" without a line end, and nothing more for the limit
- **THEN** it is ended, stdout and stderr contain both, and the exit status is 1

##### Example: a process that left the tree holds the output

- **GIVEN** a `swift` that has ended, and a process it started that still holds the output open
- **WHEN** the time for the output to end has passed, whether that process writes meanwhile or not
- **THEN** the runner exits with status 1 while that process still runs, and stderr says that a process still holds the output

##### Example: it closed its output

- **GIVEN** a `swift` that closes its output and does not end
- **WHEN** the limit has passed
- **THEN** it is ended, stderr says that it did not end, and the exit status is 1

##### Example: nobody reads the runner

- **GIVEN** a `swift` that writes more than a pipe holds and then hangs, and a runner whose output nobody reads
- **WHEN** the limit has passed
- **THEN** `swift` is ended while its output is still unread; whoever reads later gets all of it, and the exit status is 1

##### Example: the time for the output to end

| Silence limit | `swift` has ended, its output is still open: ended after |
| ------------- | -------------------------------------------------------- |
| 1800 s | 15 s |
| 6 s | 6 s |

#### Scenario: A long run that keeps writing

- **WHEN** a run takes longer than the silence limit, and no pause in its output is as long
- **THEN** it is not ended

##### Example: lines, and dots without a line end

- **GIVEN** a run that writes a line, or a "." without a line end, now and then
- **WHEN** each pause is shorter than the limit and the run is longer than it
- **THEN** the run is not ended, and it passes with its summary

##### Example: its output is read late

- **GIVEN** a run that passes and writes more than a pipe holds
- **WHEN** nobody reads the output of the runner until the limit has passed
- **THEN** the whole output arrives, and the exit status is 0

#### Scenario: What is read
- **WHEN** a run that passes writes bytes that are no UTF-8, or other line ends than LF
- **THEN** its summary is found, and the exit status is 0, unless what it writes cannot be passed on

##### Example: other bytes and line ends

| Before the summary, in a UTF-8 and in a Latin-1 locale | Result |
| ------------------ | ------ |
| the bytes FF FE and LF | passes, written as they are |
| `50%` and CR | passes, written with LF |
| lines that end with CR LF | passes, written with LF |
| `é中` | passes, written as it is |

##### Example: the reader has gone

| The reader goes | `swift` ends with | Exit status, and stderr |
| --- | --- | --- |
| before the first line | 0, 1 or 2 | 1, says that the output could not be passed on |
| after the last line of the run, before the line that says it passed | 0 | 1, says that the output could not be passed on |

#### Scenario: The processes cannot be listed

- **WHEN** a run is ended and the list of processes cannot be read
- **THEN** `swift` is ended, and stderr says that some processes of the run may still run

##### Example: ps fails

- **GIVEN** a run that says nothing, and a `ps` that ends with status 1, prints nothing or no list, or is missing
- **WHEN** the limit has passed
- **THEN** `swift` is ended, and stderr says that some processes may still run

#### Scenario: The limit is set

- **WHEN** `UNIT_TEST_SILENCE_LIMIT` is set
- **THEN** its value is the limit in seconds, or is refused before the tests start

##### Example: values

| `UNIT_TEST_SILENCE_LIMIT` | Result |
| ------------------------- | ------ |
| 86400 | the limit is one day |
| 86401, 1e10, inf, nan, 0, -1, x, empty | refused, exit status 2 |

##### Example: no value

- **GIVEN** no `UNIT_TEST_SILENCE_LIMIT`
- **WHEN** the tests are run
- **THEN** the limit is 1800 seconds
