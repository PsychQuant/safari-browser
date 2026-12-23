## Why

The rule for text about the listing had gaps: the listing of the `WebKitPDFs` folders did not say what a row is for, its caution spoke of a URL that those rows do not have, and three errors were not covered. Long addresses were cut at the end, where the file name is, so two PDFs could look the same.

## What Changes

- The places that say what a row is for are a closed list, and each does.
- Addresses in the output of `pdf-cache` are not cut.
- The selection forms name `--file <folder>/<name>`, and the refusal of a name in two folders says that the files can be different PDFs.
- The specification says that JSON has file names as they are.

## Impact

- Affected specs: pdf-cache
- Affected code:
  - Modified: Sources/SafariBrowser/Commands/PDFCacheCommand.swift, Sources/SafariBrowser/Utilities/PDFCacheFailure.swift, Sources/SafariBrowser/Utilities/PDFCacheFormat.swift, Sources/SafariBrowser/Utilities/PDFCacheSelection.swift, Sources/SafariBrowser/Utilities/URLText.swift, Tests/SafariBrowserTests/PDFCacheGuidanceTests.swift, Tests/SafariBrowserTests/PDFCacheSafetyTests.swift
