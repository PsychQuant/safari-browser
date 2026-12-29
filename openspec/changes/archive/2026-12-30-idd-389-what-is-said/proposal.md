## Why

The review of the change for #389 found two sentences that say more than is known: the same error every time was said to mean a tab that Safari cannot read, though a tab that opens and closes at the same moment of each read does the same, and the window that is read at two positions was named wrongly.

## What Changes

- The error of `documents` says that a tab or window that Safari cannot read is one possible cause
- The specification says which window is read at two positions

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `document-listing`: what the error says
- `window-enumeration`: which window is read twice

## Impact

- Affected specs: document-listing, window-enumeration
- Affected code:
  - Modified: Sources/SafariBrowser/SafariBridge.swift
  - New: (none)
  - Removed: (none)
