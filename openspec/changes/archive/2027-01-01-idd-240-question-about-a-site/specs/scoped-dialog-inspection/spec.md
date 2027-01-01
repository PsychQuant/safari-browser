## MODIFIED Requirements

### Requirement: Scoped reporting and handoff
Listing and post-press reporting SHALL identify an explicitly selected scope. When a scope was selected and one dialog is still there after a press, the report SHALL name the window that has it, because the scope can be several windows; when there are several, it names the scope. Incomplete and no-candidate diagnostics SHALL explain the native AX visibility boundary and human handoff when a visible dialog remains. They SHALL NOT recommend repeated identical inspection or replaying the page action as recovery. Without a scope, a complete listing and a dismissal SHALL print no window id, and neither command SHALL suggest a scoped dismissal in any case, which would drop the check that no other window has a dialog. What an incomplete inspection saw, and its error, name windows (`global-dialog-inspection`): the next step is to look at one of them. An error about several dialogs SHALL name the scope and give the text of each, when there is a scope, and SHALL then not suggest closing another window; without one it SHALL give no text, which can come from the windows of any profile, and name the options that select a scope. The two warnings that a window has a dialog, or could not be inspected, SHALL give the listing command with the window's id when it is known. An error or a report after a press that several dialogs are there, or that none was found, SHALL name the scope when there is one. Other messages of the two commands that say to run `dialog list` SHALL say to give the same `--window-id`, `--window` or `--profile`, if one was given. The hint about a background tab, and the refusal to navigate a page under a dialog, SHALL give the listing command with the window's id when it is known. When the dialog that is read for the press is in another window than the one that was read before, the error SHALL say so, and SHALL NOT say that it is the same one. When there is no dialog any more in the read for the press, the error SHALL say that, name the scope when there is one, explain the limit and the handoff as every no-candidate diagnostic does, and SHALL NOT say that the dialog changed (#547).

#### Scenario: Visible but unexposed card
- **WHEN** Safari displays a card that the supported native AX traversal cannot identify
- **THEN** the command reports its inspection limitation and directs manual handling rather than guessing a button

##### Example: the message of an incomplete inspection

- **GIVEN** an inspection that is incomplete
- **WHEN** its error is printed
- **THEN** it names `--window-id` and handling the dialog manually, says to give the same `--profile` in both commands it names if one was given, and does not say to run `dialog list` again

#### Scenario: No scope was given
- **WHEN** `dialog list` or `dialog dismiss` runs without `--window-id`, `--window`, `--profile` and `--expect-window-id`, and one window has a dialog
- **THEN** its output names no window, and the command it suggests has no `--window-id`

##### Example: list and dismiss of all windows

- **GIVEN** window 42 with a confirm that says "Source Body" and has "Cancel" and "Continue"
- **WHEN** `dialog list` runs, and then `dialog dismiss --button Continue`
- **THEN** the listing is the message, the buttons and `safari-browser dialog dismiss --button "<title>"`, and neither command prints a window id

#### Scenario: Two dialogs in the scope
- **WHEN** a scan finds more than one dialog
- **THEN** the error says in which window it looked when a window was given

##### Example: what the error says

| Scope | Names the window | Suggests closing the extra window |
| ----- | ---------------- | --------------------------------- |
| window 42 | yes | no |
| none | no | yes |

##### Example: no text without a scope

- **GIVEN** a confirm that says "Source Body" in window 42, and a sheet in window 99
- **WHEN** `dialog list` or `dialog dismiss --button Continue` runs without a scope
- **THEN** the error counts two dialogs, names `--profile`, and does not contain "Source Body"

##### Example: a second one before the press

- **GIVEN** one dialog in the windows of Work, "Source Body", when they are read, and a second one, "Second question", when they are read again for the press
- **WHEN** `dialog dismiss --button Continue` runs, with `--profile Work` and without a scope
- **THEN** nothing is pressed, and the error counts two dialogs
- **AND** with the profile it names the windows of Work and gives both texts, and without a scope it gives none

#### Scenario: A warning about a known window
- **WHEN** a command warns that a window has a dialog, or that a window could not be inspected
- **THEN** the warning ends with the listing command for that window

##### Example: what it says to run

| Window | Ends with |
| ------ | --------- |
| id 42 | `safari-browser dialog list --window-id 42` |
| the front window, id unknown | `safari-browser dialog list` |

#### Scenario: The dialog is gone before the press
- **WHEN** `dialog dismiss` found a dialog, and the read for the press finds none
- **THEN** nothing is pressed, and the error says that no dialog was found any more

##### Example: a dialog that is gone

| Scope | The error says |
| ----- | -------------- |
| profile Work | `no blocking dialog was found any more in the windows of profile "Work" — nothing was clicked` |
| window 42 | `no blocking dialog was found any more in Safari window id 42 — nothing was clicked` |
| none | `no blocking dialog was found any more — nothing was clicked` |

Each of them says after it that only dialogs that Safari exposes can be found and that a visible one is handled by hand, and none says to run `dialog list`.

#### Scenario: After the press
- **WHEN** a button was pressed and the scope is read again
- **THEN** the report says what is there now, and names the scope when there is one

##### Example: what is said

| Found after the press | Scope | Standard output ends with |
| --------------------- | ----- | ------------------------- |
| two dialogs | none | "pressed; more than one dialog is now present — run `dialog list`" |
| two dialogs | window 42 | "pressed; more than one dialog is now present in Safari window id 42; inspect Safari before another action" |
| none | none | "pressed; no dialog remains" |
| none | window 42 | the scope, and "pressed; no dialog remains" |
| two dialogs | profile Work | "pressed; more than one dialog is now present in the windows of profile "Work"; inspect Safari before another action" |
| none | profile Work | "inspection scope: the windows of profile "Work"", and "pressed; no dialog remains" |
| an incomplete answer | none | "pressed; could not re-check the inspection scope. Inspect Safari manually; do not repeat the press." |
| an incomplete answer | window 42, or profile Work | the scope, and the same line |
| window 42 is no more in the list of all windows, which could be read whole | window 42 | the scope, and "pressed; the window of the dialog is gone" |
| a locked or missing session, or no Accessibility any more | profile Work | the scope, and "pressed; could not re-check" with the reason |

Without a dialog, and after an incomplete answer, standard error says that Safari does not expose every dialog, and that one of a tab that is not the current tab of its window is not seen either.

##### Example: a dialog that fades out

Safari keeps a dialog in its tree for about 0.4 s after the press (macOS 27.4, #240). While the dialog that was pressed is still seen, or the answer is incomplete, the command looks again, up to ten times and for about a second, and the look that is under way then is finished. It goes by the element and not by its words.

| The looks after the press | Said |
| ------------------------- | ---- |
| the same dialog twice, then none | "pressed; no dialog remains" |
| incomplete, the same dialog, incomplete, then none | "pressed; no dialog remains" |
| the same dialog and the next one beside it, then the next one alone | "pressed; a dialog is still present", with the text of the next one |
| the same dialog, then another one with the same words | "pressed; a dialog is still present", at once |
| the same dialog each time | "pressed; a dialog is still present", after the last look |
| incomplete each time | "pressed; could not re-check the inspection scope", after the last look |

##### Example: another window of the profile

- **GIVEN** windows 42 and 43 of the profile Work, a confirm in 42, and a sheet with the text `Second question` that is in 43 after the press
- **WHEN** `dialog dismiss --button Continue --profile Work` runs
- **THEN** standard output begins with `Safari window id 42` and ends with `pressed; a dialog is still present in Safari window id 43: "Second question"`
- **AND** when the same confirm is in window 43 and no more in 42 before the press, nothing is pressed, and the error says that the dialog that is open now is in another window

#### Scenario: Nothing is found
- **WHEN** a complete scan finds no dialog
- **THEN** the answer names the scope when there is one, and says that Safari does not expose every dialog, nor one of a tab that is not the current tab of its window

##### Example: list and dismiss

| Command | Says |
| ------- | ---- |
| `dialog list` | "no blocking dialog found", and the note on standard error |
| `dialog list --window-id 42` | the scope and "no blocking dialog found", and the note on standard error |
| `dialog dismiss --button OK` | fails with "no blocking dialog found." and the note |
| `dialog dismiss --button OK --window-id 42` | fails with "no blocking dialog found in Safari window id 42." and the note |
