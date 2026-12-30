## Why

The script that runs the unit tests read the output and wrote it on in one thread, while a second one watched the time. When nobody read what it wrote, a run that had passed was reported as failed, with the wrong reason. It also read bytes and line ends in another way than before, which nothing stated.

## What Changes

- One thread only reads the output, and the time is measured there. The main thread writes the lines on and decides. The watching thread is gone.
- A byte that is no UTF-8 is replaced. CR and CR LF are line ends, as before.
- A `ps` that fails counts as no list of processes.
- A `swift` that has ended is not sent a signal any more.

## Impact

- Affected specs: unit-tests
- Affected code:
  - Modified: scripts/run-unit-tests.py, Tests/unit-runner-test.py, Tests/SafariBrowserTests/MCPPersistentRunnerTests.swift
