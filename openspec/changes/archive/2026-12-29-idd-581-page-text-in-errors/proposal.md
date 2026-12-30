## Why

What a page throws is part of the error of a command, and went to the terminal as it was. The page chooses that text, so it could move the cursor, clear lines, set the title of the window, or write lines that look like output of the tool (#581).

## What Changes

- In the error of every command, a control character in a text that comes from the page is shown as an escape, such as `\u{1B}` or `\n`.
- An ordinary message reads as it did: quotation marks and backslashes stay as they are.
- `script run` takes a secret out of an error also where its control characters are shown as escapes.

## Non-Goals

- What `js`, `get`, `console`, `errors` and the other commands print on stdout stays what the page gave. A script reads it. (An answer that begins with a joining character was taken for none by some commands. It is read now.)
- The texts of the tool itself, some with line breaks, stay as they are.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `js-execution`: a new requirement on the texts of a page in errors.
- `script-library`: the forms in which a secret is taken out of an error.

## Impact

- Affected specs: `js-execution`, `script-library`
- Affected code:
  - Modified: Sources/SafariBrowser/Utilities/TerminalText.swift, Sources/SafariBrowser/Utilities/PageAnswer.swift, Sources/SafariBrowser/Utilities/Errors.swift, Sources/SafariBrowser/Utilities/URLText.swift, Sources/SafariBrowser/SafariBridge.swift, Sources/SafariBrowser/Commands/JSCommand.swift, Sources/SafariBrowser/Commands/UploadCommand.swift, Sources/SafariBrowser/Utilities/UploadFrame.swift, Tests/SafariBrowserTests/UploadFrameTests.swift, Sources/SafariBrowser/Scripts/ScriptSecrets.swift, Tests/SafariBrowserTests/NamedScriptTests.swift, CHANGELOG.md
  - New: Tests/SafariBrowserTests/PageTextInErrorsTests.swift
