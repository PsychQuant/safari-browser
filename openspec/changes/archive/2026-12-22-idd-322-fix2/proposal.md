## Why

The review of #322 found that two `open` on one PDF took each other's mark for a new page, and that the last read was made before the 5 seconds were over.

## What Changes

- The mark is a property named for the call, so that calls and pages cannot collide.
- The last read is made when the 5 seconds end, and has a second to be answered.

## Impact

- Affected specs: navigation
- Affected code:
  - Modified: Sources/SafariBrowser/SafariBridge.swift, Tests/SafariBrowserTests/OpenFromPDFTests.swift
