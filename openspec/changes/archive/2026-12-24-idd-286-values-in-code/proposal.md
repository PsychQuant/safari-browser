## Why

`exec` put a captured value into the code of a `js` step as plain text. A page whose title held a quote and some code had that code run in the page the step was addressed to, which can be another site (#286). And a step of a daemon run used the position of the resolved tab again while it showed any address the pattern accepts, so it could act on a tab that was never resolved, without an error (#241).

## What Changes

- **BREAKING**: `$name` in the code of a `js` step is a JSON string literal. Inside a string, a template, a regular expression or a comment it is an error that says how to write it. `${raw:name}` inserts the text as it is.
- A resolved position is used again only while it shows the address it showed when it was resolved.
- The daemon announces `valuesInCode`; a script with a value in code is not sent to a daemon without it.

## Impact

- Affected specs: script-exec, human-emulation, document-targeting, persistent-daemon
- Affected code:
  - New: Sources/SafariBrowser/Exec/ScriptCode.swift, Tests/SafariBrowserTests/ExecValuesInCodeTests.swift
  - Modified: Sources/SafariBrowser/Exec/VariableStore.swift, Sources/SafariBrowser/Exec/ScriptInterpreter.swift, Sources/SafariBrowser/Exec/InProcessStepDispatcher.swift, Sources/SafariBrowser/SafariBridge.swift, Sources/SafariBrowser/Commands/ExecCommand.swift, Sources/SafariBrowser/Daemon/DaemonProtocol.swift, Sources/SafariBrowser/Daemon/DaemonClient.swift, Tests/e2e-exec-script.sh, README.md, CLAUDE.md, CHANGELOG.md, docs/performance.md
