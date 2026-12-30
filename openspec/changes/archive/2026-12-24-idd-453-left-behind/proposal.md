## Why

A process that `swift` left behind held the runner for as long as it went on writing. The runner also failed to end a run when its message could not be written, and said nothing when some processes might remain.

## What Changes

- Once `swift` has ended, its output has 15 seconds to end, whatever is written.
- The processes are ended before the message is written. The message says when they could not be listed.
- Output counts without a line end.

## Impact

- Affected specs: unit-tests
- Affected code:
  - Modified: scripts/run-unit-tests.py, Tests/unit-runner-test.py
