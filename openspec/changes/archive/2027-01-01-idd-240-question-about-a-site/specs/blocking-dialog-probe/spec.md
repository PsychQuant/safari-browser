## MODIFIED Requirements

### Requirement: Window chrome exclusion
This requirement covers the entry probe only. The global scanner (`dialog list`, `dialog dismiss`, `is dialog`, and the dialog state in `documents`, `tabs` and exec `documents` steps) keeps its own copy of the same dialog test and walks the whole window including the toolbar, tab bar and tabs. It recognises a dialog subrole on a window root only when the window is not a browser window, which it tells by a toolbar or a tab bar directly under the window (`global-dialog-inspection`, #333). The scanner therefore still sees everything the entry probe leaves out, except that neither takes a browser window itself, or the toolbar directly under a listed window, for a dialog. When it could not tell in time whether a window root with a dialog subrole is a browser window, that root stays a candidate, a toolbar or tab bar directly under it is not walked, and the answer is incomplete.

The entry probe SHALL NOT enter window chrome, neither while looking for a dialog nor while reading a found dialog's text and buttons. Window chrome is a closed list of three, matched exactly: role `AXToolbar`, whatever its subrole; role `AXOpaqueProviderGroup` with subrole `AXOpaqueProviderList` (the tab bar); role `AXRadioButton` with subrole `AXTabButton` (a tab). The chrome test SHALL come before the dialog test, so a toolbar is never the matched dialog whatever subrole it reports; a tab bar or tab that reported a dialog subrole instead of its own would not match the list and would be tested as a dialog. The toolbar is decided on its role alone, so a subrole read that fails on it does not make the walk incomplete. While reading a found dialog's text and buttons, a tab bar or tab whose subrole cannot be read is left out. A skipped chrome subtree is an exclusion, not truncation: it SHALL NOT make a walk incomplete, and it MUST NOT turn an otherwise incomplete walk into clear. Dialogs in the tab content and sheets that are children of the window SHALL still be found.

The entry probe SHALL NOT treat its target window itself as the blocking dialog, whatever role or subrole the window reports; only nodes below it can be. The target is a browser window, and on Safari 27.2 a JavaScript dialog appears below it (in the tab content), never as the window itself. #326 recorded an unrelated web page window reporting subrole `AXDialog`; reading such a window as a dialog collects chrome text and buttons.

The list was measured on Safari 27.2 (2026-11-01, #328). The cause of the reported false positive is not known: the node was not reproduced, and the tree at the moment of the report (two of the four buttons appear only while the pointer is over the address field) was never measured. This requirement covers two shapes that would produce a dialog made of chrome: a dialog-like node inside the toolbar, tab bar or a tab, and the target window itself reporting a dialog subrole. Neither is confirmed; reading a whole multi-tab window as a dialog would collect every tab's title, not the single title reported. Known limits: (1) a dialog-like node below the window that contains both the tab bar and the toolbar is not covered — the probe still reports it as present with empty text and JavaScript commands still refuse; the debug line names its path, so a recurrence of that shape can be identified; (2) a blocking sheet that a future Safari attached under the toolbar would go unreported by the entry gate (`dialog list` still sees it); (3) a prompt that Safari anchored in the toolbar would not be inspected by the entry probe. The question whether a site may download is no such prompt: on macOS 27.4 it is an `AXGroup` / `AXDialog` in the tab content, where the dialogs of a page are, so the probe and `dialog list` find it, and the page under it still runs JavaScript (measured 2027-01-01, #240). Other questions of Safari about a site were not measured; (4) a genuine sheet's own tab view or toolbar is left out of the warning's text.

#### Scenario: Dialog-like node in the chrome
- **WHEN** a node with a dialog role or subrole is inside the toolbar, the tab bar or a tab button, and nothing else in the window is a dialog
- **THEN** the entry probe returns clear.

#### Scenario: Container spanning the chrome (known limit)
- **WHEN** a node below the window with subrole `AXDialog` contains the tab bar and the toolbar
- **THEN** the entry probe returns present with no readable message and no buttons, and the debug line prints its path.

#### Scenario: Target window reporting a dialog subrole
- **WHEN** the target window itself reports subrole `AXDialog`, its toolbar holds titled buttons, and nothing below the window is a dialog
- **THEN** the entry probe returns clear, not present with the toolbar's buttons.

#### Scenario: Content dialog after chrome
- **WHEN** the tab bar and the toolbar precede the content path, each holding a dialog-like node, and the content holds a dialog at depth 3
- **THEN** the probe returns present with the content dialog's own message and buttons.

#### Scenario: Window with many tabs
- **WHEN** the tab bar holds more tab buttons than the node budget and the rest of the window is read completely
- **THEN** the probe returns clear rather than unprobed.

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
- **THEN** the error says that it can be a panel that prints, saves or chooses a file, such as one that an `upload --native` left open, and how to cancel it

##### Example: a question of Safari about the site

- **GIVEN** a page that began a download, and Safari asks whether the site may download
- **WHEN** a command stops because of that question
- **THEN** the error says that it can be a question of Safari itself, that what was done on the page is not to be repeated, and that to allow a download changes a setting of Safari, which is for the person to decide
- **AND** it does not say that JavaScript cannot run under it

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
