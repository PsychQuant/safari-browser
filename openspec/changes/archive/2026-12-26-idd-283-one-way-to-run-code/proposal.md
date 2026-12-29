## Why

A `js` step that runs in the daemon sent its code to Safari as it was, while the `js` command puts it into a wrapper that carries the value and the error. The specification took both for the same, because Safari would run a script as the body of a function. Measured in Safari 27.4, it runs it as a program: a step with a `return` had an empty value and no error (#283, #244).

## What Changes

- **BREAKING** A `js` step in the daemon runs its code through the same function as the `js` command: the same value, the same error, chunks for a large result, and the note when the page was left. Code of several statements needs `return` there too, and its `var` is not a global of the page.
- The specification says how Safari runs a bare script, and that the two paths share one way.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `script-exec`: a `js` step answers as the command does, and the list of the known differences
- `js-execution`: whose code the clause about `arguments` is about

## Impact

- Affected specs: script-exec, js-execution
- Affected code:
  - Modified: Sources/SafariBrowser/Commands/JSCommand.swift, Sources/SafariBrowser/Exec/InProcessStepDispatcher.swift, Sources/SafariBrowser/Exec/ScriptCode.swift, Sources/SafariBrowser/Scripts/ScriptSecrets.swift, Tests/SafariBrowserTests/ExecProbePolicyTests.swift, README.md, CHANGELOG.md
  - New: Tests/SafariBrowserTests/ExecJSStepTests.swift
  - Removed: (none)
