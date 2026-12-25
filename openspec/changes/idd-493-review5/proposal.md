## Why

The fifth review of #493 found two outputs that no requirement mentions, an `after` that was asked with `$name` as its target when the step failed before its words had their values, a value with a minus sign that was refused only in the middle of a run, and three texts that did not say that a script with a check is not sent to the daemon.

## What Changes

- The specification says what `script save` and `script show` print, and that `save` and `list` use the usual limit of steps.
- After a step that failed before its words had their values, `after` is asked in the tab that the step names; when that tab has no value, the run ends.
- A value that begins with `-` is refused before the first step also when a captured value stands behind it.
- The routing requirement, the note about the marker and the README say that a step with a check is not run in the daemon.
- The specification and the README name `snapshot` as a place where a part of a secret can be read.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `script-library`: what `save` and `show` print, the limit of steps, a value with a captured one behind it, and `snapshot`
- `script-exec`: the target of `after` when the step had no values yet, and where a script with a check runs

## Impact

- Affected specs: script-library, script-exec
- Affected code:
  - Modified: Sources/SafariBrowser/Exec/ScriptInterpreter.swift, Sources/SafariBrowser/Exec/StepCheck.swift, Sources/SafariBrowser/Exec/VariableStore.swift, Sources/SafariBrowser/Scripts/NamedScript.swift, Sources/SafariBrowser/Commands/ScriptCommand.swift, Sources/SafariBrowser/Commands/ExecCommand.swift, Tests/SafariBrowserTests/NamedScriptTests.swift, Tests/SafariBrowserTests/ExecPathParityTests.swift, README.md
  - New: (none)
  - Removed: (none)
