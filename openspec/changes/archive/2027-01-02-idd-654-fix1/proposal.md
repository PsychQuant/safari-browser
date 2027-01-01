## Why

`exec` performs a plain `wait` of a fixed time itself now. Two requirements still said that every step of such a script runs as its own command, which contradicts the requirement that allows the exception. The benchmark for starting a process per step used that very `wait`, so without a timing trace it started no child, and with one it started three: the difference looked like the cost of tracing.

## What Changes

- The requirements on a script that runs step by step name the exception.
- The requirement on local waits says exactly what a plain delay is.
- The benchmark uses a `wait` that still runs as its own command, with and without a trace.

## Impact

- Affected specs: script-exec, command-pacing, wait
- Affected code:
  - Modified: Sources/SafariBrowser/Exec/InProcessStepDispatcher.swift, scripts/benchmark-performance.py, Tests/benchmark-performance-test.py, docs/performance.md, CLAUDE.md
