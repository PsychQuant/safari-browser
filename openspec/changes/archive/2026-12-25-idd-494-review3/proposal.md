## Why

The third review of #494 found three changes that no requirement stated, that `tab <N>` in the front window also ended the notes of the windows of other profiles, that some errors advise an action which changes what the person sees without saying to ask, and that no test held which window `open --new-window` prints.

## What Changes

- A command that chose what one window shows ends the note of that window. Those of the others count with `--profile`.
- Each text that advises such an action says that an agent should ask the person first; the requirement lists the actions.
- The requirements state the end of the notes after a window through the menu, the warning above 5 MB, and what `safari_action` answers when a command fails.
- `screenshot --full` counts as a command that changes the page.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `non-interference`: the notes of the other windows, which texts say to ask, and a window without an id
- `file-upload`: the warning above 5 MB
- `reply-tool`: a command that fails

## Impact

- Affected specs: non-interference, file-upload, reply-tool
- Affected code:
  - Modified: Sources/SafariBrowser/Utilities/BackgroundTabs.swift, Sources/SafariBrowser/SafariBridge.swift, Sources/SafariBrowser/Commands/OpenCommand.swift, Sources/SafariBrowser/Commands/TabCommand.swift, Sources/SafariBrowser/Commands/PdfCommand.swift, Sources/SafariBrowser/Commands/UploadCommand.swift, Sources/SafariBrowser/Commands/ScreenshotCommand.swift, Sources/SafariBrowser/Utilities/Errors.swift, Sources/SafariBrowser/Utilities/BackgroundTabDiagnostics.swift, channel/channel.ts, channel/command-output.js, Tests/SafariBrowserTests/ForegroundTests.swift, README.md, CHANGELOG.md, CLAUDE.md, docs/operation-paths.md
  - New: (none)
  - Removed: (none)
