## Why

`--profile` keeps a command out of other people's windows. `open` read it as naming a tab and replaced the page that the profile showed, also when a dialog was open on it, with exit status 0.

## What Changes

- **BREAKING** `open <url> --profile P` focuses the page when it is open in P and opens a new tab in P otherwise. `--replace-tab`, or a flag that names a tab or a window, replaces a page as before.
- `open` does not replace a page whose window is known to have a dialog.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `navigation`: what `--profile` alone does
- `human-emulation`: which tabs count as already open
- `blocking-dialog-probe`: `open` stops at a dialog

## Impact

- Affected specs: navigation, human-emulation, blocking-dialog-probe
- Affected code:
  - New: Sources/SafariBrowser/Utilities/NavigationUnderDialog.swift
  - Modified: Sources/SafariBrowser/Commands/OpenCommand.swift, Sources/SafariBrowser/SafariBridge.swift, Tests/SafariBrowserTests/OpenNewTabWindowTests.swift, README.md, CHANGELOG.md, CLAUDE.md
  - Removed: (none)
