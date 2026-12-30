## Why

The line that says that a run passed had come to stand before the list of the slowest tests; on `main` it is the last line. The exit status was still 120 when the reader of both stdout and stderr had gone. The runner ended a run whose output it could not write, and the specification did not say so. The last bytes of a run that was ended could be lost.

## What Changes

- The verdict is the last line again.
- When its output cannot be written, the runner ends the run at once, and its exit status is 1 whatever has gone.
- Lines are cut as bytes, so nothing is held back that a run which is ended would lose.
- The test for a runner that nobody reads fails when the process is not ended while its output is unread.

## Impact

- Affected specs: unit-tests
- Affected code:
  - Modified: scripts/run-unit-tests.py, Tests/unit-runner-test.py
