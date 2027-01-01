## Why

`pdf` typed the path of the file into the panel that saves: three key presses, the clipboard, and Safari in front until the file was there. The person could not type meanwhile. Measured on 2027-01-01 (macOS 27.4): Safari has to be in front only for the press of "Export as PDF…". The panel then opens and can be answered while another application is in front (#102).

## What Changes

- `pdf` presses the menu item and answers the panel through Accessibility, by identifiers that do not depend on the language, and gives the front back right after the menu item. In five exports on a real Safari the front was taken for 0.12 to 0.15 seconds. A window in another Space is the exception: its panel is answered before the front goes back.
- No key is pressed and the clipboard is not used, so what was written for both goes: the typing script, its button names, and the lines about a lost clipboard (#549).
- The panel saves into the folder that was used last. The file is found and moved as `dialog save-pdf` does (#302).
- A window with a dialog, and a missing permission, stop the command before Safari moves.
- `--allow-hid` stays: Safari still comes to the front for a moment.

## Non-Goals

- An export with Safari in the background all the time: the menu item is disabled then, whatever window is the main one.
- Another name for `--allow-hid`.
- A measurement of the case in which macOS goes to another Space for the window: it is tested with a stand-in only.
- A window in a full-screen Space while Safari has others on the desktop that is shown: macOS does not go there, so the window cannot be read, and the command fails with nothing pressed (measured).

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `pdf-export`: how the page is exported, and what an error says
- `verified-pdf-publication`: what the shared time covers
- `file-dialog-confirmations`: the button of each panel
- `non-interference`: the confirmation and the warning of `pdf`; no place presses a key
- `document-targeting`: what follows the script of `pdf`
- `file-upload`: `pdf` takes the same turn

## Impact

- Affected specs: pdf-export, verified-pdf-publication, file-dialog-confirmations, non-interference, document-targeting, file-upload
- Affected code: Sources/SafariBrowser/Commands/PdfCommand.swift, Sources/SafariBrowser/Utilities/PDFExport.swift, Sources/SafariBrowser/Utilities/PrintPanelPDF.swift, Sources/SafariBrowser/Utilities/FileDialogDiagnostics.swift, Sources/SafariBrowser/SafariBridge.swift, README.md, CLAUDE.md, docs/operation-paths.md, CHANGELOG.md
