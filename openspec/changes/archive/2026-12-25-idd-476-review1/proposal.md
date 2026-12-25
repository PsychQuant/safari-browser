## Why

The first review of #476 found that `--mark-tab` could not take the marker off a title with composed characters without a daemon, because the title went through `osascript` to be compared; that a tab which moved while another matching one came to its place kept its marker; that the marker of a tab with the same title could be taken off instead; and that a command without a URL flag left the marker when the click opened another tab.

## What Changes

- The page that is marked keeps both titles under a name of the command. That name tells which tab it is, and no title is sent.
- The tab that no URL flag named is known by its number from the moment it is marked.
- A page that does not answer is asked once.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `tab-ownership-marker`: how the tab that was marked is told and where it is looked for

## Impact

- Affected specs: tab-ownership-marker
- Affected code:
  - Modified: Sources/SafariBrowser/SafariBridge.swift, Sources/SafariBrowser/ResultSlot.swift, Tests/SafariBrowserTests/MarkedTabNavigatesTests.swift, Tests/SafariBrowserTests/ExecMarkTabProfileTests.swift, Tests/SafariBrowserTests/WindowPinCommandTests.swift, Tests/SafariBrowserTests/WindowPinRound1Tests.swift, README.md, CHANGELOG.md, CLAUDE.md
  - New: (none)
  - Removed: (none)
