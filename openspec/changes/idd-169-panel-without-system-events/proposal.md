## Why

A native upload without keystrokes took 10.0 s at the median, and the one with keystrokes that it replaced 6.1 s (#169, measured in turn on one Mac, six times each). A question to System Events takes 70 to 160 ms there. The worker asks some fifty, because it checks the window, the dialog and the focus again before each action.

## What Changes

- The worker reads the window and its dialog by the accessibility API, which answers all of it in less than a millisecond. The checks are the same ones, at the same places.
- The button of the dialog is found and pressed the same way. It is looked for again right before the press.
- While the "Edit" menu is open, the window is known by its id. It was known by its title, so a page that changed its title in that moment stopped the upload.

- A selection that cannot be read is read again for up to 3 seconds. The slow questions had hidden that the file dialog builds its list anew after Paste; without them the first real upload stopped there.
- When Safari does not come to the front, the upload says so after 10 seconds, before anything is clicked. It waited for its whole time and then spoke of a file dialog that was never opened.

## Non-Goals

- The "Edit" menu is still opened and pressed by System Events.
- The questions to Safari itself stay: each takes about 10 ms.

## Impact

- Affected specs: file-upload
- Affected code:
  - Modified: Sources/SafariBrowser/Utilities/NativeUploadScript.swift, Sources/SafariBrowser/Utilities/NativeUploadWorker.swift, Sources/SafariBrowser/Utilities/NativeUploadSelectionProbe.swift, README.md, CLAUDE.md, CHANGELOG.md, docs/operation-paths.md
  - New: Sources/SafariBrowser/Utilities/NativeUploadPanelReader.swift
