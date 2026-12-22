## Why

The second review found that a page whose `document.visibilityState` throws failed its own `wait --js`, that a state which could not be read hid the last one, that `get value` lost the state of a number, that slow windows threw away the answers of the others, and that two new windows, one after the other, were taken for one.

## What Changes

- The state is read so that it cannot fail or delay what the command does.
- `documents` keeps the answers it has when the time is up.
- A second new window of the profile, even after the first has gone, leaves the choice open.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `page-visibility`: how the state is asked, kept, and when a new window is certain

## Impact

- Affected specs: page-visibility
- Affected code:
  - New: (none)
  - Modified: Sources/SafariBrowser/Utilities/PageVisibility.swift, Sources/SafariBrowser/Utilities/ProfileWindow.swift, Sources/SafariBrowser/SafariBridge.swift, Sources/SafariBrowser/Commands/WaitCommand.swift, Sources/SafariBrowser/Commands/GetCommand.swift, Tests/SafariBrowserTests/PageVisibilityTests.swift
  - Removed: (none)
