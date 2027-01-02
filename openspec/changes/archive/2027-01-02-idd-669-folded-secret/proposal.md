## Why

`script run` replaces a secret in its output. `snapshot` folds the whitespace in the text of a heading, a link or a button, tabs and no-break spaces included. The search for a secret knew only a form with its line ends folded, so a secret with a tab in it was printed.

## What Changes

- The form that such a listing has is searched for as well. It makes no word of a step a secret.

## Impact

- Affected specs: script-library
- Affected code:
  - Modified: Sources/SafariBrowser/Scripts/ScriptSecrets.swift, Tests/SafariBrowserTests/NamedScriptTests.swift, CHANGELOG.md
