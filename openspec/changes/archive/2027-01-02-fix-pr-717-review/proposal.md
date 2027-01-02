## Why

The review of the change `idd-680-transfer` found that `save-image --with-cookies` drops a finished fetch when the reply arrives just after the limit, that its message says "30.0 seconds", and that the capability `performance-transfer` holds the text of the issues instead of what the commands do.

## What Changes

- A reply that says that the fetch is done is used also when it arrives after the limit. No question is sent after it.
- The message names a whole number of seconds without decimals.
- The specs say how the limit is counted, how the chunks are read and decoded, that the last chunk reports whether the slot was removed, and when the tab of `save-image` is looked up again.
- `performance-transfer` is removed.

## Impact

- Affected specs: save-image, js-execution, save-pdf, document-targeting, performance-transfer (removed)
- Affected code:
  - Modified: Sources/SafariBrowser/Utilities/CookieFetch.swift, Sources/SafariBrowser/SafariBridge.swift, Tests/SafariBrowserTests/TransferBudgetTests.swift, Tests/SafariBrowserTests/ResultSlotGoneTests.swift, Tests/SafariBrowserTests/ResolvedReadGuardTests.swift, CLAUDE.md
