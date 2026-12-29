## Why

The review of #233 found that `save-image` asked for the Referer and the User-Agent after the element, possibly in another tab, that `get text` named a tab whose text a dialog held back, and that the specs promised more than two Apple events can.

## What Changes

- `save-image` reads the address of the page and the User-Agent with the element.
- `get text` prints the second warning only once an empty text was found not to be a dialog's doing.
- The specs say what the checks do not see.

## Impact

- Affected specs: document-targeting, screenshot, save-image
- Affected code:
  - Modified: Sources/SafariBrowser/SafariBridge.swift, Sources/SafariBrowser/Commands/SaveImageCommand.swift, Tests/SafariBrowserTests/ResolvedReadGuardTests.swift, Tests/SafariBrowserTests/SaveImageTests.swift, CHANGELOG.md
