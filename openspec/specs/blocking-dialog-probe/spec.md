# blocking-dialog-probe Specification

## Purpose

TBD - created by archiving change 'dialog-probe-correctness'. Update Purpose after archive.

## Requirements

### Requirement: Stable target probing
Entry probes SHALL identify the target by a positive stable window ID and match Accessibility windows by that ID. AX list order and a focused non-browser window MUST NOT select a different target. Missing identity or failed ID reads SHALL be unprobed. An already-resolved positive ID absent from the AX list SHALL remain unprobed even when that list is empty.

#### Scenario: AX order differs
- **WHEN** AppleScript target ID is 42 and AX windows enumerate IDs 9 then 42
- **THEN** only window 42 is used to decide whether the target is blocked.

---
### Requirement: Expiring keyed verdicts
Gate state and refusal SHALL require an explicit target key and a fresh monotonic timestamp. A verdict SHALL expire after its TTL. Clear SHALL be distinct from Optional.none. Unscoped failure attribution MUST NOT use another window's dialog. The line of Requirement: A dialog in another window after a timeout names such a window as a possible cause; it refuses nothing and replaces no error.

#### Scenario: Switching targets and expiration
- **WHEN** A has a present verdict, B is checked, and A subsequently expires
- **THEN** B is never refused using A's verdict and expired A no longer authorizes refusal.

No executable check: the sentence added here only points at the other requirement, which has its own tests.

---
### Requirement: Bounded complete probing
The entry probe SHALL bound each caller wait below 100 ms and SHALL share a total 200 ms probe budget across one logical command and SHALL keep at most one AX worker in flight. A busy worker SHALL cause immediate unprobed without queuing. WebArea descendants SHALL be excluded from native UI inspection, and so SHALL be the group in which Safari shows a PDF (role `AXGroup` with subrole `AXPDFPluginSubrole`, macOS 27.4, #345); a page ARIA dialog MUST NOT be treated as a native blocker. The probe SHALL look at the window and the eight levels below it, as the global scanner does; a node of the eighth level that has children is a truncated branch. It SHALL look at the window and the five levels below it before anything further down, and what is further down takes none of the 128 nodes that one look may read from them. The text and the buttons of a dialog SHALL come from the dialog and the five levels below it. Deadline, failed native-UI reads, and unexamined truncated native-UI branches SHALL produce unprobed, never clear. Window chrome left out under Requirement: Window chrome exclusion is not a truncated branch. Late results MUST NOT modify a timed-out request's gate cache.

#### Scenario: Provider blocks
- **WHEN** window ID, role, children, text, or button reading stops responding
- **THEN** the caller returns unprobed within the waiting budget and a second request does not start another worker.

#### Scenario: Command exhausts its budget
- **WHEN** probes in one CLI command consume its 200 ms total budget
- **THEN** further uncached checks return unprobed without starting another probe, while a new daemon exec step receives its own 200 ms budget.

#### Scenario: Deep native dialog
- **WHEN** an AXDialog exists at depth 3 and all preceding reads succeed
- **THEN** the probe returns present.

##### Example: a side bar before the page

- **GIVEN** a window whose side bar comes before the page in the tree, with 35, 60 or 100 rows at level 5 and three nodes below each, and with 20 rows whose nodes below take 20 ms each to answer
- **WHEN** a sheet is open at the fifth level, in the tab or at the window
- **THEN** the probe returns present each time, also for a sheet at the fifth level when the side bar comes behind the page
- **AND** without a sheet it returns clear for 20 rows that answer at once, and unprobed for 35 rows, which are more than 128 nodes
- **AND** it returns unprobed also when the nodes that are left are all below the fifth level

#### Scenario: A window without a dialog

- **WHEN** a Safari window with a page and no dialog is probed, every read is answered in time, and what is looked at has at most 128 nodes and nothing below the eighth level
- **THEN** the probe returns clear, and nothing is printed

##### Example: the levels of a plain window

- **GIVEN** a window as Safari 27.4 has it: split group, tab group, two groups, scroll area, and in it at level 6 the page and a scroll bar
- **WHEN** the window is probed
- **THEN** the answer is clear, also when the page has an ARIA dialog; with a sheet at any level down to the eighth, outside of the page, it is present; and with something below the eighth level it is unprobed

##### Example: a tab that shows a PDF

- **GIVEN** a window in which that group stands at level 5, with the document in it down to level 9
- **WHEN** the window is probed
- **THEN** the answer is clear, also when an element of the document reports a dialog subrole; and with the same levels in a group without that subrole it is unprobed

##### Example: the text of a dialog

- **GIVEN** a sheet with a text at its fifth level and another text below that
- **WHEN** the window is probed
- **THEN** the message is the first text alone

##### Example: as many elements as are looked at

- **GIVEN** a window with 127, 128 or 129 nodes and no dialog
- **WHEN** the window is probed
- **THEN** the answer is clear for 127 and 128 nodes, and unprobed for 129

---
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

---
### Requirement: Debug match path
A present verdict from the entry probe SHALL carry the path to the matched node: one element per level from the window down, each the role followed by `/` and the subrole when there is one. The path SHALL contain roles only, never titles, values or page text, and SHALL NOT take part in dialog equality. With `SAFARI_BROWSER_DIALOG_PROBE_DEBUG=1` the debug line SHALL print `present at <path>`, elements joined by ` > `, escaped as one line.

#### Scenario: Naming a false positive
- **WHEN** debug is on and the probe matches a group with subrole `AXDialog` under the window's split group and tab group
- **THEN** the debug line ends with `→ present at AXWindow/AXStandardWindow > AXSplitGroup > AXTabGroup > AXGroup/AXDialog` and contains none of the dialog's text.

---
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

---
### Requirement: Possible dialog after a timeout without Accessibility
When a call into a targeted tab times out, the check made after the timeout finds no dialog it can name, and the probe could not inspect the window because Accessibility is not granted (that check answered `accessibilityDenied`, or answered unprobed after an earlier check in the same command or request answered `accessibilityDenied`), the command SHALL print one line on stderr, before any background-tab hint, saying that the target did not answer, that a page dialog may be blocking the tab, that one in another Safari window can do the same, that this cannot be confirmed without Accessibility, and what to do (look at the Safari window, or grant Accessibility / run `safari-browser setup`). The timeout error itself SHALL be unchanged. The line SHALL NOT be printed when the probe is switched off (`SAFARI_BROWSER_NO_DIALOG_PROBE=1`), when a working probe answered clear, or for a failure that is not a timeout.

#### Scenario: Alert after a form submit, no Accessibility
- **WHEN** Accessibility is not granted, a page `alert` holds the tab, and `js` against it times out
- **THEN** stderr carries the line that a page dialog may be blocking the tab, and the command still fails with the timeout error.

##### Example: a js call without Accessibility

- **GIVEN** a call into window id 71 that times out while Accessibility is not granted
- **WHEN** the command fails
- **THEN** stderr says once that window id 71 did not answer, that a page dialog may be blocking this tab, that one in another Safari window can do the same, that it cannot be confirmed without Accessibility, and names `safari-browser setup`
- **AND** the error is the timeout

#### Scenario: Probe works and sees nothing
- **WHEN** the probe answers clear and a JavaScript call times out
- **THEN** no possible-dialog line is printed.

---
### Requirement: Honest probe tests
The test harness SHALL reject unavailable timing dependencies and malformed timing values before arithmetic. It SHALL distinguish environment skips from CLI errors, assert the measured probe budget, and verify ownership before dismissing a fixture dialog. Unit tests SHALL cover failed reads, incomplete traversal, Unicode line folding, and debug values.

#### Scenario: Invalid timing command
- **WHEN** timing fails or returns a non-integer
- **THEN** the harness fails rather than reporting a zero-millisecond pass.

---
### Requirement: setup --check says which process it checked

macOS answers a permission check for the process it holds responsible, usually the app a run was started from. Two runs of one binary can therefore get two answers, and a single answer says little without the process it was given to (#402). `safari-browser setup --check` SHALL print, besides the path of the binary and the state of each permission:

- the signature of the running code: its team and identifier, or that it is ad hoc, and its code hash;
- the processes that started it, nearest first, each with its name and process id, as far as macOS tells. When the list ends before process 1, the output SHALL say so. When process 1 itself is what started it, the output SHALL say that a starter which has ended may be missing.

It SHALL NOT print the arguments of any process. A name SHALL be printed with its control characters escaped. No private interface of macOS SHALL be used: which of the listed processes macOS holds responsible is not claimed. The exit status SHALL NOT depend on this output.

#### Scenario: setup --check says which process it checked

- **WHEN** `safari-browser setup --check` runs
- **THEN** the output has the signature and the list of processes, and raises no dialog

##### Example: a run from a terminal

- **GIVEN** process 40 `safari-browser`, started by 30 `zsh`, started by 20 `Terminal`, started by 1 `launchd`
- **WHEN** the report is made for a signed and for an ad hoc build
- **THEN** it lists the four in that order with their ids, and has the team and identifier of the first build and the code hash of both

##### Example: a process that cannot be read

- **GIVEN** a process whose parent cannot be read
- **WHEN** the report is made
- **THEN** it lists what could be read and says that macOS does not tell the rest

##### Example: a starter that has ended

- **GIVEN** a process whose parent is process 1
- **WHEN** the report is made
- **THEN** it says that launchd takes over a process whose starter has ended; for a process that another one started it does not say so

---
### Requirement: A dialog in another window after a timeout

While a JavaScript dialog is open in one Safari window, `do JavaScript` in the pages of other windows can stay without an answer (seen with Safari 27.4: a `confirm` in one window and `js` in another window of the same profile). When a call that runs JavaScript in a targeted tab or reads its text times out, the navigation of `open` included, also when a daemon ran it and the client's wait for the daemon ended, and the check made after it found no dialog in the target's window and was not refused for lack of Accessibility, the command SHALL look once at all Safari windows, for at most 800 ms and outside the budget of the entry probes, and at most once per command. The single probe of `js` can be used up by then, so the dialog can be in the target's own window. A check that still holds the reader of the windows SHALL be waited for within that time. Each window SHALL have the same share of the time, the last one too, so that one that does not answer neither hides a dialog in another nor takes away what was seen. The windows that were not read whole in their share SHALL be looked at once more, with the time that is left shared between them: with twenty windows a share is less than 40 ms, and a window can need more. When a dialog is seen in any window, one line on stderr SHALL say that the target did not answer, name each such window by its id, say that a dialog keeps the page of its own window from answering and can keep the pages of all others from it, and name `safari-browser dialog list --window-id <id>`, with the target's own window when it is among them. When not every window could be read, the line SHALL say so, and that a dialog *may be* open in the windows that it names, because a page window whose own parts could not be read counts as one too. A dialog that two windows list SHALL count once, for the first of them, and the look SHALL count as one that could not read every window. It SHALL count as such, too, when two windows have one id, and when the id of the target's window is known and Accessibility does not list it (#553). A page window that reports itself as a dialog SHALL NOT be named when its toolbar or its tab bar was read in one of the two looks; a dialog inside it SHALL be named all the same. When none is seen and not every window could be read, the line SHALL say that instead, and name `safari-browser dialog list`. The line SHALL NOT contain any text of a dialog, because the window can be one of another profile. The error SHALL stay the timeout, of the script or of the daemon, and nothing SHALL be pressed. A whole `exec` script that a daemon runs as one request SHALL do the same when the wait for it ends. Its steps have no time limit of their own there, so the line says that the script did not answer, and without Accessibility it is the one about a possible dialog. When the check after a timeout of the daemon, or of the navigation of `open`, does find a dialog in the target's own window, it SHALL print the warning that the check at the start prints, with the text and the buttons of that dialog, and the error SHALL stay the timeout: the script may have run, or the navigation may have been sent. No line SHALL be printed when a complete look finds no dialog, when the probe is switched off (`SAFARI_BROWSER_NO_DIALOG_PROBE=1`), when the session is locked or not available, or for a failure that is not a timeout. Three things are not covered: a dialog of a tab in the background, which Safari does not show; the look of `open` at a tab that showed a PDF, after its navigation, which has a line of its own when it gets no answer; and `get source`, which reads what the server sent and runs JavaScript only to ask whether the page is drawn, with a limit of two seconds that is no error; the address that it reads first, for a regular expression, is no exception. The window of its own tab is checked after a timeout of that step, as after any other.

#### Scenario: A dialog in another window

- **WHEN** `js` runs in window 71, which has no dialog, while a `confirm` is open in window 202, and the call times out
- **THEN** the command fails with the timeout, and one line on stderr names window 202
- **AND** the text and the buttons of the dialog are not printed, and nothing is pressed

##### Example: what the line says

- **GIVEN** a call into window id 71 that times out, and a check after it that found no dialog in window 71 or could not be made

| All windows, looked at once | The line |
| --------------------------- | -------- |
| a dialog in window 202 | says `a dialog is open in window id 202` and names `dialog list --window-id 202` |
| dialogs in 202 and 303, a third window could not be read | says `a dialog may be open in window id 202 and window id 303`, and that not every window could be read |
| dialogs in 50 and in 71 itself | names both, and `dialog list --window-id 71` |
| no dialog seen, one window could not be read | says that not every window could be read |
| no dialog, every window read | none |
| the session is locked | none |
| a dialog in window 202, and window 71 is not in the list | says `a dialog may be open in window id 202`, and that not every window could be read |
| no dialog, and window 71 is not in the list | says that not every window could be read |

##### Example: a timeout of the daemon

- **GIVEN** the same call, run by a daemon whose answer does not come in time, and a dialog in window 202
- **WHEN** the command fails
- **THEN** the line names `window id 202`, and the error still says that the outcome of the request is not known
- **AND** when the check after the timeout finds a dialog in window 71, stderr has `BLOCKING DIALOG in window id 71` with its text instead of that line

##### Example: a whole script in the daemon

- **GIVEN** an `exec` script that a daemon runs as one request, and a dialog in window 202
- **WHEN** the wait for the daemon ends by its time limit
- **THEN** the line says that the script did not answer and names `window id 202`, and the error is the one of the daemon
- **AND** without Accessibility the line says that a page dialog may be blocking a tab, and when the connection was lost there is none

##### Example: the text of a page, and a navigation

- **GIVEN** `get text` and `open <url>` into window 71, with and without a daemon, and a dialog in window 202
- **WHEN** they time out
- **THEN** the line names `window id 202`
- **AND** when `open` finds the dialog in window 71 itself, named by its id or by a part of its address, its error is still the timeout

##### Example: a window that does not answer

- **GIVEN** a dialog in window 202, and window 303, whose reads take all the time they are given, listed before or behind it
- **WHEN** the windows are looked at
- **THEN** the line says `a dialog may be open in window id 202`
- **AND** when instead an earlier check still holds the reader for 100 ms, it says `a dialog is open in window id 202`

##### Example: many windows, and a slow one

- **GIVEN** twenty windows, a dialog in window 7 and one in window 202, whose parts take 0.2 s to read, which is more than its share of 36 ms when it is the first in the list
- **WHEN** the windows are looked at
- **THEN** both dialogs are seen, wherever window 202 is in the list
- **AND** when its parts take a minute, the line says `a dialog may be open in window id 7`, and that not every window could be read

##### Example: a slow window and one that does not answer

- **GIVEN** eighteen windows that answer, window 202 with a dialog, whose parts take 0.2 s to read, and window 303, which does not answer
- **WHEN** the windows are looked at
- **THEN** the dialog in window 202 is seen, whichever of the two comes first, and also when 303 is the last window

##### Example: a dialog that two windows list

- **GIVEN** windows 71 and 202, which both list the same dialog
- **WHEN** the windows are looked at
- **THEN** one dialog counts, in window 71, and not every window counts as read

##### Example: two windows with one id

- **GIVEN** two windows that both report the id 71, and no dialog
- **WHEN** the windows are looked at
- **THEN** not every window counts as read

##### Example: a page window that calls itself a dialog

- **GIVEN** window 202, which reports itself as a dialog and has a part that cannot be read, and a toolbar or a tab bar that is read in only one of the two looks, also when the part that cannot be read comes first and uses the time for judging the window
- **WHEN** the windows are looked at
- **THEN** window 202 is not named, and not every window counts as read
- **AND** when a sheet in it was read in one of the looks, it is named
- **AND** a window 303 beside it, which reports itself as a dialog and has neither a toolbar nor a tab bar, is named

##### Example: a reader that stays busy

- **GIVEN** an earlier check that holds the reader of the windows and does not end
- **WHEN** the windows are looked at
- **THEN** the look ends after the 800 ms, and not every window counts as read

##### Example: a window that stops answering

- **GIVEN** a dialog in window 202, beside a part of that window that cannot be read
- **WHEN** the window is looked at once more and gives no answer
- **THEN** the line says `a dialog may be open in window id 202`, and that not every window could be read

##### Example: when nothing is looked at

- **GIVEN** a call that fails with another error, a call that times out while Accessibility is not granted, one that times out with `SAFARI_BROWSER_NO_DIALOG_PROBE=1`, and `get source` with `--url-regex` that times out
- **WHEN** each fails
- **THEN** the windows are not looked at
