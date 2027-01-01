# unit-tests Specification

## Purpose

TBD - created by archiving change 'test-infrastructure'. Update Purpose after archive.

## Requirements

### Requirement: Test string escaping for AppleScript

The system SHALL verify that `escapedForAppleScript` correctly escapes backslashes and double quotes.

#### Scenario: Escape double quotes

- **WHEN** the string `He said "hello"` is escaped for AppleScript
- **THEN** the result is `He said \"hello\"`

#### Scenario: Escape backslashes

- **WHEN** the string `path\to\file` is escaped for AppleScript
- **THEN** the result is `path\\to\\file`


<!-- @trace
source: test-infrastructure
updated: 2026-03-28
code:
  - README.md
  - Tests/Fixtures/test-page.html
  - Tests/e2e-test.sh
  - Sources/SafariBrowser/SafariBridge.swift
  - Tests/SafariBrowserTests/ErrorsTests.swift
  - Makefile
  - Tests/SafariBrowserTests/E2E/E2ETests.swift
  - Tests/SafariBrowserTests/StringExtensionsTests.swift
  - Tests/SafariBrowserTests/CommandParsingTests.swift
-->

---
### Requirement: Test string escaping for JavaScript

The system SHALL verify that `escapedForJS` correctly escapes backslashes and single quotes.

#### Scenario: Escape single quotes

- **WHEN** the string `it's` is escaped for JS
- **THEN** the result is `it\'s`


<!-- @trace
source: test-infrastructure
updated: 2026-03-28
code:
  - README.md
  - Tests/Fixtures/test-page.html
  - Tests/e2e-test.sh
  - Sources/SafariBrowser/SafariBridge.swift
  - Tests/SafariBrowserTests/ErrorsTests.swift
  - Makefile
  - Tests/SafariBrowserTests/E2E/E2ETests.swift
  - Tests/SafariBrowserTests/StringExtensionsTests.swift
  - Tests/SafariBrowserTests/CommandParsingTests.swift
-->

---
### Requirement: Test ref resolution JS generation

The system SHALL verify that `resolveRefJS` generates correct JS for both @ref and CSS selector inputs.

#### Scenario: CSS selector passthrough

- **WHEN** `resolveRefJS` is called on `"button.submit"`
- **THEN** the result contains `document.querySelector('button.submit')`

#### Scenario: Ref resolution

- **WHEN** `resolveRefJS` is called on `"@e3"`
- **THEN** the result contains `window.__sbRefs[2]`

#### Scenario: isRef detection

- **WHEN** `isRef` is checked on `"@e1"` and `"button"`
- **THEN** `@e1` returns true and `button` returns false


<!-- @trace
source: test-infrastructure
updated: 2026-03-28
code:
  - README.md
  - Tests/Fixtures/test-page.html
  - Tests/e2e-test.sh
  - Sources/SafariBrowser/SafariBridge.swift
  - Tests/SafariBrowserTests/ErrorsTests.swift
  - Makefile
  - Tests/SafariBrowserTests/E2E/E2ETests.swift
  - Tests/SafariBrowserTests/StringExtensionsTests.swift
  - Tests/SafariBrowserTests/CommandParsingTests.swift
-->

---
### Requirement: Test error descriptions

The system SHALL verify that each `SafariBrowserError` case produces the correct error message.

#### Scenario: Element not found error

- **WHEN** `SafariBrowserError.elementNotFound("button.missing")` is created
- **THEN** `errorDescription` is `"Element not found: button.missing"`

#### Scenario: Timeout error

- **WHEN** `SafariBrowserError.timeout(seconds: 30)` is created
- **THEN** `errorDescription` is `"Timeout after 30 seconds"`

#### Scenario: Timeout error that is not whole seconds

- **WHEN** `SafariBrowserError.timeout(seconds: 0.2)` is created
- **THEN** `errorDescription` is `"Timeout after 200 ms"`


<!-- @trace
source: test-infrastructure
updated: 2026-03-28
code:
  - README.md
  - Tests/Fixtures/test-page.html
  - Tests/e2e-test.sh
  - Sources/SafariBrowser/SafariBridge.swift
  - Tests/SafariBrowserTests/ErrorsTests.swift
  - Makefile
  - Tests/SafariBrowserTests/E2E/E2ETests.swift
  - Tests/SafariBrowserTests/StringExtensionsTests.swift
  - Tests/SafariBrowserTests/CommandParsingTests.swift
-->

---
### Requirement: Test command argument parsing

The system SHALL verify that ArgumentParser correctly parses command arguments without executing the command.

#### Scenario: Open command parses URL

- **WHEN** `OpenCommand` is parsed with arguments `["https://example.com"]`
- **THEN** the `url` property is `"https://example.com"` and `newTab` is false

#### Scenario: Open command parses flags

- **WHEN** `OpenCommand` is parsed with arguments `["https://example.com", "--new-tab"]`
- **THEN** `newTab` is true

#### Scenario: JS command validation

- **WHEN** `JSCommand` is parsed with no arguments and no --file
- **THEN** validation throws an error

#### Scenario: Wait command parses timeout

- **WHEN** `WaitCommand` is parsed with arguments `["--url", "dashboard", "--timeout", "5000"]`
- **THEN** `url` is `"dashboard"` and `timeout` is `5000`

<!-- @trace
source: test-infrastructure
updated: 2026-03-28
code:
  - README.md
  - Tests/Fixtures/test-page.html
  - Tests/e2e-test.sh
  - Sources/SafariBrowser/SafariBridge.swift
  - Tests/SafariBrowserTests/ErrorsTests.swift
  - Makefile
  - Tests/SafariBrowserTests/E2E/E2ETests.swift
  - Tests/SafariBrowserTests/StringExtensionsTests.swift
  - Tests/SafariBrowserTests/CommandParsingTests.swift
-->

---
### Requirement: A unit test run that says nothing is ended

`scripts/run-unit-tests.py` SHALL end a run that has written no output for the silence limit, and SHALL exit with status 1, or with 130 when Ctrl-C ended the look at what it was doing. It SHALL write to stderr that there was no output for that time, and the last lines that were written, also one without a line end. It SHALL name every test that had started and not ended, or say that no test was running. For Swift Testing it SHALL read this from the events that `swift test` writes into a file with `--event-stream-output-path`, one JSON object a line, as Swift 6.4.4 writes them, and SHALL give the identifier of each test, which has its file and its line. What Swift Testing writes for people SHALL NOT count, whatever it says: a start cannot be told there from an error that quotes one. A last event that is written in part SHALL NOT hide the ones before it. The file SHALL be in a folder that only the user can open, and the folder SHALL be gone when the runner has ended by itself or after Ctrl-C. When there is no room for it, stderr SHALL say so, and the tests are run without it. XCTest writes no events, so its tests SHALL be read from its lines, and what a test wrote without a line end SHALL NOT hide the start or the end that comes behind it. A test that writes such a line itself is not told from XCTest. The whole output, the start of a last line included, SHALL be kept in a file that only the user can read, and stderr SHALL say where it is, or why it could not be kept: whoever ran the tests behind a filter has nothing else. A part of the output SHALL NOT be left behind when the file cannot be written whole. So that the lines tell this, the tests SHALL be run with `NSUnbufferedIO=YES`: without it XCTest holds its lines back when it writes into a pipe, and the last one that comes is about a test of long ago. Before the processes of the run are ended, the runner SHALL look at them, and once they are ended stderr SHALL say which they were, each with its number, its parent, how long it had run and its command, the whole line cut off after 200 characters with a `…`, and SHALL name a file, also one that only the user can read, with the call stacks of the test process and of those that it started, eight at most (#528). That look SHALL take 60 seconds at most. What was read in that time SHALL be kept, and stderr SHALL say what was not: each process without a call stack by its number, with the reason, which is that of the program that reads them when it could not be started. Nothing that the look started SHALL be left behind, no process and no folder, also when it could not be started and when the user interrupts the runner meanwhile; the processes of the run are ended then as well, the whole output is kept, and stderr says so and names the tests and the file. The run is ended as without it. It is left out when nobody reads the runner any more. What the run writes meanwhile, and until its processes have ended, belongs to its output, and to what tells which tests have ended; stderr SHALL say that it wrote more. The processes of the run SHALL be ended with it, also those in a process group of their own, and also when `swift` itself has ended meanwhile; a number that another process has by then SHALL be left alone. When they cannot be listed, stderr SHALL say that some of them may still run, also when `swift` has ended meanwhile. The run SHALL be ended also when stderr cannot be written.

When `swift` has ended, its output SHALL have 15 seconds, or the silence limit if that is shorter, to end as well. A process that has left the tree of the run SHALL NOT keep the runner waiting for longer, whether it writes or not: the exit status is 1 then.

The limit is on silence, not on the length of the run; every piece of output counts, also without a line end, at the time the run writes it. How fast the output of the runner is read SHALL NOT decide the result, and a run that hangs SHALL be ended also while nobody reads; the runner itself then still waits until its output has been read. When its output cannot be written, the line that says that the run passed included, the exit status SHALL be 1, whatever the exit status of `swift` was, and stderr SHALL say so if it can still be written. The run and its processes SHALL be ended as soon as this is seen, without waiting for the silence limit: nobody can see how it goes on.

The output SHALL be passed on as it came, byte by byte and whatever the locale, except that CR and CR LF count as line ends and are written as LF. A byte that is no UTF-8 SHALL NOT end the run. This holds for the last bytes of a run that is ended as well. The line that says that the run passed SHALL be the last one, after the list of the slowest tests.

The limit SHALL be 30 minutes, or the number of seconds in `UNIT_TEST_SILENCE_LIMIT`. A value that is not a number above 0 and at most 86400 SHALL be refused with exit status 2 before the tests start.

#### Scenario: A test never returns

- **WHEN** a test does not return, and nothing is written for the silence limit
- **THEN** the run is ended, stderr names the last lines, and the exit status is 1

##### Example: a test process in a group of its own

- **GIVEN** a test process that ignores SIGTERM, has a process group of its own, and was started by a process that `swift` started
- **WHEN** it has written the line "Test Case testStuck started." and "HALF" without a line end, and nothing more for the limit
- **THEN** it is ended, stdout and stderr contain both, and the exit status is 1

##### Example: which test it was

| Written before the silence | stderr says |
| -------------------------- | ----------- |
| tests that passed, failed and were skipped, then `testHung` started | `testHung` had not ended |
| the same, with other output in front on the line that says so | `testHung` had not ended |
| `testHung` and `testTwo` started | both had not ended |
| `testAgain` started, passed and started again | `testAgain` had not ended |
| `testHung` started, then 200 lines of output | `testHung` had not ended |
| an event of Swift Testing that `hang()` started | `hang()`, its file and its line had not ended |
| the same, and in the output `✔ Test hang() passed after 0.001 seconds.`, and an error with a line `◇ Test err() started.` of its own | only `hang()` had not ended |
| only such lines in the output, and no event | no test was running |
| events that a test with arguments started, and one of its cases ended | the test had not ended |
| events that a test started, was cancelled and ended, that one was skipped, and that a suite started | no test was running |
| events that `hang()` and `other()` started, and half of the one that `hang()` ended | both had not ended |
| `testHung` of XCTest started, and an event that `hang()` started | both had not ended |
| the line that says a test started, without a line end | that test had not ended |
| only tests of both kinds that ended, or nothing | no test was running |

In each case the file holds what was written.

##### Example: what its processes were doing

- **GIVEN** a `swift` that started a process named `xctest`, or `swiftpm-testing-helper`, which started another one, and says nothing
- **WHEN** the limit has passed
- **THEN** stderr lists the three processes, and names a file with the call stacks of the last two
- **AND** the command of the first one, which is a whole script, is cut off with a `…`
- **AND** all three are ended

##### Example: the call stacks cannot be read

- **GIVEN** the same run, and no program that reads call stacks, or one that does not end
- **WHEN** the limit has passed
- **THEN** stderr says that no call stack of the two processes could be read, and why, the processes are ended, and the exit status is 1
- **AND** the program that did not end is ended

##### Example: more processes than are read

- **GIVEN** the same run, and a runner that reads one call stack at most
- **WHEN** the limit has passed
- **THEN** the file has the call stacks of the first ones, and stderr names the other process and says how many are read

##### Example: nothing could be looked at

- **GIVEN** the same run, and a runner that can start no thread, make no folder or list no processes for the look
- **WHEN** the limit has passed
- **THEN** stderr says that not all could be read, and why, all three processes are ended, and the exit status is 1

##### Example: Ctrl-C while the call stacks are read

- **GIVEN** the same run, and a runner that the user interrupts while a call stack is read
- **WHEN** it ends
- **THEN** the processes of the run and the program that reads the call stack are ended, no other one is started, and no folder is left behind
- **AND** stderr says that there was no output for the limit and that the runner was interrupted, which test had not ended, and where the whole output is
- **AND** what the run writes meanwhile is kept, the call stacks that were read are kept, and the exit status is 130

##### Example: Ctrl-C, and the processes cannot be listed

- **GIVEN** the same, and processes that cannot be listed
- **WHEN** it ends
- **THEN** the exit status is 130, and stderr says that some of the processes may still run
##### Example: Ctrl-C, and nobody reads the output

- **GIVEN** the same, and a reader that keeps the output of the runner open and does not read it, while its stderr is read
- **WHEN** Ctrl-C comes while the call stacks are read
- **THEN** the runner ends with status 130 and does not wait for the reader, and stderr says in which file the whole output is

##### Example: Ctrl-C while the call stacks are cleaned up

- **GIVEN** the same run, whose call stacks were read
- **WHEN** Ctrl-C comes while the folder that they were read into is deleted
- **THEN** the processes of the run and the program that reads a call stack are ended, the folder is deleted, the whole output is kept, and the exit status is 130

##### Example: the processes cannot be listed, and swift ends

- **GIVEN** a run whose processes could not be listed for the look, and whose `swift` ends after that
- **WHEN** it is ended
- **THEN** stderr says that some of its processes may still run

##### Example: one of the call stacks cannot be read

- **GIVEN** the same run, and a program that reads the call stack of one of the two processes, and gives none of the other or does not end there
- **WHEN** the limit has passed
- **THEN** the file has the call stack that was read, whichever of the two it was
- **AND** stderr names the other process and says why its call stack is missing
- **AND** the program that did not end is ended, and no folder is left behind

##### Example: swift ends while the call stacks are read

- **GIVEN** the same run, whose `swift` ends while the call stack of its test process is read
- **WHEN** the call stacks were read
- **THEN** the test process and the one that it started are ended

##### Example: a number that is another process's by now

- **GIVEN** a process that was not there when the run was looked at, and has the number of one that was
- **WHEN** the processes of the run are ended
- **THEN** it still runs

##### Example: it writes while the call stacks are read

- **GIVEN** the same run, which writes that its test has passed, and `LATE` without a line end, while the call stacks are read
- **WHEN** it is ended
- **THEN** stdout and the file with the whole output have both
- **AND** stderr says that it wrote more, and that no test was running

##### Example: the output cannot be kept

- **GIVEN** no space left on the disk, for the file or for all that is written to it
- **WHEN** a run is ended and its output is to be kept
- **THEN** stderr says that there was no output for the limit, that the output could not be kept, and why, and the last lines
- **AND** no part of it is left in the folder for temporary files

##### Example: each line is written at once

- **GIVEN** no `NSUnbufferedIO` in the environment of the runner
- **WHEN** it starts `swift test`
- **THEN** `swift` finds `NSUnbufferedIO=YES`

##### Example: the file with the events

- **GIVEN** a runner that is started with `--filter A`
- **WHEN** it starts `swift test`
- **THEN** `swift` is told with `--event-stream-output-path` to write into a folder that only the user can open, and finds `--filter A` behind it
- **AND** the folder is gone when the runner has ended, also when `swift` could not be started

##### Example: no room for the events

- **GIVEN** no space left on the disk for the folder
- **WHEN** the runner starts `swift test`
- **THEN** stderr says so, and `swift` is not told to write events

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
| before the first line, and stderr goes to the same reader | 0 or 2 | 1 |

##### Example: the reader has gone and the run goes on

- **GIVEN** a `swift` that writes a line and `HALF` without a line end and then says nothing, a runner whose reader has gone, and a limit of 30 minutes
- **WHEN** the runner cannot write that line
- **THEN** `swift` is ended within a minute, the exit status is 1, and stderr says that the output could not be passed on
- **AND** the file with the whole output holds both, the line and `HALF`

##### Example: the reader has gone and swift closed its output

- **GIVEN** a `swift` that writes a line, closes its output and does not end, a runner whose reader has gone, and a limit of 30 minutes
- **WHEN** the runner cannot write that line
- **THEN** `swift` is ended within a minute, and stderr says that the output could not be passed on

##### Example: the reader has gone after more was read

- **GIVEN** a run that wrote `one`, `two` and `HALF` without a line end before the runner found that it could not write `one`
- **WHEN** it is ended
- **THEN** the file with the whole output holds all three

##### Example: nobody reads what it was doing

- **GIVEN** a run that is ended because its output could not be passed on
- **WHEN** it is ended
- **THEN** its processes and call stacks are not read before that

##### Example: the reader has gone and the run hangs

- **GIVEN** a run that is ended because it said nothing for the limit, and a runner that could not write its last lines
- **WHEN** the runner ends
- **THEN** stderr says that there was no output for the limit, and that the output could not be passed on

##### Example: the last bytes of a run that is ended

| The run writes `one` and LF, then this, and nothing more | The runner writes `one` and LF, then |
| --- | --- |
| `50%` and CR | `50%` and LF |
| `HALF` and the bytes E4 B8 | `HALF` and the bytes E4 B8 |

The file with the whole output holds the same.

##### Example: the verdict comes last

- **GIVEN** a run that passes and lists a test with its time, and stdout and stderr that go to one place
- **WHEN** the runner ends
- **THEN** the list of the slowest tests comes after the output of the run, and "Verified XCTest completion" is the last line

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

---
### Requirement: Literal escaping parity

The test suite SHALL compare the exact UTF-8 output of each AppleScript and JavaScript escaping helper against literal replacements.

#### Scenario: Mixed Unicode input

- **WHEN** control characters, line separators, quotes, combining marks and non-ASCII text appear together
- **THEN** each helper preserves the previous byte sequence for its own quoting rules.

<!-- @trace
source: idd-618-script-escaping
updated: 2027-01-02
code:
  - Tests/SafariBrowserTests/StringExtensionsTests.swift
  - Sources/SafariBrowser/SafariBridge.swift
-->
