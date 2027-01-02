## Why

`snapshot` prints one line for each element, and the labels in it are written by the page. A label with a line end began a line of its own, which could look like another element. A person or an agent that acts on the listing could be misled. An escape sequence could write over the lines above.

## What Changes

- Each line is printed with its control characters shown as escapes.
- The requirement that a command prints the text of a page without escapes says that a listing is not meant.
- The name of a table has one space for a run of whitespace, as a heading has.

## Impact

- Affected specs: snapshot, js-execution
- Affected code:
  - New: Tests/SafariBrowserTests/SnapshotLineTests.swift
  - Modified: Sources/SafariBrowser/Commands/SnapshotCommand.swift, CHANGELOG.md
