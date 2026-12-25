## Why

The second review of #545 found that a sentence about a page that was loaded anew had come into the errors of commands that do not notice it, that a mark which got no answer was taken as done, and that without the id of a window the click did not look at the address and an error could name the tabs of other profiles.

## What Changes

- That a page was loaded anew is said of a marked tab only. That `js` and `wait` name the front window of the profile is a requirement now.
- A tab that gives no answer to the mark is not marked: `click` fails and says so, and the steps of `exec` run all the same, with one line about it.
- When Safari gives a window no id, the click looks at the address that a URL flag asks for, and an error names no tab of another profile.
- Tests hold that `--window` with `--profile` stays within the profile, that a page loaded anew is not clicked with `--mark-tab-persist` either, and that the results of the steps come back when a click closed the tab.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `tab-ownership-marker`: a tab that gives no answer to the mark, and what is looked at when Safari gives no id
- `document-targeting`: the error of a tab that changed under a profile, and `--window-id` with `--tab-in-window`

## Impact

- Affected specs: tab-ownership-marker, document-targeting
- Affected code:
  - Modified: Sources/SafariBrowser/SafariBridge.swift, Sources/SafariBrowser/Utilities/Errors.swift, Tests/SafariBrowserTests/MarkedTabNavigatesTests.swift, Tests/SafariBrowserTests/WindowPinFakeSafari.swift, CHANGELOG.md, CLAUDE.md
  - New: (none)
  - Removed: (none)
