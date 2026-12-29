## Why

The runner of the unit tests encoded what it wrote. In a locale that is not UTF-8, a run that passed ended with an error when a test had printed a character outside that locale. And while nobody read the output of the runner, a test that hung was not ended.

## What Changes

- The output is passed on as bytes, unchanged except for the line ends, by a thread of its own. The rest of the runner does not wait for it before the run has ended.
- When the output cannot be written any more, the run fails and says so, without a Python traceback.
- A `ps` that prints nothing counts as no list.

## Impact

- Affected specs: unit-tests
- Affected code:
  - Modified: scripts/run-unit-tests.py, Tests/unit-runner-test.py, Tests/SafariBrowserTests/MCPPersistentRunnerTests.swift, Tests/SafariBrowserTests/BoundedDialogProbeTests.swift, Tests/SafariBrowserTests/BoundedAXWorkerTests.swift
