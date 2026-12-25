## Why

The second review of #364 found that an older requirement forbids the second reading that the new one asks for, that moving the current tab while its window is read could still pair the name with the title of its neighbour, and that a window which closed during the second reading failed the whole listing.

## What Changes

- One reading ends with the name and the number of the current tab, and the older requirement says what a reading is.
- A complete reading stays when a later one fails.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `window-enumeration`: what one reading is, when a window is read again, and what stays when it closes

## Impact

- Affected specs: window-enumeration
- Affected code:
  - Modified: Sources/SafariBrowser/SafariBridge.swift, Sources/SafariBrowser/UrlMatcher.swift, Tests/SafariBrowserTests/WindowProfileTests.swift, Tests/SafariBrowserTests/WindowEnumerationBatchingTests.swift, Tests/SafariBrowserTests/ZeroTabWindowGuardTests.swift, CHANGELOG.md
  - New: (none)
  - Removed: (none)
