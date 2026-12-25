## Why

The third review of #493 found that `${raw:name}` in `cmd` went to the page as that text, that a parameter which stands where no value can was noticed only when its step ran (`save` took the script), that a script which is a link to nothing let the script of another place run, and that a check for an empty text passed when another page came while it was asked.

## What Changes

- `cmd` takes no `${raw:name}` either.
- Code in which a name stands where no value can is refused when the script is read, so by `save` too; for `wait` that includes a condition that is no expression.
- A script or a folder that is a link to nothing is an error.
- An empty answer to a check that expects one is asked for twice.
- The marker that `SAFARI_BROWSER_MARK_TAB` asks for is said to have no effect on a script.
- The specification says what was true already: line breaks at the ends are not compared, a check looks its target up again, and an empty value is none.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `script-library`: what is refused when a script is read, a link to nothing, an empty value, and the marker of the environment
- `script-exec`: the target of a check, and what of its text is compared

## Impact

- Affected specs: script-library, script-exec
- Affected code:
  - Modified: Sources/SafariBrowser/Scripts/NamedScript.swift, Sources/SafariBrowser/Scripts/ScriptLibrary.swift, Sources/SafariBrowser/Commands/ScriptCommand.swift, Sources/SafariBrowser/Exec/StepCheck.swift, Tests/SafariBrowserTests/NamedScriptTests.swift, README.md, CLAUDE.md
  - New: (none)
  - Removed: (none)
