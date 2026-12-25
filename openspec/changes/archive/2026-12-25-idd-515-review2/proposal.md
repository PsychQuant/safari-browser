## Why

The second review of #515 found that nothing tested which page the click of `upload --native` is for, and that two sentences said more than the program does.

## What Changes

- A test runs `upload --native` up to the click, and lets the page go away there.
- The sentences name `--profile`, and the error that means that nothing is asked again.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `document-targeting`: the file dialog with `--profile`, and a page that goes away before the click
- `tab-ownership-marker`: which failure leaves the title alone

## Impact

- Affected specs: document-targeting, tab-ownership-marker
- Affected code:
  - Modified: Tests/SafariBrowserTests/ZeroTabWindowGuardTests.swift, Sources/SafariBrowser/SafariBridge.swift (a place for a test to answer for System Events)
  - New: (none)
  - Removed: (none)
