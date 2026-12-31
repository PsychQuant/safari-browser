# Proposal: idd-509-window-in-front

## Why

`open --new-window` puts the window that was in front back there after it made the new one (#494). Issue #509 asked to try that on a real Safari. The command failed there with -1700 after it had made the window. The review of the correction found three more states in the same script: the window that was in front is closed meanwhile (the command failed), it is minimized (Safari brought it back to the screen, measured on macOS 27.4), and the person opens another window at the same moment (the id of that one could be printed).

## What Changes

- The window that was in front is left where it is when it is closed by then or minimized; the new page is the one in front then, and stderr says so.
- When more than one window is new, the command does not say which one it made.

## Non-Goals

- No change for `--foreground`, for `--profile` with `--allow-hid`, or for a new tab.

## Impact

- Affected specs: `non-interference`
- Affected code:
  - Modified: Sources/SafariBrowser/SafariBridge.swift, Tests/SafariBrowserTests/ForegroundTests.swift, CHANGELOG.md

Refs #509
