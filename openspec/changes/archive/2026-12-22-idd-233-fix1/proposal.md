## Why

The first review round of #233 found sentences of the two requirements that promise more than the code does, and a second `--first-match` warning that was printed before the tab it names was read.

## What Changes

- The second `--first-match` warning is printed after the read it names was answered, not before the attempt.
- The document-targeting requirement says which commands print it, and what `save-image --with-cookies` does and does not guarantee.
- The screenshot requirement says that the check of the page steps compares positions, that the capture is of the window, and that putting the scroll position back is best effort.

## Impact

- Affected specs: `document-targeting`, `screenshot`
- Affected code:
  - Modified: Sources/SafariBrowser/SafariBridge.swift, Tests/SafariBrowserTests/ResolvedReadGuardTests.swift, CHANGELOG.md, CLAUDE.md
