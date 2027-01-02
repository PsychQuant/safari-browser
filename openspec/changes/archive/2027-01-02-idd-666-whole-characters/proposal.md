## Why

`snapshot` cuts long texts by UTF-16 units, and a cut can leave one half of an emoji. The JSON with that half in it could not be read, so nothing was listed, and the command still ended with success. The page looked empty.

## What Changes

- A half of a surrogate pair becomes U+FFFD before the page answers.

## Impact

- Affected specs: snapshot
- Affected code:
  - Modified: Sources/SafariBrowser/Commands/SnapshotCommand.swift, Tests/SafariBrowserTests/SnapshotLineTests.swift, CHANGELOG.md
