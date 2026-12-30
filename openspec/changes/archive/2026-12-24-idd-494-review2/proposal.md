## Why

The second review of "Safari stays in the background" (#494) found an error that lost its text on the way through the daemon, a tool result that no requirement described, sentences that still told the old behaviour of `upload` and `close`, and tests that did not play the scenario they were marked with.

## What Changes

- A step that names no tab is stopped with the flags of the tab also when `exec` runs in the daemon.
- The result of the channel's `safari_action` holds what the command wrote to stderr.
- The specification says everywhere that `upload` opens the file dialog only for `--native` or `--allow-hid`, and that `close` switches no tab.
- Notes of two commands that end together are both kept, and a note that cannot be written is said.
- A hint that names `--foreground` says that an agent should ask the person first.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `non-interference`: the place that is printed, the error of a step, notes that are written together or not at all, hints
- `reply-tool`: stderr in the result
- `document-targeting`: `upload` and `close`
- `window-enumeration`: `close` when the current tab is not known
- `file-upload`: which question is not asked

## Impact

- Affected specs: non-interference, reply-tool, document-targeting, window-enumeration, file-upload
- Affected code:
  - Modified: Sources/SafariBrowser/Utilities/BackgroundTabs.swift, Sources/SafariBrowser/Exec/ScriptInterpreter.swift, Sources/SafariBrowser/Commands/OpenCommand.swift, Sources/SafariBrowser/Commands/UploadCommand.swift, Sources/SafariBrowser/Commands/TargetOptions.swift, Sources/SafariBrowser/SafariBridge.swift, channel/channel.ts, Tests/SafariBrowserTests/ForegroundTests.swift, Tests/SafariBrowserTests/InterferenceWarningTests.swift, Tests/SafariBrowserTests/E2E/E2ETests.swift, README.md, CHANGELOG.md, CLAUDE.md
  - New: channel/command-output.js
  - Removed: (none)
