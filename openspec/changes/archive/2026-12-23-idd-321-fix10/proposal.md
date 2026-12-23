## Why

`js --large` asked for the visibility only when it read the length of the result. The script that runs the code gave no text, so the question in it was skipped, and code that left the page was reported with the state of the next one.

## What Changes

- The script that stores the result answers an empty text, so the page is asked where the code ran.
- Tests for the tab that is asked by every reading command and by a `wait` that followed its tab, and for the `documents` step of `exec`.

## Impact

- Affected specs: page-visibility
- Affected code:
  - Modified: Sources/SafariBrowser/ResultSlot.swift, Tests/SafariBrowserTests/PageVisibilityTests.swift, CHANGELOG.md
