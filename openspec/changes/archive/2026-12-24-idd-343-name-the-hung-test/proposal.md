## Why

A unit test run that hangs is ended after 30 minutes since #453, but the message could not say which test it was: into a pipe XCTest writes in blocks, so the last line that came named a test of long ago. The run that hung for 8 hours (#343) could not be explained for that reason.

## What Changes

- `scripts/run-unit-tests.py` runs the tests with `NSUnbufferedIO=YES`, so each line comes at once.
- The message names the tests that had started and not ended.

## Impact

- Affected specs: unit-tests
- Affected code: scripts/run-unit-tests.py, Tests/unit-runner-test.py
