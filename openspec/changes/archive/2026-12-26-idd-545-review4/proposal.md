## Why

The fourth review of #545 found that the correction before it had left tests failing that it did not run: the stand-ins for Safari in them say no id of the front window, so nothing was marked. It also found that `script-exec` still asked for a mark at a position, that a tab which a list without ids names was marked all the same when Safari said an id afterwards, and that two texts were not exact.

## What Changes

- A tab that a list without ids names is not marked, also when Safari says an id once it is asked for the window by its position: that can be another window, and nothing would hold the address to the flag.
- The stand-ins for Safari say the id of the front window, and the list of the reviewed addresses is that of the program.
- The error names the environment variable as well, since the marker can come from there.
- `script-exec` says that nothing is marked when the id could not be read, and the texts say which tab a click follows and when the leftover of a click that goes nowhere is removed.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `script-exec`: a run whose window has no id is not marked
- `tab-ownership-marker`: a list without ids, and what stays in the page
- `document-targeting`: which tab a click follows

## Impact

- Affected specs: script-exec, tab-ownership-marker, document-targeting
- Affected code:
  - Modified: Sources/SafariBrowser/SafariBridge.swift, Sources/SafariBrowser/Daemon/DaemonDispatch.swift, Tests/SafariBrowserTests/MarkedTabNavigatesTests.swift, Tests/SafariBrowserTests/WindowPinRound1Tests.swift, Tests/SafariBrowserTests/ExecMarkTabEnvelopeTests.swift, Tests/SafariBrowserTests/FakePage.swift, Tests/SafariBrowserTests/URLTextTests.swift, CHANGELOG.md
  - New: (none)
  - Removed: (none)
