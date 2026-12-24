## Why

For code of more than 1,000,000 characters, `js --large` did not count an empty result as a sign that the code had run, although its length had been read. When the page left then, the command failed and said that it was not known whether the code ran. The error of a page that was replaced also listed reasons that had not been checked.

## What Changes

- A length that was read shows that the code ran, also when it is 0 or 1.
- When the code is not known to run and the page is replaced, the error says that, and does not list what an address check would have found.

## Impact

- Affected specs: document-targeting
- Affected code:
  - Modified: Sources/SafariBrowser/Commands/JSCommand.swift, Sources/SafariBrowser/SafariBridge.swift, Tests/SafariBrowserTests/ResolvedReadGuardTests.swift
