## Why

The second review of #493 found that a secret with a line break at its end was printed, that a secret in a check or beside a captured value was refused only in the middle of a run, that a parameter in `cmd` went to the page as the text `$name`, and that `script list` was empty when the folder is a symbolic link.

## What Changes

- A secret is recognised without its line breaks and with other ones, as a step or a page gives it back.
- What a secret cannot be in is refused before the first step, checks and mixed arguments included.
- A reference in `cmd` is refused.
- The list follows a link, and a folder that cannot be read is an error.
- A step with a secret has the time limits of its command, warns at each step, and reads its words as its command does.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `script-library`: what is a secret in a text, what is refused before the first step, and the folder of the list
- `script-exec`: the target of a check of a `documents` step

## Impact

- Affected specs: script-library, script-exec
- Affected code:
  - Modified: Sources/SafariBrowser/Scripts/ScriptSecrets.swift, Sources/SafariBrowser/Scripts/NamedScript.swift, Sources/SafariBrowser/Scripts/ScriptLibrary.swift, Sources/SafariBrowser/Commands/ScriptCommand.swift, Sources/SafariBrowser/Exec/CommandDispatch.swift, Sources/SafariBrowser/SafariBridge.swift, Tests/SafariBrowserTests/NamedScriptTests.swift, README.md, CHANGELOG.md, CLAUDE.md
  - New: (none)
  - Removed: (none)
