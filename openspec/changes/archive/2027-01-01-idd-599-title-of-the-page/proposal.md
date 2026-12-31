# Proposal: idd-599-title-of-the-page

## Why

In a window of a Safari profile, `get title --window-id W` answered `Work — hello` for a page titled `hello`, while `--url`, `--tab-in-window` and `documents` said `hello` (#599). The title was read from the document of the window, and Safari names that like the window.

The title was read from the document because, when #21 was reported, a file panel stopped every question about the window. On macOS 27.4 the name of the current tab was read in 0.1 to 0.2 seconds with a file panel open and with an `alert` open, as fast as the name of the document.

## What Changes

- `get title`, and the `get title` step of `exec`, ask the tab for its name.

## Non-Goals

- The address, the text and the source are the same either way, and are still read from the document.

## Impact

- Affected specs: `document-targeting`, `page-info`
- Affected code:
  - Modified: Sources/SafariBrowser/SafariBridge.swift, Tests/SafariBrowserTests/WindowIDCommandTests.swift, README.md, CLAUDE.md, CHANGELOG.md

Refs #599
