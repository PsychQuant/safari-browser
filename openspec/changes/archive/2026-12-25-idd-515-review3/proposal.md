## Why

With main merged in, the fourth review of #515 found that `click --mark-tab` left its marker on a tab that is still open when a window without a tab came to the front before the click. #476 knows the marked tab by its window; #515 took it to be the one in front.

## What Changes

- When no tab is in front any more, the marked tab is looked for in the window where it was marked, and its title is put back. When it is gone, the usual line says so.
- The tabs of other windows are not read for that.
- The changelog had one entry twice after the merge.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `tab-ownership-marker`: where the marked tab is looked for when no tab is in front
- `document-targeting`: what is asked again when no tab is in front

## Impact

- Affected specs: tab-ownership-marker, document-targeting
- Affected code:
  - Modified: Sources/SafariBrowser/SafariBridge.swift, Tests/SafariBrowserTests/MarkedTabNavigatesTests.swift, Tests/SafariBrowserTests/ZeroTabWindowGuardTests.swift, CHANGELOG.md
  - New: (none)
  - Removed: (none)
