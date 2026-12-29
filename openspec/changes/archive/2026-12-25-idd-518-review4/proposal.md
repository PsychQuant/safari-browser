## Why

With main merged in, the fourth review of #518 found that the specification and the changelog say too much for a daemon: when a dialog of the page is seen after a timeout of the click, the error stays the timeout of the daemon (#489), and the advice about the file dialog is printed as well.

## What Changes

- The specification says what holds with a daemon, and has an example for it.
- A test runs that case through the bridge.
- The program does not change: the look can take the file dialog for a dialog of the page, and then that advice is the right one.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `file-upload`: what is said with a daemon when the click runs out of time and a dialog is seen

## Impact

- Affected specs: file-upload
- Affected code:
  - Modified: Tests/SafariBrowserTests/UploadGuidanceTests.swift, CHANGELOG.md
  - New: (none)
  - Removed: (none)
