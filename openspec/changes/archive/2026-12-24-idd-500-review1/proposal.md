## Why

The first review of #500 and #492 found that a text behind `--` which is spelled like a target flag took the target of the script away, so the step acted on the front window.

## What Changes

- A target flag of a step counts only in front of `--`, and also when it is written with `=` or in `cmd`.
- A `--` that is written in `cmd` counts like one in `args`.
- The specification asks for an expression only of a condition with a reference.

## Impact

- Affected specs: script-exec
- Affected code:
  - Modified: Sources/SafariBrowser/Exec/CommandDispatch.swift, Sources/SafariBrowser/Exec/ScriptInterpreter.swift, Sources/SafariBrowser/Exec/VariableStore.swift, Sources/SafariBrowser/Commands/ExecCommand.swift, Tests/SafariBrowserTests/ExecValuesInCodeTests.swift, README.md, CHANGELOG.md
