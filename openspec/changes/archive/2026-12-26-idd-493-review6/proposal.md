## Why

The sixth review of #493 found that `--arg name=José` fills the field with another spelling of the name and that an `after` which reads it back then fails. The cause is older than scripts and is in every command without a daemon (#566): the CLI started its programs with an interface that takes such characters apart. The review also found that no test sees where `script show` and `script save` print, a part of a long secret in the note about a navigation, and an error that did not give its reason.

## What Changes

- Every program that the CLI starts gets its arguments as they are.
- An address in a message is shortened after the secrets are taken out of it.
- A step that is refused at the step because of a captured secret says why, as one that is refused before the run does.
- The specification says how often an `after` is asked, and what each command writes to stdout and to stderr.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `js-execution`: the characters of a script
- `script-library`: the address in a message, the reason of a refusal at the step, and what is written where
- `script-exec`: how often an `after` is asked

## Impact

- Affected specs: js-execution, script-library, script-exec
- Affected code:
  - Modified: Sources/SafariBrowser/MCP/MCPCommandProcess.swift, Sources/SafariBrowser/Utilities/URLText.swift, Sources/SafariBrowser/Scripts/ScriptSecrets.swift, Sources/SafariBrowser/Scripts/NamedScript.swift, Sources/SafariBrowser/Commands/ScriptCommand.swift, Sources/SafariBrowser/Exec/VariableStore.swift, Tests/SafariBrowserTests/MCPCommandProcessTests.swift, Tests/SafariBrowserTests/NamedScriptTests.swift, README.md, CLAUDE.md, CHANGELOG.md
  - New: (none)
  - Removed: (none)
