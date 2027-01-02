## Why

The change of #674, #676, #677 and #678 read an element of more than 262,144 units in parts, where one answer of Safari brings all of it, and called an element empty at the second question a page that gave no answer. Its specification was a copy of the issues, and the specifications of the commands did not say what had changed.

## What Changes

- `get text` and `get html` with a selector give the whole content from the first answer, however long it is, and read in parts only when no answer came.
- An element that is empty at the second question is printed as an empty one.
- The specifications say what `--poll-ms` does, how many steps `find` takes, and how often `get text` and `get html` ask the page. `performance-roundtrips` is removed.

## Impact

- Affected specs: wait, document-targeting, page-info, performance-roundtrips
- Affected code:
  - Modified: Sources/SafariBrowser/Commands/GetCommand.swift, Sources/SafariBrowser/Commands/JSCommand.swift, Tests/SafariBrowserTests/ResultSlotGetTests.swift, Tests/SafariBrowserTests/PageRoundTripTests.swift, docs/roundtrip-benchmark.md
