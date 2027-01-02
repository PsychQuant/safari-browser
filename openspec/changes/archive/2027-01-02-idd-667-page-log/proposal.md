## Why

`console` and `errors` joined the messages of a page with line ends and printed them as they were. A message with a line end looked like two, and an escape sequence in one could write over the lines above.

Since #664 `snapshot` shows control characters as escapes. A script that captured such a listing no longer saw a secret in it, when the secret has such a character. And the name of a table was folded there, which hid a tab of a secret from the search for it.

## What Changes

- The further lines of a message are indented by four spaces.
- Control characters, tabs aside, are shown as escapes.
- A step of a script whose captured value shows a secret with escapes is treated as one that has the secret.
- The name of a table is not folded any more; a line end in it is shown as `\n`.

## Impact

- Affected specs: debug-tools, js-execution, script-library, snapshot
- Affected code:
  - New: Sources/SafariBrowser/Utilities/PageLog.swift, Tests/SafariBrowserTests/PageLogTests.swift
  - Modified: Sources/SafariBrowser/Commands/ConsoleCommand.swift, Sources/SafariBrowser/Commands/ErrorsCommand.swift, Sources/SafariBrowser/Commands/SnapshotCommand.swift, Sources/SafariBrowser/Scripts/ScriptSecrets.swift, Sources/SafariBrowser/Utilities/TerminalText.swift, Tests/SafariBrowserTests/NamedScriptTests.swift, Tests/SafariBrowserTests/SnapshotLineTests.swift, README.md, CHANGELOG.md
