## Why

The review of #360 found three choices of the code that the requirement did not state: which window `--replace-tab` takes as the front one, that a tab is switched before its window is raised, and what happens when the listing has no id for a window.

## What Changes

- The requirement states the three choices. The behaviour does not change.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `navigation`: the front window of `--replace-tab`, the order of focusing, and a window without an id

## Impact

- Affected specs: navigation
- Affected code:
  - New: (none)
  - Modified: Tests/SafariBrowserTests/OpenNewTabWindowTests.swift
  - Removed: (none)
