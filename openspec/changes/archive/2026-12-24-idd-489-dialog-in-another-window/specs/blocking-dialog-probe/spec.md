## ADDED Requirements

### Requirement: A dialog in another window after a timeout

While a JavaScript dialog is open in one Safari window, `do JavaScript` in the pages of other windows can stay without an answer (seen with Safari 27.4: a `confirm` in one window and `js` in another window of the same profile). When a call into a targeted tab times out, and the check made after it found no dialog in the target's window and was not refused for lack of Accessibility, the command SHALL look once at all Safari windows, for at most 800 ms and outside the budget of the entry probes, and at most once per command. When a dialog is seen in any window, one line on stderr SHALL say that the target did not answer, name each such window by its id, say that a dialog in one window can keep the pages of the others from answering, and name `safari-browser dialog list --window-id <id>`. When none is seen and not every window could be read, the line SHALL say that instead, and name `safari-browser dialog list`. The line SHALL NOT contain any text of a dialog, because the window can be one of another profile. The error SHALL stay the timeout, and nothing SHALL be pressed. No line SHALL be printed when a complete look finds no dialog, when the probe is switched off (`SAFARI_BROWSER_NO_DIALOG_PROBE=1`), when the session is locked or not available, or for a failure that is not a timeout. A dialog of a tab in the background, which Safari does not show, is not found this way.

#### Scenario: A dialog in another window

- **WHEN** `js` runs in window 71, which has no dialog, while a `confirm` is open in window 202, and the call times out
- **THEN** the command fails with the timeout, and one line on stderr names window 202
- **AND** the text and the buttons of the dialog are not printed, and nothing is pressed

##### Example: what the line says

- **GIVEN** a call into window id 71 that times out, with no dialog in window 71

| All windows, looked at once | The line |
| --------------------------- | -------- |
| a dialog in window 202 | names `window id 202` and `dialog list --window-id 202` |
| dialogs in 202 and 303, a third window could not be read | names `window id 202 and window id 303` |
| no dialog seen, one window could not be read | says that not every window could be read |
| no dialog, every window read | none |
| the session is locked | none |

##### Example: when nothing is looked at

- **GIVEN** a call that fails with another error, a call that times out while Accessibility is not granted, and one that times out with `SAFARI_BROWSER_NO_DIALOG_PROBE=1`
- **WHEN** each fails
- **THEN** the windows are not looked at

## MODIFIED Requirements

### Requirement: Expiring keyed verdicts
Gate state and refusal SHALL require an explicit target key and a fresh monotonic timestamp. A verdict SHALL expire after its TTL. Clear SHALL be distinct from Optional.none. Unscoped failure attribution MUST NOT use another window's dialog. The line of Requirement: A dialog in another window after a timeout names such a window as a possible cause; it refuses nothing and replaces no error.

#### Scenario: Switching targets and expiration
- **WHEN** A has a present verdict, B is checked, and A subsequently expires
- **THEN** B is never refused using A's verdict and expired A no longer authorizes refusal.

No executable check: the sentence added here only points at the other requirement, which has its own tests.

### Requirement: Possible dialog after a timeout without Accessibility
When a call into a targeted tab times out, the check made after the timeout finds no dialog it can name, and the probe could not inspect the window because Accessibility is not granted (that check answered `accessibilityDenied`, or answered unprobed after an earlier check in the same command or request answered `accessibilityDenied`), the command SHALL print one line on stderr, before any background-tab hint, saying that the target did not answer, that a page dialog may be blocking the tab, that one in another Safari window can do the same, that this cannot be confirmed without Accessibility, and what to do (look at the Safari window, or grant Accessibility / run `safari-browser setup`). The timeout error itself SHALL be unchanged. The line SHALL NOT be printed when the probe is switched off (`SAFARI_BROWSER_NO_DIALOG_PROBE=1`), when a working probe answered clear, or for a failure that is not a timeout.

#### Scenario: Alert after a form submit, no Accessibility
- **WHEN** Accessibility is not granted, a page `alert` holds the tab, and `js` against it times out
- **THEN** stderr carries the line that a page dialog may be blocking the tab, and the command still fails with the timeout error.

#### Scenario: Probe works and sees nothing
- **WHEN** the probe answers clear and a JavaScript call times out
- **THEN** no possible-dialog line is printed.
