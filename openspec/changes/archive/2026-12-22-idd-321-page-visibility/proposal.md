## Why

WebKit does not draw a page whose tab is in the background, whose window is covered completely, or whose display sleeps (`document.visibilityState` is `hidden`). A site that loads as it draws then stops, and the commands that read it give an old or empty page without a word. `open --new-window --profile` cannot be used at all, although Safari's menu can open such a window.

## What Changes

- The commands that read a page warn once on stderr when it is hidden. Their output and exit status do not change.
- `wait --js` names the hidden page in its timeout error.
- `documents --json` has `visibility` on every row; the text listing marks hidden tabs when a targeting flag is given.
- `open --new-window --profile P --allow-hid` opens the window through Safari's menu.

## Capabilities

### New Capabilities

- `page-visibility`: saying that a page is not drawn

### Modified Capabilities

- `navigation`: a new window in a named profile
- `non-interference`: what `--allow-hid` permits for it

## Impact

- Affected specs: page-visibility, navigation, non-interference
- Affected code:
  - New: Sources/SafariBrowser/Utilities/PageVisibility.swift, Sources/SafariBrowser/Utilities/ProfileWindow.swift, Tests/SafariBrowserTests/PageVisibilityTests.swift
  - Modified: Sources/SafariBrowser/SafariBridge.swift, Sources/SafariBrowser/Utilities/Errors.swift, Sources/SafariBrowser/Commands/OpenCommand.swift, Sources/SafariBrowser/Commands/DocumentsCommand.swift, Sources/SafariBrowser/Commands/WaitCommand.swift, Sources/SafariBrowser/Commands/GetCommand.swift, Sources/SafariBrowser/Commands/JSCommand.swift, Sources/SafariBrowser/Commands/SnapshotCommand.swift, Sources/SafariBrowser/Exec/InProcessStepDispatcher.swift, README.md, CHANGELOG.md, CLAUDE.md, docs/operation-paths.md
  - Removed: (none)
