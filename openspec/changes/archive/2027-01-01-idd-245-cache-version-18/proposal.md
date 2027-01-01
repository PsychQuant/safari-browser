# Proposal: idd-245-cache-version-18

## Why

`pdf-cache` was never tried on a real tab (#245), and since macOS 27.3 it does not work at all: Safari writes its cache as `Version 18`, and the command reads only `Version 17` (#375).

The layout that it reads is the same in both. In a real `Version 18` cache all 11564 records parsed as before, each with a hash equal to its file name, and all 4478 bodies beside them had the length and the SHA-1 that their record gives. The public source of WebKit has the same fields in the same order.

## What Changes

- `Version 18` is read as `Version 17` is. When both folders exist, the newer one is read.
- A version that nobody checked still stops the command.
- The README says what was measured on a real Safari: which PDFs are cached, and that a private window leaves none.

## Non-Goals

- PDFs that are stored inside their record, because they are small, are still not covered. `save-pdf` saves them from the tab.
- `Version 19`, which the source of WebKit has by now, is not accepted before it was seen.

## Impact

- Affected specs: `pdf-cache`
- Affected code:
  - Modified: Sources/SafariBrowser/Utilities/WebKitCacheReader.swift, Sources/SafariBrowser/Utilities/PDFCacheFailure.swift, Tests/SafariBrowserTests/WebKitCacheReaderTests.swift, README.md, CLAUDE.md, CHANGELOG.md

Refs #245, #375
