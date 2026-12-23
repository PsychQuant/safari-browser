## Why

The review of #360 found two things. With `--profile`, a page that is open in the front window of that profile in another Space was focused by raising that window, although layer 4 forbids a raise across Spaces. And the test that carried the scenarios of layers 3 and 4 did not check the new tab, its address, or the tab that is switched to.

## What Changes

- Such a tab is made the current one where it is. Its window is not raised, and standard error says so.
- The scenarios of layer 4 are tested from `open` itself.

## Impact

- Affected specs: non-interference, human-emulation, navigation
- Affected code:
  - Modified: Sources/SafariBrowser/SafariBridge.swift, Tests/SafariBrowserTests/OpenNewTabWindowTests.swift, README.md, CLAUDE.md, CHANGELOG.md
