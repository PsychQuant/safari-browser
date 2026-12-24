## Why

The line that says that a run passed was written by another way than the output of the run. When the reader had gone, or a pipe that does not block was full, the exit status was 120. When `swift` had failed as well, the runner did not say that its output was lost.

## What Changes

- That line is passed on as the other output is, and a runner whose output cannot be written ends with 1 and says so.
- Two tests of the runner could wait for ever when the runner was wrong. Each has a limit now, and so has every test in the file.

## Impact

- Affected specs: unit-tests
- Affected code:
  - Modified: scripts/run-unit-tests.py, Tests/unit-runner-test.py, Tests/mcp-stdio.py, Tests/SafariBrowserTests/MCPPersistentRunnerTests.swift, Tests/SafariBrowserTests/BoundedAXWorkerTests.swift
