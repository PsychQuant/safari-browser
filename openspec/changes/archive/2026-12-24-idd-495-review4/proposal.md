## Why

The fourth review of #490 found that a listing that ends after the 30 seconds and holds a window without a readable id still made the error name another window. The specification already forbids it; only the case inside the 30 seconds had an example and a test.

## What Changes

- The error names no window by its id when a window of the profile had no readable id, also when the listing ended late, and also when another window was seen before.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `page-visibility`: an example for the late listing

## Impact

- Affected specs: page-visibility
- Affected code:
  - Modified: Sources/SafariBrowser/Utilities/ProfileWindow.swift, Tests/SafariBrowserTests/PageVisibilityTests.swift, Tests/SafariBrowserTests/DaemonServeLoopTests.swift, CHANGELOG.md
  - New: (none)
  - Removed: (none)
