## Why

`js --large` still reported a navigation for a tab that was closed while its result was read, when a new tab came in its place, or when the tab that took its place changed as well.

## What Changes

- A navigation is reported only when every other tab of the window shows what it showed. The specification names the one case that looks the same.
- The specification and the README say which error a targeted `screenshot` gives when its target is not found and the Accessibility permission is missing.
- The message about that permission can no longer be read as if `--element` worked without it.

## Impact

- Affected specs: document-targeting, screenshot
- Affected code:
  - Modified: Sources/SafariBrowser/Commands/JSCommand.swift, Sources/SafariBrowser/Utilities/Errors.swift, Tests/SafariBrowserTests/ResolvedReadGuardTests.swift, README.md, CHANGELOG.md, openspec/specs/save-image/spec.md
