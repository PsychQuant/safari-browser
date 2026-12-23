## Why

The review of #392 found that the warning speaks of the command where only a step of it ran out of time. A command that removes its result slot at the end, `js --large` for one, succeeds when that removal does not return, and the warning still said that the command had run out of time and pointed at a Console.app hint that is not printed then.

## What Changes

- The warning says that a script of the command ran out of time, speaks of a Console.app hint only for the case that there is one, and speaks of a second try only if the command failed.

## Impact

- Affected specs: background-tab-diagnostics
- Affected code:
  - Modified: Sources/SafariBrowser/Utilities/BackgroundTabDiagnostics.swift, Tests/SafariBrowserTests/BackgroundTabBridgeTests.swift, CHANGELOG.md
