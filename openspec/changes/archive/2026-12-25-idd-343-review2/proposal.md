## Why

The second review of #343 found that the test for an output that cannot be kept did not look at stderr, that a cancelled test of Swift Testing was named as one that still runs, that a name with "failed after 30 seconds" hid its test, and that the file with the whole output lost the start of a last line when the reader had gone.

## What Changes

- The end of a line of Swift Testing is told by the end of the line, and a cancelled test has ended.
- The file holds the start of a last line in every case, and no part of a file is left when the disk is full.
- The tests run the end of a run as a whole, and compare the file byte by byte.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `unit-tests`: which lines end a test of Swift Testing, and what the file with the output holds

## Impact

- Affected specs: unit-tests
- Affected code:
  - Modified: scripts/run-unit-tests.py, Tests/unit-runner-test.py
  - New: (none)
  - Removed: (none)
