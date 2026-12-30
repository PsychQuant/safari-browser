## Why

The first review of #364 found that a title that changes between the reading of the window name and of the titles can take a window of a named profile out of it, or give it a profile made of the text of the page. Before #364 such a window had its profile.

## What Changes

- The name is read before and after the titles, and a window whose name changed is read again, at most three times.
- `--profile` takes the name of a profile that holds a dash of its own.
- What stays open is listed.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `window-enumeration`: when a window is read again, and which names of profiles can be given

## Impact

- Affected specs: window-enumeration
- Affected code:
  - Modified: Sources/SafariBrowser/SafariBridge.swift, Sources/SafariBrowser/UrlMatcher.swift, Sources/SafariBrowser/Commands/TargetOptions.swift, Tests/SafariBrowserTests/WindowProfileTests.swift, Tests/SafariBrowserTests/TargetOptionsTests.swift, Tests/SafariBrowserTests/ZeroTabWindowGuardTests.swift, Tests/SafariBrowserTests/WindowEnumerationBatchingTests.swift, Tests/SafariBrowserTests/ListingTextEscapingTests.swift, Tests/smoke-test.sh, CHANGELOG.md, CLAUDE.md
  - New: (none)
  - Removed: (none)
