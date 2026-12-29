## Why

A review of the merged branch found two rules for the same question: whether the tab at the resolved position is still the tab that was found. The first script asked whether its URL still satisfies the flag, so with `--first-match` a neighbour was closed or exported in its place. The later steps compared the URL with the one that was read, so a page that writes a fragment into its own address stopped an upload or a capture. A plain screenshot did not look at the tab again at all, and the window was looked for by its place and title.

## What Changes

- One URL check for every step: the flag and the page that was read, and with `--first-match` or `--url-regex` the whole URL that was read
- `pdf` reads the address once, and checks what it read
- `screenshot` looks at a named tab once more right before the picture, and finds the window by its id (#391)
- The error of `open --profile` for a tab that is gone lists the pages of that profile only
- A step of a script does not count a window without an id within the profile twice (#510)

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `document-targeting`: the URL check and the profile
- `screenshot`: the last look, and the window by its id
- `file-upload`: the same URL check
- `pdf-export`: the URL is read once

## Impact

- Affected specs: document-targeting, screenshot, file-upload, pdf-export
- Affected code:
  - Modified: Sources/SafariBrowser/SafariBridge+WindowLevel.swift, Sources/SafariBrowser/SafariBridge.swift, Sources/SafariBrowser/Commands/CloseCommand.swift, Sources/SafariBrowser/Commands/PdfCommand.swift, Sources/SafariBrowser/Commands/ScreenshotCommand.swift, Sources/SafariBrowser/Commands/UploadCommand.swift, Sources/SafariBrowser/Exec/InProcessStepDispatcher.swift, Sources/SafariBrowser/Utilities/Errors.swift
  - New: (none)
  - Removed: (none)
