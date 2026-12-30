## Why

The review of #322 found that no last read was made when the 5 seconds ended between two reads, so that a warning rested on an older answer, and that each `open` left a property on a PDF that stayed.

## What Changes

- The wait does not end on an answer that came before the 5 seconds had ended.
- That read takes the mark away.

## Impact

- Affected specs: navigation
- Affected code:
  - Modified: Sources/SafariBrowser/SafariBridge.swift, Tests/SafariBrowserTests/OpenFromPDFTests.swift, README.md, CHANGELOG.md
