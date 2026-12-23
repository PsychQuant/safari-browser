## Why

The review of #233 found that a long text read in parts dropped the second `--first-match` warning or looked the tab up again for every part, that the screenshot specification still described a fallback without Accessibility that a targeted screenshot does not have, and that the check of the URL has an exception the specification did not name.

## What Changes

- The later reads of one command go to the tab the read before them was answered by, and that tab is named once.
- `get text` as a step of `exec` keeps `--first-match` when the text is read in parts.
- The specifications say that a targeted screenshot needs Accessibility, and that the page steps of `screenshot` check the position of the tab only. The error message names every targeting flag.

## Impact

- Affected specs: document-targeting, screenshot
- Affected code:
  - Modified: Sources/SafariBrowser/SafariBridge.swift, Sources/SafariBrowser/Commands/GetCommand.swift, Sources/SafariBrowser/Commands/FindCommand.swift, Sources/SafariBrowser/Commands/SnapshotCommand.swift, Sources/SafariBrowser/Commands/JSCommand.swift, Sources/SafariBrowser/Exec/InProcessStepDispatcher.swift, Sources/SafariBrowser/Utilities/Errors.swift, Tests/SafariBrowserTests/ResolvedReadGuardTests.swift, README.md, CHANGELOG.md
