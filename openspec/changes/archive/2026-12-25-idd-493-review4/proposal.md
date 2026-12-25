## Why

The fourth review of #493 found that after a step which failed with `onError: continue` its `after` was not asked and the next step ran, that a folder of scripts which cannot be read let the personal script of the same name run, and that three tests of the secrets did not show what their Examples say.

## What Changes

- `after` is asked also when the step failed and `onError` is `continue`, and the run ends when it does not hold.
- A folder that may not be read, a file in its place and a link on the way that leads nowhere are errors, and an empty `--dir` is one.
- A `before` cannot use what its own step captures, also when `after` is the same.
- A pattern that ends in a comment is refused with the script, because no value would match it.
- The specification says when `--window N` is read once for a check of a `documents` step, and what the secrecy of a value does not cover.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `script-library`: a place that cannot be looked into, an empty --dir, two scripts that are refused, and what a secret does not cover
- `script-exec`: a check after a step that failed, and when the window is read once

## Impact

- Affected specs: script-library, script-exec
- Affected code:
  - Modified: Sources/SafariBrowser/Exec/ScriptInterpreter.swift, Sources/SafariBrowser/Scripts/ScriptLibrary.swift, Sources/SafariBrowser/Scripts/NamedScript.swift, Sources/SafariBrowser/Commands/ScriptCommand.swift, Tests/SafariBrowserTests/NamedScriptTests.swift, README.md, CHANGELOG.md
  - New: (none)
  - Removed: (none)
