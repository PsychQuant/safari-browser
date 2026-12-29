## Why

The first review of #514 found that the test of a captured value that begins with a minus sign no longer looked at the error code, that its check for the captured text could not fail, and that two sentences about `${raw:name}` were not right.

## What Changes

- The test compares the error code and the whole message.
- The requirement and the README say what `${raw:name}` does in a condition of `wait`.
- The message for a condition names a parenthesis that has no other half.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `script-exec`: what a condition with `${raw:name}` is, and the message for one with a lone parenthesis

## Impact

- Affected specs: script-exec
- Affected code:
  - Modified: Sources/SafariBrowser/Exec/VariableStore.swift, Tests/SafariBrowserTests/ExecValuesInCodeTests.swift, README.md
  - New: (none)
  - Removed: (none)
