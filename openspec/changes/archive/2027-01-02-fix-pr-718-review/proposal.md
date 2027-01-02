## Why

`save-pdf` writes the bytes straight to a file in the destination's folder since #712. The specification of `save-pdf` and CLAUDE.md still asked for a private temporary folder and `copyVerified`, so the code contradicted them. The capability `performance-pdf-files` held the text of the issues (#696, #712), not what the commands do.

## What Changes

- `save-pdf` says what the publication does now.
- `performance-pdf-files` is removed. The part of it about cache records (#696) changes nothing that a command does, so no other specification says anything about it.
- The error for a temporary copy that could not be written is removed, because nothing raises it.

## Impact

- Affected specs: save-pdf, performance-pdf-files
- Affected code:
  - Modified: Sources/SafariBrowser/Utilities/SavePDFFailure.swift, Sources/SafariBrowser/Utilities/PDFCacheOutput.swift, Sources/SafariBrowser/Commands/SavePDFCommand.swift, Tests/SafariBrowserTests/TabPDFReaderTests.swift, CLAUDE.md
