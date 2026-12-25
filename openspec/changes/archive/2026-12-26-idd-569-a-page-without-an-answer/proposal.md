## Why

Safari answers nothing for code that throws, a selector that is not valid for one, and for a tab that runs no script, as one that is still loading. The commands that act on the page looked for the answer `NOT_FOUND` only, so an empty one was a success: `click 'a['` ended with exit status 0 and did nothing (#569). The commands that read printed an empty line, the same as for an empty value, and also for a value that is too large for one answer.

## What Changes

- **BREAKING** for a script that relied on exit status 0: a command that acts on the page fails when the page gave no answer or threw.
- A command that reads tells an empty value from no answer, and reads a large value in parts.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `element-interaction`: what a command that acts does when the page says nothing
- `page-info`: how an empty value is told from no answer

## Impact

- Affected specs: element-interaction, page-info
- Affected code:
  - New: Sources/SafariBrowser/Utilities/PageAnswer.swift, Tests/SafariBrowserTests/SilentPageTests.swift
  - Modified: the commands named above in Sources/SafariBrowser/Commands/, Sources/SafariBrowser/Exec/InProcessStepDispatcher.swift, CHANGELOG.md, CLAUDE.md
  - Removed: (none)
