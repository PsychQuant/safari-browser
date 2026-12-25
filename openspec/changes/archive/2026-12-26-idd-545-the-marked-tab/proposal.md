## Why

`click --mark-tab` marks one tab and then looks its target up again for the click. When the marked tab leaves the pattern of `--url` in between and another tab matches, the click goes to that other tab (#545). The mark itself was put on before the command knew which tab it was: with `--profile` alone, or when a window without a tab came to the front, the marker could stay (#534, #555). And no test held that a click which closes its only tab went well (#531).

## What Changes

- The tab is settled, by the id of its window and its number, before its title is changed. When it is not the current tab any more at that moment, or has gone, the command fails and nothing is marked.
- `click --mark-tab` and `click --mark-tab-persist` click in the tab that was marked. It is followed within its window, and recognised by what was left in its page. When it closed, left the pattern or loaded another page, the command fails and nothing is clicked.
- The steps of `exec --mark-tab` resolve their targets for themselves, as before.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `tab-ownership-marker`: where the click goes, and when the marked tab is settled
- `document-targeting`: a marked tab in the requirement about the tab in front

## Impact

- Affected specs: tab-ownership-marker, document-targeting
- Affected code:
  - Modified: Sources/SafariBrowser/SafariBridge.swift, Sources/SafariBrowser/Commands/ClickCommand.swift, README.md, CHANGELOG.md, CLAUDE.md
  - New: (none)
  - Removed: (none)
