## Why

The first review of #343 found that a hung test of Swift Testing was reported as "No test was running.", that no test held a test that wrote many lines before it hung, and that the output of the run was not kept, which the issue asks for.

## What Changes

- Tests of Swift Testing are named as well.
- The whole output of a run that was ended is kept in a file, and stderr says where.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `unit-tests`: tests of Swift Testing, and the file with the output

## Impact

- Affected specs: unit-tests
- Affected code:
  - Modified: scripts/run-unit-tests.py, Tests/unit-runner-test.py
  - New: (none)
  - Removed: (none)
