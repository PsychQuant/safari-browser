## Why

With main merged in, the requirement of #493 about what is not paced had no test that names it.

## What Changes

- The requirement has a scenario for the two containers, with an example that a test carries out.
- A script is pinned as `exec` is when it starts, and each step looks at the tab it acts on, as main asks since #494.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `command-pacing`: an example for `exec` and `script run`, which add no wait of their own

## Impact

- Affected specs: command-pacing
- Affected code:
  - Modified: Sources/SafariBrowser/Commands/ScriptCommand.swift, Tests/SafariBrowserTests/CommandPacingBoundaryTests.swift
  - New: (none)
  - Removed: (none)
