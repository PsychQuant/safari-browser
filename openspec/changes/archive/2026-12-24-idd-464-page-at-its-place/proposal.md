## Why

`open` waits until a tab that showed a PDF runs another document (#322). A tab that came to the place of the navigated one during the wait was taken for the new page (#464).

## What Changes

- A document without the mark counts as the new page only when it began to load after the navigation; otherwise a note says that it could not be checked.
- A test runs the whole command.

## Impact

- Affected specs: navigation
- Affected code:
  - Modified: Sources/SafariBrowser/SafariBridge.swift, Tests/SafariBrowserTests/OpenFromPDFTests.swift, CHANGELOG.md
