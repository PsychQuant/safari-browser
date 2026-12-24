## Why

At a failure, `pdf-cache` sent the caller to its listing. A row is not tied to any tab and shows no query, so a row with the same URL can be a different PDF; one was copied that way with exit code 0 (#340). For two files with one name, the error named `--key`, which that form refuses (#337). Rows showed credentials and path parameters that error messages leave out (#342).

## What Changes

- The listing is described as a way for a person to identify a PDF, not as the next step. A tab selection names `save-pdf`, and a key prefix that matches several asks for a longer one.
- `--file <folder>/<name>` selects one of several files with the same name.
- Rows, candidates, JSON and `get` leave out credentials and path parameters and cut long addresses. This changes the output. Matching stays on the whole address.

## Impact

- Affected specs: pdf-cache
- Affected code:
  - Modified: Sources/SafariBrowser/Commands/PDFCacheCommand.swift, Sources/SafariBrowser/Utilities/PDFCacheFailure.swift, Sources/SafariBrowser/Utilities/PDFCacheFormat.swift, Sources/SafariBrowser/Utilities/PDFCacheSelection.swift, Tests/SafariBrowserTests/PDFCacheTests.swift, Tests/SafariBrowserTests/PDFCacheSafetyTests.swift
  - New: Tests/SafariBrowserTests/PDFCacheGuidanceTests.swift
