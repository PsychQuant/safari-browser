## Why

Each command looks for a dialog in the window it is about, down to five levels. In Safari 27.4 the page and its scroll bar are at level 6, so the look never reached the end of a window: it answered "unprobed", and nearly every command printed "dialog probe could not inspect window id N completely" (#187). A warning that is always there says nothing when a dialog could not be seen.

## What Changes

- The look goes down eight levels, as `dialog list` and `documents` do. The page is not entered, and the limits of time and of nodes stay.
- The text and the buttons of a dialog come from its first five levels, as before.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `blocking-dialog-probe`: how far the look goes, and a window that is read whole

## Impact

- Affected specs: blocking-dialog-probe
- Affected code:
  - Modified: Sources/SafariBrowser/Utilities/BoundedDialogProbe.swift, Tests/SafariBrowserTests/BoundedDialogProbeTests.swift, CHANGELOG.md
  - New: (none)
  - Removed: (none)
