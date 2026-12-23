## Why

A script that times out on a background tab ended with a hint about Console.app and System Events, although the tool had already found that the tab was in the background (#392).

## What Changes

- After a timeout, the background-tab warning says that the target was in the background when checked, that the command ran out of time, what may be the reason, and what to do.
- The warning after an empty `get text` and the timeout error stay as they are.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `background-tab-diagnostics`: "Background target hint after failure"

## Impact

- Affected specs: `background-tab-diagnostics`
- Affected code:
  - Modified: `Sources/SafariBrowser/Utilities/BackgroundTabDiagnostics.swift`, `Sources/SafariBrowser/SafariBridge.swift`, `README.md`, `CHANGELOG.md`
  - New: (none)
  - Removed: (none)
