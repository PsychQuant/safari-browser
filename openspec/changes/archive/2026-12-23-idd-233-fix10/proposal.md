## Why

`js --large` failed whenever its code opened a tab and then navigated, because the number of tabs had changed. The specification of `js` also still promised a report in every case.

## What Changes

- Tabs that were opened meanwhile no longer stand in the way of a report. The two specifications say the same.
- `get text SEL` and `get html` say that the element was not found when a later read comes to a tab without it.
- Two sentences of the specification name exceptions that they left out.

## Impact

- Affected specs: document-targeting, js-execution, screenshot
- Affected code:
  - Modified: Sources/SafariBrowser/Commands/JSCommand.swift, Sources/SafariBrowser/Commands/GetCommand.swift, Tests/SafariBrowserTests/ResolvedReadGuardTests.swift, CHANGELOG.md
