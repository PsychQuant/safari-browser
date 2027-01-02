## Why

The `href` of a link in an SVG is an object, not a text. `snapshot` took a part of it as if it were a text, so one such link without a text of its own made the whole listing fail. With `--json` the address was an empty object.

## What Changes

- The address of a link in an SVG is read from that object, in the text and with `--json`.

## Impact

- Affected specs: snapshot
- Affected code:
  - New: Tests/SafariBrowserTests/SnapshotSVGLinkTests.swift
  - Modified: Sources/SafariBrowser/Commands/SnapshotCommand.swift
