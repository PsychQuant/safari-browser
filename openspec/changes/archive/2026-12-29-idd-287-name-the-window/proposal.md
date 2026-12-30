## Why

With several Safari windows, a command without a target acted on whichever window was in front. The person who clicks another window between two commands sends the second one there: in the reported case a page was opened among the tabs of another person's profile (#287). A forgotten flag has to be an error that is seen.

## What Changes

- **BREAKING**: with two or more windows, a command that names no window, tab or profile does nothing and fails. Commands that only read are included. With one window nothing changes.
- The error lists the windows with the flags that name them, and no title or address.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `document-targeting`: several windows need a target
- `human-emulation`, `tab-management`, `navigation`: the front window is the default only when it is the only one

## Impact

- Affected specs: document-targeting, human-emulation, tab-management, navigation
- Affected code:
  - New: Sources/SafariBrowser/Utilities/WindowChoice.swift, Tests/SafariBrowserTests/WindowChoiceTests.swift
  - Modified: Sources/SafariBrowser/Utilities/BackgroundTabs.swift, Sources/SafariBrowser/Commands/OpenCommand.swift, Sources/SafariBrowser/Commands/TabCommand.swift, Sources/SafariBrowser/Commands/TabsCommand.swift, Sources/SafariBrowser/Exec/ScriptInterpreter.swift, README.md, CLAUDE.md, CHANGELOG.md
  - Removed: (none)
