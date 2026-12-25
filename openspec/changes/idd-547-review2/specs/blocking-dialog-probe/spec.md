## MODIFIED Requirements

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
