## Why

The first review of #547, #548, #540 and #553 found that `get source --url-regex` no longer looked at the window of its own tab after a timeout, which no requirement asks for, a test that would pass with a look of five seconds, and a page window that is still named when its toolbar is read late.

## What Changes

- `get source --url-regex` checks the window of its tab after a timeout again, and only leaves out the look at the other windows.
- A page window is not named either when its toolbar is found while the rest of it is read.
- The test of a reader that stays busy measures the time.
- The README names `js` among the commands whose error stays the timeout.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `blocking-dialog-probe`: what `get source` checks after a timeout, and when the toolbar of a page window counts

## Impact

- Affected specs: blocking-dialog-probe
- Affected code:
  - Modified: Sources/SafariBrowser/SafariBridge.swift, Sources/SafariBrowser/Utilities/DialogTreeScanner.swift, Tests/SafariBrowserTests/DialogHintWithoutAccessibilityTests.swift, Tests/SafariBrowserTests/UploadGuidanceTests.swift, README.md, CHANGELOG.md
  - New: (none)
  - Removed: (none)
