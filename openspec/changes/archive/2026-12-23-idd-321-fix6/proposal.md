## Why

The last change to how the new window gets its address left out the step that brings Safari to the front. The window could stay covered, and a covered page is hidden, which is what this issue is about.

## What Changes

- Safari is brought to the front once the address is set.
- A listing that fails in the daemon client after the press gives the same message as any other failure there.
- Tests for an address without a scheme and for the time limits of the question.
- The README and the changelog give the limit of a read through the daemon. The specification of the enumeration no longer contradicts the key `visibility`.

## Impact

- Affected specs: page-visibility, window-enumeration
- Affected code:
  - Modified: Sources/SafariBrowser/Utilities/ProfileWindow.swift, Tests/SafariBrowserTests/PageVisibilityTests.swift, README.md, CHANGELOG.md
