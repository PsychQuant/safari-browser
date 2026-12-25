## Why

The third review of #464 found that an example of the specification stands under a scenario with the opposite outcome, and that no test fails when the time of the navigation is taken too early.

## What Changes

- The example of the time that counts stands under the scenario it belongs to, and Safari is slow before the navigation in it as well.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `navigation`: where the example of the time that counts stands, and a slow Safari before the navigation

## Impact

- Affected specs: navigation
- Affected code:
  - Modified: Tests/SafariBrowserTests/OpenFromPDFTests.swift
  - New: (none)
  - Removed: (none)
