## Why

The first review of #493 found that the error of a check could show a secret, that a check that cannot be asked did not end a run with `onError: continue`, that a check could look at another tab than its step, and that code with a secret that throws counted as a success. Nothing tested `script run` as a whole.

## What Changes

- Secrets are taken out of a text before it is cut or escaped, and the JSON form of a secret is known.
- A check that cannot be asked ends the run, and a check asks in the tab of its step.
- A step with a secret does what its command does, with its errors and its warnings.
- What only the values show is refused before the first step.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `script-exec`: which tab a check asks, what it compares, and a check that cannot be asked
- `script-library`: what is refused before a run, and what a step with a secret does
- `command-pacing`: `script run` is a container as `exec` is

## Impact

- Affected specs: script-exec, script-library, command-pacing
- Affected code:
  - Modified: Sources/SafariBrowser/Exec/, Sources/SafariBrowser/Scripts/, Sources/SafariBrowser/Commands/ScriptCommand.swift, Sources/SafariBrowser/Commands/JSCommand.swift, Tests/SafariBrowserTests/NamedScriptTests.swift, README.md, CLAUDE.md
  - New: (none)
  - Removed: (none)
