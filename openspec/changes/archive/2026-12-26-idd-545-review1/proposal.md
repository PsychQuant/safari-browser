## Why

The first review of #545 found that `click --mark-tab` still ended well with nothing clicked when a tab was loading, that it could mark and click another window of the profile when Safari gives no window an id, and that a requirement about `--window` said the contrary of what it does now.

## What Changes

- The page says that it is the marked one before its answer counts. A tab that gives no answer is no click, and the search goes on after it.
- What the page throws, for a selector that is not valid for one, is the error of the command.
- A window that Safari gives no id is not counted within the profile a second time.
- The errors name the window of the profile, or the marked tab, and say that a page may have been loaded anew.
- The requirement about `--window` names the four rules that do not hold for a click in a marked tab.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `tab-ownership-marker`: a tab that gives no answer, a selector that is not valid, a second look before the mark, and windows without an id
- `document-targeting`: which rules about `--window` do not hold for a click in a marked tab

## Impact

- Affected specs: tab-ownership-marker, document-targeting
- Affected code:
  - Modified: Sources/SafariBrowser/SafariBridge.swift, Sources/SafariBrowser/Commands/ClickCommand.swift, Sources/SafariBrowser/Commands/JSCommand.swift, Sources/SafariBrowser/Utilities/Errors.swift, Tests/SafariBrowserTests/MarkedTabNavigatesTests.swift, Tests/SafariBrowserTests/MarkTabDaemonTransportTests.swift, CHANGELOG.md
  - New: (none)
  - Removed: (none)
