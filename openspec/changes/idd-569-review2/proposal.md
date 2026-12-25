## Why

The second review of #569 found that the specification and the changelog said too much: a value is printed as it is, also when a daemon reads it. A daemon still cuts off the whitespace at the end, and at both ends of what `get text` and `get html` read. The test of what is printed took the line ends off before it compared, so it could not tell an empty line from nothing. And a value that is read in parts was still empty, with exit status 0, when the page threw an error, which one specification asked for and another one forbade.

## What Changes

- When the page throws while a value is read in parts, the command fails. `snapshot -s` with a selector that is not valid is one case.
- The specification says which commands keep the beginning of a value, and what a daemon cuts off.
- The test of what is printed compares every character.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `page-info`: what the page throws at a read in parts, and what a daemon cuts off a value
- `js-execution`: code that threw is an error for a command that reads through a slot of its own
- `script-exec`: line ends at the beginning of a value are lost in a child process

## Impact

- Affected specs: page-info, js-execution, script-exec
- Affected code:
  - Modified: Sources/SafariBrowser/SafariBridge.swift, Sources/SafariBrowser/Utilities/PageAnswer.swift, Tests/SafariBrowserTests/SilentPageTests.swift, Tests/SafariBrowserTests/ResultSlotGoneTests.swift, Tests/SafariBrowserTests/ResultSlotIsolationTests.swift, CLAUDE.md, CHANGELOG.md
  - New: (none)
  - Removed: (none)
