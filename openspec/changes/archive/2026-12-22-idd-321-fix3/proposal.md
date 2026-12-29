## Why

The review of #321 found ways in which asking for the visibility could still get in the way of what a command reads, or take longer than it says.

## What Changes

- `wait --js` reports a hidden page also when the condition throws, and takes only the two known words from the page.
- A number is asked for once, at the place that was read, within 2 seconds.
- `documents` asks no window from the sixth second on, or after the clock was put back.

## Impact

- Affected specs: page-visibility
- Affected code:
  - Modified: Sources/SafariBrowser/Commands/WaitCommand.swift, Sources/SafariBrowser/Commands/GetCommand.swift, Sources/SafariBrowser/SafariBridge.swift, Sources/SafariBrowser/Utilities/PageVisibility.swift, Sources/SafariBrowser/Utilities/ProfileWindow.swift, Tests/SafariBrowserTests/PageVisibilityTests.swift
