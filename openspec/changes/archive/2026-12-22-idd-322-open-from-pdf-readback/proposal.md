## Why

`open <url>` with a target flag reported success on a tab that showed a PDF, and `documents` showed the new address, while the tab's document stayed the PDF. Everything after it ran on the wrong document without an error.

## What Changes

- After navigating away from a PDF, `open` reads the document's own address for up to 5 seconds and says on stderr when it is still the PDF, or when it cannot be read.
- The exit status and the behaviour on other pages do not change.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `navigation`: reading back a navigation that leaves a PDF

## Impact

- Affected specs: navigation
- Affected code:
  - New: Tests/SafariBrowserTests/OpenFromPDFTests.swift
  - Modified: Sources/SafariBrowser/SafariBridge.swift, Tests/SafariBrowserTests/URLTextTests.swift, README.md, CHANGELOG.md, CLAUDE.md
  - Removed: (none)
