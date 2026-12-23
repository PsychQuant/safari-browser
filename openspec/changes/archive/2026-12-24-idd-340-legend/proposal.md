## Why

The legend of `pdf-cache list` said that a row is not tied to any tab, but not that rows which look the same can be different PDFs; only the `--json` caution did. The README still said that long addresses are cut.

## What Changes

- The legend and the caution of a source share one sentence.
- The error for a `--key` that matches nothing is in the list of places that say what a row is for; it did already.

## Impact

- Affected specs: pdf-cache
- Affected code:
  - Modified: Sources/SafariBrowser/Utilities/PDFCacheFormat.swift, Tests/SafariBrowserTests/PDFCacheGuidanceTests.swift, Tests/SafariBrowserTests/PDFCacheSafetyTests.swift, README.md
