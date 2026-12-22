## Why

The review of #360 found two things that `open` does and the specification did not say.

## What Changes

- `open --replace-tab` without a target navigates first and activates Safari last.
- A matching tab in the front window is switched to by the id of the window as well.
- The tests count the tabs that the scripts make, and see a tab that is changed with `set URL`.

## Impact

- Affected specs: navigation
- Affected code:
  - Modified: Tests/SafariBrowserTests/OpenNewTabWindowTests.swift
