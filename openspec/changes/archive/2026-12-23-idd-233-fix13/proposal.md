## Why

The specification said that `js --large` compares the addresses of all tabs of the window for every target. When Safari gives no id for the window, there is only the position to compare.

## What Changes

- The specification names that case. A test pins it.
- A shape check: the page steps of `screenshot` go to the target that was resolved.

## Impact

- Affected specs: document-targeting
- Affected code:
  - Modified: Tests/SafariBrowserTests/ResolvedReadGuardTests.swift
