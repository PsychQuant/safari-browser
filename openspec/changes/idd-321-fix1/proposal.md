## Why

The review found that asking for the state could use up the deadline of `wait`, that a page could forge the reply by replacing `document.visibilityState`, that `get count` lost the state, and that a new window without an id, or one listed after 5 seconds, was not handled.

## What Changes

- `wait --js` asks in the JavaScript of the poll; `get count` asks in a second AppleScript.
- Only `visible` and `hidden` are taken as a state.
- A new window counts only within 5 seconds and when every window of the profile has an id.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `page-visibility`: how the state is asked, and when a new window is certain

## Impact

- Affected specs: page-visibility
- Affected code:
  - New: (none)
  - Modified: Sources/SafariBrowser/Utilities/PageVisibility.swift, Sources/SafariBrowser/Utilities/ProfileWindow.swift, Sources/SafariBrowser/Commands/WaitCommand.swift, Sources/SafariBrowser/Commands/GetCommand.swift, Sources/SafariBrowser/Commands/JSCommand.swift, Tests/SafariBrowserTests/PageVisibilityTests.swift
  - Removed: (none)
