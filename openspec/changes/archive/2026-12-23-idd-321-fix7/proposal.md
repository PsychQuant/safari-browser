## Why

`documents` gives `unknown` for every current tab without the Accessibility permission or in a locked session. The specification implied it and the README did not say it.

## What Changes

- The README, the changelog and the specification say when a current tab is `unknown`, and that `exec` steps inside a daemon do not warn.
- The advice for a long run names the command that opens the window in a profile.
- A test holds the labels on the way through Safari's menu, and that nothing is pressed before all are found.

## Impact

- Affected specs: page-visibility
- Affected code:
  - Modified: Tests/SafariBrowserTests/PageVisibilityTests.swift, README.md, CHANGELOG.md
