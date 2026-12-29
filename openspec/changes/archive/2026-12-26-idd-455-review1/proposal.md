## Why

The first review of #455, #466, #473, #539, #542 and #549 found that a window whose Space the window server does not know was looked for at its position, where another window can be, without a word; that the error of a failed file dialog had two lines in it that the script writes for the program; and that a new tab was made in the front window also when that one is in another Space, which can make the Mac change its Space. No test held that windows of other Spaces are asked for, the specification of the buttons said less than the program does, nothing is said about the clipboard after Ctrl-C, and two sentences of the changelog were wrong.

## What Changes

- A window that has an id is asked for by that alone. When nothing is known of it, it counts as being here, and stderr says so.
- When the window that would get the new tab is in another Space as well, no tab is made: the page becomes the current tab of its window, which is not raised.
- The error of a failed file dialog has no line about the clipboard.
- The specification names the buttons, and says when nothing is said about the clipboard.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `human-emulation`: which window is asked for, and a front window in another Space
- `non-interference`: the same exception to layer 4
- `navigation`: no window of the profile, or the front window, is here
- `file-upload`: the names of the buttons, the error of a script that fails, and Ctrl-C

## Impact

- Affected specs: human-emulation, non-interference, navigation, file-upload
- Affected code:
  - Modified: Sources/SafariBrowser/SafariBridge.swift, Sources/SafariBrowser/Commands/OpenCommand.swift, Sources/SafariBrowser/Utilities/FileDialogDiagnostics.swift, Sources/SafariBrowser/Utilities/WindowSpaces.swift, Tests/SafariBrowserTests/OpenNewTabWindowTests.swift, Tests/SafariBrowserTests/WindowSpacesTests.swift, Tests/SafariBrowserTests/FileDialogDiagnosticsTests.swift, CHANGELOG.md
  - New: (none)
  - Removed: (none)
