## Why

A review of the dialogs that a script answers (#493) found two ways in which a command and its run got apart. With a daemon, the command went through it. The daemon runs one script after the other, so it stood still until the dialog was answered, and the questions to Safari that the run asks before a press waited behind it: the dialog was never pressed. And when a run ended because no dialog came, its command went on, and could still click on the page.

## What Changes

- The command of a step with `dialog` does not go through the daemon, as the script itself does not.
- When the run ends before the command does, the command is ended, and the error says so.
- An address in the heading does not end at a space without a width.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `script-exec`: the process of a command with a dialog

## Impact

- Affected specs: script-exec
- Affected code:
  - Modified: Sources/SafariBrowser/Exec/StepDialog.swift, Sources/SafariBrowser/Exec/CommandDispatch.swift, README.md
  - New: (none)
  - Removed: (none)
