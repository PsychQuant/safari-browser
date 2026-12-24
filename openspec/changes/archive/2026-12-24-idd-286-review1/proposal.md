## Why

The first review of #286 and #241 found three ways in which the rule about values in code did not hold: `cmd` written as `js --large`, the condition of `wait --js`, and code with a missing `+`, which was sent and did not parse. With `--first-match` a script could go on in another tab without a word.

## What Changes

- **BREAKING**: `wait --js` in a script gets a captured value as a string too.
- The command is read by the words of `cmd`, as it is dispatched.
- The code is checked once more with the real values before it is sent.
- A note says when `--first-match` took another tab after the address changed.

## Impact

- Affected specs: script-exec, persistent-daemon
- Affected code:
  - Modified: Sources/SafariBrowser/Exec/ScriptCode.swift, Sources/SafariBrowser/Exec/ScriptInterpreter.swift, Sources/SafariBrowser/Exec/VariableStore.swift, Sources/SafariBrowser/Exec/InProcessStepDispatcher.swift, Sources/SafariBrowser/Commands/ExecCommand.swift, Tests/SafariBrowserTests/ExecValuesInCodeTests.swift, Tests/SafariBrowserTests/ExecSharedTargetTests.swift, Tests/SafariBrowserTests/SourceFormEndToEndTests.swift, README.md, CLAUDE.md, CHANGELOG.md
