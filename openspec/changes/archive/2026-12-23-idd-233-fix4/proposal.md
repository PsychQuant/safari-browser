## Why

The review of #233 found reads that did not follow the tab that answered. `js --large` went on reading in the tab its place was made in, named the other one again for every read, and could take a reload for a navigation. `find` made its last step in another tab and exited 0 with nothing done. It also found that the test of a screenshot without Accessibility did not cover how the command puts its steps together, and texts that did not match the program.

## What Changes

- `js` and `js --large` go on in the tab their code was sent to, and tell a navigation only by an address of that tab.
- `find` acts only on the element it found itself; otherwise it fails.
- `screenshot` finds its window in one place, which is tested without a capture. A page step in a tab that is no longer shown says so in words.
- The README, the changelog and the specifications say which screenshots need Accessibility.

## Impact

- Affected specs: document-targeting, screenshot
- Affected code:
  - Modified: Sources/SafariBrowser/SafariBridge.swift, Sources/SafariBrowser/Commands/JSCommand.swift, Sources/SafariBrowser/Commands/FindCommand.swift, Sources/SafariBrowser/Commands/ScreenshotCommand.swift, Tests/SafariBrowserTests/ResolvedReadGuardTests.swift, Tests/SafariBrowserTests/CommandParsingTests.swift, README.md, CHANGELOG.md
