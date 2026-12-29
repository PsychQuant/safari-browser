## Why

The question whether a page is hidden (#321) came after the read and by place. Another tab could answer it, and after a slow read it could cost the result (#467).

## What Changes

- A state counts only when it can be tied to the page that was read: by the address, or by a mark that the read leaves in the page when its answer is a number.
- `documents` compares the address of the tab that answers with the listed one.
- A read that took more than 8 seconds is not followed by the question.

## Impact

- Affected specs: page-visibility
- Affected code:
  - Modified: Sources/SafariBrowser/Utilities/PageVisibility.swift, Sources/SafariBrowser/SafariBridge.swift, Sources/SafariBrowser/Commands/GetCommand.swift, Sources/SafariBrowser/Commands/WaitCommand.swift, Tests/SafariBrowserTests/PageVisibilityTests.swift, CHANGELOG.md
