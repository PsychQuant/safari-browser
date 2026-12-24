## ADDED Requirements

### Requirement: A unit test run that says nothing is ended

`scripts/run-unit-tests.py` SHALL end a run that has written no output for the silence limit, and SHALL exit with status 1. It SHALL write to stderr that there was no output for that time, and the last lines that were written. The processes of the run SHALL be ended with it, also those in a process group of their own. A process that has left the tree of the run SHALL NOT keep the runner waiting.

The limit is on silence, not on the length of the run. It SHALL be 30 minutes, or the number of seconds in `UNIT_TEST_SILENCE_LIMIT`. A value that is not a number above 0 and at most 86400 SHALL be refused with exit status 2 before the tests start.

#### Scenario: A test never returns

- **WHEN** a test does not return, and nothing is written for the silence limit
- **THEN** the run is ended, stderr names the last lines, and the exit status is 1

##### Example: a test process in a group of its own

- **GIVEN** a test process that ignores SIGTERM and has a process group of its own
- **WHEN** it has written "Test Case testStuck started." and nothing more for the limit
- **THEN** it is ended, stderr contains that line, and the exit status is 1

##### Example: a process that left the tree holds the output

- **GIVEN** a `swift` that has ended, and a process it started that still holds the output open
- **WHEN** nothing is written for the limit
- **THEN** the runner exits with status 1 while that process still runs

#### Scenario: A long run that keeps writing

- **WHEN** a run takes longer than the silence limit, and no pause in its output is as long
- **THEN** it is not ended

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
