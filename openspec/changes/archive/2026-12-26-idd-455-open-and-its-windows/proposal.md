## Why

On macOS 27 the call that told in which Space a window is answers nothing, so `open --foreground` raised a page of another Space, and no test and no message showed it (#473). A run of `upload --native` that ended in the time limit left the path of the file in the clipboard without a word (#549). `open` called a page that is in front one in the background, and advised to ask the person before it is shown (#542). A page with a global named `performance` got a note that is wrong for it (#539). And nothing said that `back`, `forward` and `reload` stop at a dialog (#455).

## What Changes

- The Space of a window is read with calls that answer, for each display. When they do not, that is said.
- The clipboard is back as soon as the path is pasted. When the script is stopped before that, it is said.
- The line about a page in the background is only for a page that is there.
- The page that takes the place of a PDF is asked for its age in a way that it cannot change.
- The requirements name what `back`, `forward` and `reload` do under a dialog, and which button of a file dialog is clicked.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `human-emulation`: how the Space of a window is known, and what is said when it is not
- `non-interference`: the same, by reference, and what is said about a page in front
- `file-upload`: when the clipboard is back, and which button is clicked
- `pdf-export`: the clipboard, by reference
- `navigation`: how the age of a page is asked
- `blocking-dialog-probe`: `back`, `forward` and `reload`

## Impact

- Affected specs: human-emulation, non-interference, file-upload, pdf-export, navigation, blocking-dialog-probe
- Affected code:
  - Modified: Sources/SafariBrowser/SafariBridge.swift, Sources/SafariBrowser/Commands/OpenCommand.swift, Sources/SafariBrowser/Commands/PdfCommand.swift, Sources/SafariBrowser/Utilities/FileDialogDiagnostics.swift, README.md, CHANGELOG.md, CLAUDE.md
  - New: Sources/SafariBrowser/Utilities/WindowSpaces.swift
  - Removed: (none)
