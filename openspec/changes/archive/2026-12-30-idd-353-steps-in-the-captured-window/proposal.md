## Why

The page steps of `screenshot` looked a window up by its position again when its id could not be read at the start, so a window raised in between was measured and scrolled in place of the one that was captured. A sentence about pages that change their own address, and the list of the commands whose error stays within a profile, were not exact.

## What Changes

- The page steps of a window named by its position run in the window that was found for the capture
- The list of callers that pass the profile has `open`
- What two tabs that differ only behind `#` mean for the check is said

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `document-targeting`: what the page steps of `screenshot` name when a window is named by its position, `open` in the closed list, tabs that differ only behind `#`
- `screenshot`: the page steps run in the window that is captured

## Impact

- Affected specs: document-targeting, screenshot
- Affected code:
  - Modified: Sources/SafariBrowser/Commands/ScreenshotCommand.swift, Sources/SafariBrowser/SafariBridge+WindowLevel.swift
  - New: (none)
  - Removed: (none)
