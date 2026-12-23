## Why

- `tab unmark` left the marker, with exit code 0, when the title in the page has composed characters and the script arrives with them decomposed. This came with the condition added in idd-233-fix11.
- `js` without `--large` still failed as ambiguous when its code navigated and several other tabs matched by then.
- Without the Accessibility permission, `screenshot --element` suggested `--window` and `--url`, which need it too since this issue.

## What Changes

- The titles are compared normalized.
- An ambiguous second lookup is checked for a navigation on both paths of `js`.
- The message suggests only what works without the permission.

## Impact

- Affected specs: document-targeting, screenshot
- Affected code:
  - Modified: Sources/SafariBrowser/Commands/JSCommand.swift, Sources/SafariBrowser/Commands/ScreenshotCommand.swift, Sources/SafariBrowser/SafariBridge.swift, Sources/SafariBrowser/Utilities/Errors.swift, Tests/SafariBrowserTests/ErrorsTests.swift, Tests/SafariBrowserTests/ResolvedReadGuardTests.swift, CHANGELOG.md
