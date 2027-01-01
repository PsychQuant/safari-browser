# Proposal: idd-244-step-error-once

## Why

The same failing step was said in two ways: by the daemon `AppleScript error: JavaScript error: boom`, and as a command of its own `AppleScript error: Error: AppleScript error: JavaScript error: boom`. It was the last unintended difference found when the two routes were measured on a real Safari (#244).

## What Changes

- When a step's command writes its error first, or only notes in front of it, the message is what it says of the error, without `Error: ` in front and without a second `AppleScript error: `. With a warning in front it is as before. The code stays `appleScriptFailed`.

## Non-Goals

- `--mark-tab` still has no marker around a run whose steps are commands of their own; `exec` says so on stderr, and the requirement on daemon execution lists it.

## Impact

- Affected specs: `script-exec`
- Affected code:
  - Modified: Sources/SafariBrowser/Exec/CommandDispatch.swift, Sources/SafariBrowser/Utilities/Errors.swift, Tests/SafariBrowserTests/DaemonMessagesTests.swift, CHANGELOG.md

Refs #244
