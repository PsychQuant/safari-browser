## Why

The third review of #528, #535, #536, #537, #538, #541, #543 and #546 found, for the third time, that a text can look like the start or the end of a test: an error of several lines, whose later lines have no indent. So which test of Swift Testing hangs is no longer read from the text at all: `swift test` writes its events into a file, and the runner reads that. It also found that nothing was kept of the output when somebody pressed Ctrl-C while the call stacks were read, that a folder could stay behind then, that a long command was cut off without a sign, and that no test held the limit of 60 seconds.

## What Changes

- Which test of Swift Testing hangs comes from the events that `swift test` writes into a file, and its name has the file and the line. The lines for people are not looked at.
- After Ctrl-C the whole output is kept, and stderr names the tests that had not ended.
- A command of more than 200 characters ends with a `…`.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `unit-tests`: where the runner reads which test of Swift Testing hangs, what Ctrl-C leaves, and how a long command is shown

## Impact

- Affected specs: unit-tests
- Affected code:
  - Modified: scripts/run-unit-tests.py, Tests/unit-runner-test.py, Tests/SafariBrowserTests/BoundedDialogProbeTests.swift
  - New: (none)
  - Removed: (none)
