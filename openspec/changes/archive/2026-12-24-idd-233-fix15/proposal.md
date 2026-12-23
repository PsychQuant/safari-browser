## Why

`js` could still say that code had navigated the page and run successfully when none of it had run: with `--large` when the tab was not found by a URL flag or the new address matched as well, and without `--large` when the page left between the two forms. Each earlier fix closed one moment.

## What Changes

- A navigation is reported only for code that is known to run: it parses here in one of the two forms, or its reply said that its result is ready. When the page leaves during other code, the command fails and says that it is not known whether the code ran. That holds for code that is too long to be checked as well.
- Such code is not sent in its second form to the page that came in the meantime.

## Impact

- Affected specs: document-targeting, js-execution
- Affected code:
  - Modified: Sources/SafariBrowser/Commands/JSCommand.swift, Sources/SafariBrowser/SafariBridge.swift, Tests/SafariBrowserTests/ResolvedReadGuardTests.swift, Tests/SafariBrowserTests/JSCommandRoundTripTests.swift, Tests/SafariBrowserTests/FakePage.swift
