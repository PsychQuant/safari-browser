## Why

A unit test that never returns held the test run, and the CI gate, for ever: nothing outside the test had a limit.

## What Changes

- `scripts/run-unit-tests.py` ends a run that has written nothing for 30 minutes, and reports it as failed.
- `UNIT_TEST_SILENCE_LIMIT` sets another limit in seconds. A value that cannot be one is refused before the tests start.

## Impact

- Affected specs: unit-tests
- Affected code:
  - Modified: scripts/run-unit-tests.py, Tests/unit-runner-test.py
