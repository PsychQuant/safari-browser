## Why

The second review of #500 and #492 left small corrections (#514). A condition of `wait --js` that closes the parentheses around it, such as `$t); (1`, passed for an expression and ran into the time limit.

## What Changes

- Such a condition stops the step before it is sent.
- The message about a value that would be read as an option says how to write the value of an option.
- The texts name the conditions that are checked and the step targets that replace the one of the script.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `script-exec`: what an expression is in a condition of `wait --js`, and the message about an option

## Impact

- Affected specs: script-exec
- Affected code:
  - Modified: Sources/SafariBrowser/Exec/ScriptCode.swift, Sources/SafariBrowser/Exec/VariableStore.swift, Tests/SafariBrowserTests/ExecValuesInCodeTests.swift, README.md, CLAUDE.md, CHANGELOG.md
  - New: (none)
  - Removed: (none)
