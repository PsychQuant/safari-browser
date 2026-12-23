## Why

`js --large` said that code had navigated the page although none of it had run. `tab unmark` read a title and wrote it in two steps, and left the marker when the page changed its title in between.

## What Changes

- Code that did not run is never said to have navigated the page.
- `tab unmark` reads and writes the title in one step in the page.

## Impact

- Affected specs: document-targeting
- Affected code:
  - Modified: Sources/SafariBrowser/Commands/JSCommand.swift, Sources/SafariBrowser/Commands/TabCommand.swift, Sources/SafariBrowser/SafariBridge.swift, Tests/SafariBrowserTests/ResolvedReadGuardTests.swift
