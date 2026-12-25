## Why

The third review of #547, #548, #540 and #553 found nothing in the program. It found an Example that says less than the program prints: when no dialog is seen after the click of `upload --native`, the line about a dialog in another window can be there too, and the test of that Example had switched that look off.

## What Changes

- The Example says which lines there can be when no dialog is seen in the window, and its test runs it with a dialog in another window and with a look that did not come to an end.
- The README says that for `js` the line names the window alone.
- `screenshot --full` is no longer in the list of clean-up steps in a tab of the background: it refuses such a tab.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `file-upload`: the lines when no dialog is seen after the click
- `background-tab-diagnostics`: the clean-up steps that can be in a background tab

## Impact

- Affected specs: file-upload, background-tab-diagnostics
- Affected code:
  - Modified: Tests/SafariBrowserTests/UploadGuidanceTests.swift, Tests/SafariBrowserTests/DialogHintWithoutAccessibilityTests.swift, README.md
  - New: (none)
  - Removed: (none)
