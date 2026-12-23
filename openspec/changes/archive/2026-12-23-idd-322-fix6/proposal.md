## Why

The review of #322 found that no test ran the command of the report, `open --url`, through the read-back, that another window coming to the front was taken for the new page when the window's id could not be read before the navigation, and that the script's answer, which a daemon logs, held the query of the PDF's address.

## What Changes

- The script that navigates also reads the number of the tab and the id of its window when the target does not hold them; without them nothing is guessed.
- The script's answer ends the address at its `?` or `#`.
- The warning of `open` is the seventh place in the list of those that show a tab's address shortened.

## Impact

- Affected specs: navigation, document-targeting
- Affected code:
  - Modified: Sources/SafariBrowser/SafariBridge.swift, Tests/SafariBrowserTests/OpenFromPDFTests.swift, README.md, CHANGELOG.md
