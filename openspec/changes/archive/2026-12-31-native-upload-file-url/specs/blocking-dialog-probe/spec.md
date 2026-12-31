## MODIFIED Requirements

### Requirement: Native command warnings
Targeted native operations SHALL invoke the gate after target resolution and before acting. This includes close, pdf, tab focus, upload, save-image, ordinary screenshot, and tabs with an explicit window. Warnings SHALL remain on stderr and MUST NOT by themselves fail a read-only operation. A command names the first dialog that it finds, and does not name it again while it is there, except when the worker of a native `upload`, whose click opens a dialog of Safari, has run out of time. When a call has run out of time and another dialog is in the window, that one SHALL be named as well (#570). A dialog is another one when its text or its buttons differ, when it is in another window, or when the window was found without it in between; two that are alike cannot be told apart otherwise. `open` SHALL NOT replace the page of a tab while the gate has evidence of a dialog on its window (#360): it SHALL fail before it navigates, name the dialog, and name `--new-tab`. `back`, `forward` and `reload` leave the page too. They run JavaScript in it, and like every command that does so they SHALL fail before anything is sent while the gate has evidence of a dialog on the window of their tab, with an error that has the text and the buttons of the dialog (#455). A state that is unknown (not probed, or Accessibility not granted) SHALL NOT stop any of the four.

#### Scenario: Window tab listing
- **WHEN** tabs --window resolves a window that has a blocking dialog
- **THEN** it emits the warning on stderr and retains its existing stdout format.

#### Scenario: A dialog is named

- **WHEN** a dialog is in the window of the target
- **THEN** one line on stderr has its text and its buttons

##### Example: another dialog after a timeout

- **GIVEN** a command that named the dialog `Sure?` at its start
- **WHEN** a call runs out of time and the window has the dialog `Leave the page?`
- **THEN** a second line names that one, once
- **AND** nothing is written when it is the first dialog still, and when no call ran out of time
- **AND** a second `Sure?` is named when the window was found without a dialog between the two

##### Example: a file dialog that was left open

- **GIVEN** an `upload --native` that ran out of time and left its file dialog open
- **WHEN** a command stops because of that dialog
- **THEN** the error says that it is a dialog of the page or one of Safari itself, and names `upload --native`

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

#### Scenario: back, forward and reload do not leave a page under a dialog

- **WHEN** `back`, `forward` or `reload` would leave the page of a tab whose window is known to have a dialog
- **THEN** it exits with a non-zero status and no script is sent to the page

##### Example: each of the three

- **GIVEN** window 202 shows a dialog with the text `Save as`, and window 101 has none
- **WHEN** user runs each of the three with `--window-id 202`, `--window 2`, a part of the address of a tab of that window, and, with the dialog in the front window, without a target
- **THEN** the page is not left, and the error has the text and the buttons of the dialog
- **AND** when the state of the window is not known, or Accessibility is not granted, the page is left, also while another window has a dialog
