## Why

The review of #322 found that a sleep past the 5 seconds left the mark on the PDF, that a read that failed across the end was made again, and that a navigation that throws left a mark.

## What Changes

- The read after a sleep that ran past the end takes the mark away.
- A read that fails across the end is not made again.
- A navigation that throws takes its mark away.

## Impact

- Affected specs: navigation
- Affected code:
  - Modified: Sources/SafariBrowser/SafariBridge.swift, Tests/SafariBrowserTests/OpenFromPDFTests.swift
