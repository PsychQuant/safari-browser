## Why

The scenario of `snapshot-filtering` said that discarded nodes need no geometry read. That holds for a node beyond the depth limit only: one that is left out for its size is measured first. The code was right and the sentence was not. No test failed when the rule that leaves out elements without an offset parent was taken away.

## What Changes

- The scenario says which read each kind of discarded node is spared.
- A scenario and a test for elements without an offset parent.

## Impact

- Affected specs: snapshot-filtering
- Affected code:
  - Modified: Tests/SafariBrowserTests/SnapshotFilterTests.swift
