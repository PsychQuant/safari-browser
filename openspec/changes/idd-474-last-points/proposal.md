## Why

The issues #474 and #395 collected small points that no other change covered: errors that advised a command which addressed another tab, a window that opened while the windows were listed, a scheme that was the start of a query, and sentences of the specification that left a case out.

## What Changes

- The error for a file above 10 MB says to run the same command again with `--native`, in the place of a command line of its own that had lost the flags of the call
- `screenshot --element` suggests `js` commands that a shell reads as they stand
- `open --new-window --profile` asks for the ids of all windows once more before it presses the menu item
- `save-image` says that an address has no scheme when it has none, and prints no address after a download that was cancelled
- The specification names cases that it left out: a new tab that opens to the left, the front window that a new tab goes to, `open --replace-tab` without a target flag, the second form of `js` code with a URL flag, a tab that closes while one opens elsewhere, a relative upload path, a dialog that holds up `--with-cookies`, and the window that `screenshot` takes when no name of a window can be read

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `file-upload`: the way out for a file above the limit; a relative path
- `screenshot`: the suggested commands; the window without a readable name
- `page-visibility`: a window that opens while the others are listed
- `navigation`: a tab that opens to the left
- `human-emulation`: which window the new tab goes to
- `non-interference`: the same
- `document-targeting`: `open --replace-tab` and the second form of `js` code
- `wait`: a tab that closes while another opens elsewhere
- `save-image`: addresses without a scheme, failures without a status, dialogs

## Impact

- Affected specs: file-upload, screenshot, page-visibility, navigation, human-emulation, non-interference, document-targeting, wait, save-image
- Affected code:
  - Modified: Sources/SafariBrowser/Commands/UploadCommand.swift, Sources/SafariBrowser/Commands/SaveImageCommand.swift, Sources/SafariBrowser/Commands/SetupCommand.swift, Sources/SafariBrowser/Commands/WaitCommand.swift, Sources/SafariBrowser/Utilities/Errors.swift, Sources/SafariBrowser/Utilities/ProfileWindow.swift, Sources/SafariBrowser/Utilities/WindowChoice.swift, Sources/SafariBrowser/Daemon/PreCompiledScripts.swift, Sources/SafariBrowser/SafariBridge.swift
  - New: (none)
  - Removed: (none)
