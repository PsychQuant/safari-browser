## Why

A panel that prints shows nothing but the button that cancels it. When that one could not be read in time, the listing said that the panel may be the one that saves a file (#358, #339). The elements that tell two panels apart are held where the caller has them, which the specification did not say.

## What Changes

- A sheet is reported as empty only when it answered that it has no button that cancels it
- What the caller gets of an element can be compared and not used

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `global-dialog-inspection`: when a sheet is reported as empty, and what tells two panels apart

## Impact

- Affected specs: global-dialog-inspection
- Affected code:
  - Modified: Sources/SafariBrowser/SafariBridge.swift, Sources/SafariBrowser/Utilities/DialogTreeScanner.swift, Sources/SafariBrowser/Utilities/WindowDialogObservation.swift, Sources/SafariBrowser/Utilities/BoundedDialogProbe.swift
  - New: (none)
  - Removed: (none)
