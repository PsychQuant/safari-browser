## Why

A script that clicks a button behind which the page asks "really send?" stops there: the page stands still until somebody presses a button. `dialog dismiss` can press it, but a script has no step for it, and a second process has to guess when to call it (#493, point 5 of the acceptance list).

## What Changes

- A step can have `dialog`: where the dialog comes from, its whole text, and the button. The button is pressed only when all three are the same.
- Another dialog, none, or a second one ends the run with an error, whatever `onError` says. No button is pressed on a dialog that is another one.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `script-exec`: a step can answer the native dialog that it opens

## Impact

- Affected specs: script-exec
- Affected code:
  - New: Sources/SafariBrowser/Exec/StepDialog.swift, Tests/SafariBrowserTests/StepDialogTests.swift
  - Modified: Sources/SafariBrowser/Exec/ScriptStep.swift, Sources/SafariBrowser/Exec/ScriptInterpreter.swift, Sources/SafariBrowser/Scripts/NamedScript.swift, Sources/SafariBrowser/Commands/ExecCommand.swift, Sources/SafariBrowser/SafariBridge.swift, Sources/SafariBrowser/Utilities/DialogTreeScanner.swift, README.md, CLAUDE.md, CHANGELOG.md
  - Removed: (none)
