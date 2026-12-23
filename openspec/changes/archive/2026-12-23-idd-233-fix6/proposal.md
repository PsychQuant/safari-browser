## Why

The review of #233 found that the last change went too far. When the code of `js --large` navigated its own tab and another tab still matched, the command went on in that other tab, named it, and failed because it could not tell whether the code had run. The specification also said something about the warnings of `exec` that holds only for steps a daemon runs itself.

## What Changes

- Whether the code navigated is told by the tab it ran in. That also holds when no other tab matches, which failed before this change set.
- After the code was run, no other tab is named.
- Tests for every locator of `find` and for how `screenshot` hands its page on.

## Impact

- Affected specs: document-targeting
- Affected code:
  - Modified: Sources/SafariBrowser/SafariBridge.swift, Sources/SafariBrowser/Commands/JSCommand.swift, Tests/SafariBrowserTests/ResolvedReadGuardTests.swift, README.md, CHANGELOG.md
