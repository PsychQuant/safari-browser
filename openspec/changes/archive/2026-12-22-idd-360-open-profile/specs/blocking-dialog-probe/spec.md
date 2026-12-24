## MODIFIED Requirements

### Requirement: Native command warnings
Targeted native operations SHALL invoke the gate after target resolution and before acting. This includes close, pdf, tab focus, upload, save-image, ordinary screenshot, and tabs with an explicit window. Warnings SHALL remain on stderr and MUST NOT by themselves fail a read-only operation. `open` SHALL NOT replace the page of a tab while the gate has evidence of a dialog on its window (#360): it SHALL fail before it navigates, name the dialog, and name `--new-tab`. A state that is unknown (not probed, or Accessibility not granted) SHALL NOT stop it.

#### Scenario: Window tab listing
- **WHEN** tabs --window resolves a window that has a blocking dialog
- **THEN** it emits the warning on stderr and retains its existing stdout format.

#### Scenario: open does not navigate a page under a dialog

- **WHEN** `open` would navigate a tab (`--replace-tab`, or a flag that names a tab or a window) and the window of that tab is known to have a dialog
- **THEN** it exits with a non-zero status and the page is not navigated

##### Example: a save panel

- **GIVEN** window 202 shows a dialog with the text `Save as` and `report.pdf`
- **WHEN** user runs `safari-browser open https://n.example/ --window-id 202`
- **THEN** nothing is navigated, and the error has the dialog's text and `--new-tab`

##### Example: nothing known, or a new tab

- **GIVEN** a window whose state could not be probed, and one that has a dialog
- **WHEN** user runs `open` with `--window-id` for the first, and with `--new-tab --window-id` for the second
- **THEN** the first is navigated, and the second gets a new tab
