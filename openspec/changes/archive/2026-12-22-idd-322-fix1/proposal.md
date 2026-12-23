## Why

The review found that a fixed mark can be taken for that of another document, that the comparison of addresses skipped a file loaded again and warned for another place in the same file, and that a cancelled wait failed a navigation that was done. The first proposal also says that the address is read; what is read is whether the document still has the mark.

## What Changes

- The mark is a value of the call, and a document that does not keep it is reported as not checked.
- The page decides whether the new address is only another place in the document.
- A cancelled wait ends without an error.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `navigation`: reading back a navigation that leaves a PDF

## Impact

- Affected specs: navigation
- Affected code:
  - New: (none)
  - Modified: Sources/SafariBrowser/SafariBridge.swift, Tests/SafariBrowserTests/OpenFromPDFTests.swift, CLAUDE.md
  - Removed: (none)
