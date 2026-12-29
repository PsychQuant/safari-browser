## Why

The requirement about reading the document list again named two callers. `open --new-window --profile --allow-hid` reads the list in the same way before it presses the menu item.

## What Changes

- The two requirements and the changelog name the third caller, and tests hold it

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `document-listing`: the third caller
- `window-enumeration`: the third caller

## Impact

- Affected specs: document-listing, window-enumeration
- Affected code:
  - Modified: Sources/SafariBrowser/SafariBridge.swift, Tests/SafariBrowserTests/DocumentsRereadTests.swift, Tests/SafariBrowserTests/PageVisibilityTests.swift, CHANGELOG.md
  - New: (none)
  - Removed: (none)
