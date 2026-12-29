## Why

`js --large` still took two things for a navigation by its code: a new tab in front of its tab, and its tab being closed while a new one with the next tab's address came at the end. When several other tabs matched by then, a real navigation was an ambiguous match. `tab unmark` could write the title of one tab to another.

## What Changes

- The check of the window's tabs rules both cases out, and an ambiguous second lookup is checked for a navigation too.
- `tab unmark` writes only in a tab that still has the title it read.
- The specification says what a target that is a window's current tab does.

## Impact

- Affected specs: document-targeting
- Affected code:
  - Modified: Sources/SafariBrowser/Commands/JSCommand.swift, Sources/SafariBrowser/Commands/TabCommand.swift, Sources/SafariBrowser/SafariBridge.swift, Tests/SafariBrowserTests/ResolvedReadGuardTests.swift, CHANGELOG.md
