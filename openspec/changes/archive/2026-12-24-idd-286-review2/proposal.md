## Why

The second review of #241 found that the note about another tab was printed for a tab that only moved, also without `--first-match`, and was not printed when another tab came to the same position.

## What Changes

- The note depends on the address and on `--first-match`, not on the position.

## Impact

- Affected specs: script-exec
- Affected code:
  - Modified: Sources/SafariBrowser/Exec/InProcessStepDispatcher.swift, Sources/SafariBrowser/Exec/ScriptCode.swift, Tests/SafariBrowserTests/ExecSharedTargetTests.swift, Tests/SafariBrowserTests/ExecValuesInCodeTests.swift, README.md, CLAUDE.md, CHANGELOG.md
