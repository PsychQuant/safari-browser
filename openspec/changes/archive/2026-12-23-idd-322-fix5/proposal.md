## Why

The review of #322 found that switching to another tab of the window during the 5 seconds ended the wait without a word when `open` was addressed to the window's current tab, that a PDF of the type `text/pdf` was not read back, and that a process that was paused past the 5 seconds said that the tab gave no answer without asking it.

## What Changes

- The reads name the tab that was navigated by its number, not as the window's current tab.
- `text/pdf` is read back as `application/pdf` is.
- A read that begins later than the 5 seconds has one second of its own.

## Impact

- Affected specs: navigation
- Affected code:
  - Modified: Sources/SafariBrowser/SafariBridge.swift, Tests/SafariBrowserTests/OpenFromPDFTests.swift, README.md, CHANGELOG.md
