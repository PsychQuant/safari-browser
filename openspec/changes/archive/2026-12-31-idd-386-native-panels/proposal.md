## Why

`dialog dismiss --cancel` was made for the panels that macOS draws for Safari (#339, #358, #386). On a real Safari it closed none of them. The folders of the side bar and the files in a panel were read as if the panel said them: 564 nodes of a file chooser, of which about 30 are the panel. So the look was never complete, nothing could be pressed, and the names of the person's folders were printed as the message.

`close` ended with exit code 0 while such a panel kept the window open (#595).

## What Changes

- The lists in a panel that chooses or saves a file are not entered. Such a panel is read whole, and no name of a folder or a file is printed.
- When such a panel was read whole, the page behind it is not asked any more. While Safari prints, the page does not answer, and the look ran out of time there.
- Of these panels and the one that prints only the button that cancels is pressed. They can be read whole now, but not what is selected in them, so any other button is left to the person.
- The button that cancels a panel that chooses or saves a file is known by its identifier, because these panels do not name it.
- A sheet is looked at before the page below it.
- `close` fails when Safari still has the tab after one second.

## Non-Goals

- A button is still pressed only after a complete look at the window.
- The panel that asks to allow a download was not seen (#240).

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `global-dialog-inspection`: a new requirement on the panels that macOS draws, and `--cancel` for two of them.
- `document-targeting`: a new requirement on a tab that stays open after `close`, and the scripts of `close` that keep the position of a window have its question too.

## Impact

- Affected specs: `global-dialog-inspection`, `document-targeting`
- Affected code:
  - Modified: Sources/SafariBrowser/Utilities/DialogTreeScanner.swift, Sources/SafariBrowser/Utilities/BoundedDialogProbe.swift, Sources/SafariBrowser/Utilities/DialogCandidate.swift, Sources/SafariBrowser/SafariBridge+WindowLevel.swift
  - Modified as well: Sources/SafariBrowser/Commands/DialogCommand.swift, Sources/SafariBrowser/Commands/CloseCommand.swift, Sources/SafariBrowser/Utilities/GlobalDialogProbe.swift, Sources/SafariBrowser/Utilities/BackgroundTabs.swift, Sources/SafariBrowser/SafariBridge.swift
  - New: Sources/SafariBrowser/Utilities/NativePanel.swift, Sources/SafariBrowser/Utilities/TabStaysOpen.swift, Tests/SafariBrowserTests/NativePanelTests.swift
