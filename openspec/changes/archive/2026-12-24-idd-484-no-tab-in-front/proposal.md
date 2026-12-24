## Why

Without a tab in front, a command without a target showed Safari's own error, `Can’t get document of window 1. (-1728)`. It did not say what was missing or what to do (#484).

## What Changes

- The error says that Safari has no window, or that the front window has no tab, and what to do.
- Safari is asked only after it could not find the page, so a command that works makes no additional round trip.

## Impact

- Affected specs: document-targeting
- Affected code:
  - Modified: Sources/SafariBrowser/SafariBridge.swift, Sources/SafariBrowser/Utilities/Errors.swift, Sources/SafariBrowser/Daemon/DaemonClient.swift, Tests/SafariBrowserTests/ZeroTabWindowGuardTests.swift, CHANGELOG.md
