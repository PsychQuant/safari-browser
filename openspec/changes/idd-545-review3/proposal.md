## Why

The third review of #545 found two points of medium and five of low severity. All but two came from one case: Safari gives no id for the window. The tab was then marked at a position, and at the next step another tab could be there. The specification and the program did not agree on the error of that case, an example did not hold for `--window 1`, the marker could go to a window of another profile, and two sentences of the changelog were not true for it. The second review had found faults in the same case.

## What Changes

- When Safari does not say the id of the window or which tab is the current one, nothing is marked: `click` fails and clicks nothing, and the steps of `exec` run all the same with one line about it. The code for a tab at a position is gone.
- A test holds that a tab named by a number is not clicked when it moved and changed its address.
- That a click whose answer is lost is an error stays as it was specified: it is not known whether the element was clicked.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `tab-ownership-marker`: a window without an id is not marked
- `document-targeting`: what `click --mark-tab` does when the id of the window cannot be read

## Impact

- Affected specs: tab-ownership-marker, document-targeting
- Affected code:
  - Modified: Sources/SafariBrowser/SafariBridge.swift, Tests/SafariBrowserTests/MarkedTabNavigatesTests.swift, Tests/SafariBrowserTests/ZeroTabWindowGuardTests.swift, CHANGELOG.md, CLAUDE.md
  - New: (none)
  - Removed: (none)
