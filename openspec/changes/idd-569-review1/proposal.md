## Why

The first review of #569 found that `get text` without a selector still printed an empty line, with exit status 0, when the page gave no answer; that a value which begins with an accent was printed with the mark of the answer in front; and that `get count` with a selector that is not valid did not ask any more whether the page is hidden, and left its mark in the page. The specification did not say that what the page throws is the error of a command that reads, one of its Examples named every command that takes a selector, though `snapshot` is not one of them, and it still said that a daemon cuts off the space at the beginning of a value. No test held that a value of a profile is asked about again in the window of that profile.

## What Changes

- `get text` without a selector, its step in `exec`, and `snapshot` fail when the page says nothing.
- The mark of an answer is taken off by scalars.
- `get count` asks whether the page is hidden also when it fails.
- The specification says what the page throws, what a value begins with, and which commands are not in the lists.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `page-info`: what the page throws when a value is read, what a value begins with, `get text` without a selector and `snapshot`
- `element-interaction`: which commands report a selector that is not valid, and that `find` is not in the list
- `script-exec`: what the daemon path cuts off a value

## Impact

- Affected specs: page-info, element-interaction, script-exec
- Affected code:
  - Modified: Sources/SafariBrowser/Utilities/PageAnswer.swift, Sources/SafariBrowser/SafariBridge.swift, Sources/SafariBrowser/Commands/GetCommand.swift, Tests/SafariBrowserTests/SilentPageTests.swift, CLAUDE.md, CHANGELOG.md
  - New: (none)
  - Removed: (none)
