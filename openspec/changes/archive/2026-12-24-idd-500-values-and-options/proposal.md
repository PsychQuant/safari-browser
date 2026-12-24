## Why

The last review of #286 left two gaps in `exec`. A captured text at the start of an argument could be read as an option of the step's command, and `--js=<code>` of `wait` is an option that runs code (#492). A condition of `wait --js` that is no expression was sent and ran into the time limit (#500).

## What Changes

- A step whose argument begins with `-` only because of a captured value fails with `valueReadAsOption`. After `--` such a value is text, and the target flags of `exec` are put in front of `--`.
- A condition of `wait --js` with a reference has to be an expression; anything else fails with `referenceIsNotAValue`.
- A reference in a class of a regular expression is refused also when another reference closes the class.
- The README, the changelog and the specification say what is checked: the position of a tab, and one capability that includes the other.

## Impact

- Affected specs: script-exec
- Affected code:
  - Modified: Sources/SafariBrowser/Exec/ScriptInterpreter.swift, Sources/SafariBrowser/Exec/ScriptCode.swift, Sources/SafariBrowser/Exec/VariableStore.swift, Sources/SafariBrowser/Exec/CommandDispatch.swift, Tests/SafariBrowserTests/ExecValuesInCodeTests.swift, README.md, CLAUDE.md, CHANGELOG.md
