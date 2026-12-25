## MODIFIED Requirements

### Requirement: A dialog in another window after a timeout

While a JavaScript dialog is open in one Safari window, `do JavaScript` in the pages of other windows can stay without an answer (seen with Safari 27.4: a `confirm` in one window and `js` in another window of the same profile). When a call that runs JavaScript in a targeted tab or reads its text times out, also when a daemon ran it and the client's wait for the daemon ended, and the check made after it found no dialog in the target's window and was not refused for lack of Accessibility, the command SHALL look once at all Safari windows, for at most 800 ms and outside the budget of the entry probes, and at most once per command. The single probe of `js` can be used up by then, so the dialog can be in the target's own window. A check that still holds the reader of the windows SHALL be waited for within that time. Each window SHALL have its share of the time, so that one that does not answer neither hides a dialog in another nor takes away what was seen. When a dialog is seen in any window, one line on stderr SHALL say that the target did not answer, name each such window by its id, say that a dialog keeps the page of its own window from answering and can keep the pages of all others from it, and name `safari-browser dialog list --window-id <id>`, with the target's own window when it is among them. When not every window could be read, the line SHALL say that a dialog *may be* open there, because a page window whose own parts could not be read counts as one too. When none is seen and not every window could be read, the line SHALL say that instead, and name `safari-browser dialog list`. The line SHALL NOT contain any text of a dialog, because the window can be one of another profile. The error SHALL stay the timeout, of the script or of the daemon, and nothing SHALL be pressed. No line SHALL be printed when a complete look finds no dialog, when the probe is switched off (`SAFARI_BROWSER_NO_DIALOG_PROBE=1`), when the session is locked or not available, or for a failure that is not a timeout. Two things are not covered: a dialog of a tab in the background, which Safari does not show, and a whole `exec` script that a daemon runs as one request, whose steps have no time limit of their own there.

#### Scenario: A dialog in another window

- **WHEN** `js` runs in window 71, which has no dialog, while a `confirm` is open in window 202, and the call times out
- **THEN** the command fails with the timeout, and one line on stderr names window 202
- **AND** the text and the buttons of the dialog are not printed, and nothing is pressed

##### Example: what the line says

- **GIVEN** a call into window id 71 that times out, with no dialog in window 71

| All windows, looked at once | The line |
| --------------------------- | -------- |
| a dialog in window 202 | says `a dialog is open in window id 202` and names `dialog list --window-id 202` |
| dialogs in 202 and 303, a third window could not be read | says `a dialog may be open in window id 202 and window id 303` |
| dialogs in 50 and in 71 itself | names both, and `dialog list --window-id 71` |
| no dialog seen, one window could not be read | says that not every window could be read |
| no dialog, every window read | none |
| the session is locked | none |

##### Example: a timeout of the daemon

- **GIVEN** the same call, run by a daemon whose answer does not come in time, and a dialog in window 202
- **WHEN** the command fails
- **THEN** the line names `window id 202`, and the error still says that the outcome of the request is not known
- **AND** there is no such line when the check after the timeout finds a dialog in window 71

##### Example: a window that does not answer

- **GIVEN** a dialog in window 202, and window 303, whose reads take all the time they are given, listed before or behind it
- **WHEN** the windows are looked at
- **THEN** the line says `a dialog may be open in window id 202`
- **AND** when instead an earlier check still holds the reader for 100 ms, it says `a dialog is open in window id 202`

##### Example: when nothing is looked at

- **GIVEN** a call that fails with another error, a call that times out while Accessibility is not granted, and one that times out with `SAFARI_BROWSER_NO_DIALOG_PROBE=1`
- **WHEN** each fails
- **THEN** the windows are not looked at
