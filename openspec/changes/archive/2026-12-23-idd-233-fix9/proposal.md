## Why

The specification and the changelog said that every command that hands `--first-match` to its reads names the second tab. `wait --js` and `save-pdf` do not, and did not before.

## What Changes

- The two exceptions are named. `wait --js` going on in another tab is #475.
- The order of the errors of `screenshot --window N` without the Accessibility permission is named.
- A test holds that the later reads of a long element honour the flag.
- A script that had nothing to do with this change is removed.

## Impact

- Affected specs: document-targeting, screenshot
- Affected code:
  - Modified: Tests/SafariBrowserTests/ResolvedReadGuardTests.swift, CHANGELOG.md
  - Removed: one.sh
