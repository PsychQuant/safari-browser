## Why

`exec` runs a file. Nothing says where a script is kept, what it is called or what it needs, so the same sequence of steps is written again each time, and a mistake in it stops a run in the middle (#493).

## What Changes

- New command `script` with `run`, `list`, `show` and `save`. A name is looked for in the project and then in a personal folder; `--dir` names one folder for the scripts of a plugin.
- A script can have a description and parameters. They are checked before anything touches a page, and a value is never code.
- A secret comes from an environment variable. It is in no argument of a process, in no output, and the daemon does not get it.
- A step can have a check before it and a read-back after it, in `exec` too. One that fails ends the run.

Pressing a native dialog from a script is not part of this change.

## Capabilities

### New Capabilities

- `script-library`: scripts with a name, a place and parameters

### Modified Capabilities

- `script-exec`: checks of a step

## Impact

- Affected specs: script-library, script-exec
- Affected code:
  - New: Sources/SafariBrowser/Commands/ScriptCommand.swift, Sources/SafariBrowser/Scripts/NamedScript.swift, Sources/SafariBrowser/Scripts/ScriptLibrary.swift, Sources/SafariBrowser/Scripts/ScriptSecrets.swift, Sources/SafariBrowser/Exec/StepCheck.swift, Tests/SafariBrowserTests/NamedScriptTests.swift
  - Modified: Sources/SafariBrowser/SafariBrowser.swift, Sources/SafariBrowser/SafariBridge.swift, Sources/SafariBrowser/Commands/ExecCommand.swift, Sources/SafariBrowser/Exec/ScriptInterpreter.swift, Sources/SafariBrowser/Exec/ScriptStep.swift, Sources/SafariBrowser/Exec/VariableStore.swift, Sources/SafariBrowser/Utilities/CLIExecution.swift, README.md, CLAUDE.md, CHANGELOG.md
  - Removed: (none)
