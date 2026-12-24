## Why

The first review of the error for a missing front tab (#484) found that `pdf` and the file dialog of `upload` still gave the old answers, one of them with the tabs of other windows; that `js --large` asked twice; and that the requirement claimed commands that treat the state in their own way.

## What Changes

- `pdf` and the file dialog of `upload` look first, and say what is missing.
- `open --replace-tab` on a window without a tab says so too.
- Once nothing is there, nothing is asked again. With `--profile` nothing is asked.
- The requirement names the commands that answer in their own way, and the limit of the time.

## Impact

- Affected specs: document-targeting
- Affected code: Sources/SafariBrowser/SafariBridge.swift, Sources/SafariBrowser/ResultSlot.swift, Sources/SafariBrowser/Commands/PdfCommand.swift, Sources/SafariBrowser/Commands/UploadCommand.swift, Sources/SafariBrowser/Utilities/Errors.swift
