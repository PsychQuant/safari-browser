## Why

The second review found that the warning about a raised window was printed before the switch that can fail, that a scenario had the two steps in the old order, and that the requirement promised more than a position can.

## What Changes

- The warning comes after the window was raised.
- The scenario and the requirement say what happens, including a tab that took the place of the one that closed.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `navigation`: the order of focusing a tab in a background window

## Impact

- Affected specs: navigation
- Affected code:
  - New: (none)
  - Modified: Sources/SafariBrowser/SafariBridge.swift, Tests/SafariBrowserTests/OpenNewTabWindowTests.swift
  - Removed: (none)
