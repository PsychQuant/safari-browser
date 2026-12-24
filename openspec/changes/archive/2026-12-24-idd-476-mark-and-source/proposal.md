## Why

Two commands could act on another page than the one `--url` named, when its tab left the pattern in the middle (#476). `--mark-tab` wrote the title of one tab to another, and `get source` printed the source of another page.

## What Changes

- The title is marked and restored in one step in the page, in the tab that was marked.
- A click that went well no longer ends with an error because the marker could not be taken off.
- `get source` checks the address as `get text` does.

## Impact

- Affected specs: tab-ownership-marker, document-targeting
- Affected code:
  - Modified: Sources/SafariBrowser/SafariBridge.swift, README.md, CHANGELOG.md, and the tests of the marker
  - New: Tests/SafariBrowserTests/MarkedTabNavigatesTests.swift
