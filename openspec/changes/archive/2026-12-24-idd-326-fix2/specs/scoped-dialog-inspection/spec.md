## MODIFIED Requirements

### Requirement: Scoped reporting and handoff
Listing and post-press reporting SHALL identify an explicitly selected scope. Incomplete and no-candidate diagnostics SHALL explain the native AX visibility boundary and human handoff when a visible dialog remains. They SHALL NOT recommend repeated identical inspection or replaying the page action as recovery. Without a scope, listing and dismissal SHALL print no window id and SHALL NOT suggest a scoped dismissal, which would drop the check that no other window has a dialog. An error about several dialogs SHALL name the scope, when there is one, and SHALL then not suggest closing another window. The two warnings that a window has a dialog, or could not be inspected, SHALL give the listing command with the window's id when it is known. An error or a report after a press that several dialogs are there, or that none was found, SHALL name the scope when there is one. Other messages that say to run `dialog list` SHALL say to give the same `--window-id`, if one was given. A dialog that was found in one window and is in another one when it is read for the press SHALL be reported as such.

#### Scenario: Visible but unexposed card
- **WHEN** Safari displays a card that the supported native AX traversal cannot identify
- **THEN** the command reports its inspection limitation and directs manual handling rather than guessing a button

##### Example: the message of an incomplete inspection

- **GIVEN** an inspection that is incomplete
- **WHEN** its error is printed
- **THEN** it names `--window-id` and handling the dialog manually, and does not say to run `dialog list` again

#### Scenario: No scope was given
- **WHEN** `dialog list` or `dialog dismiss` runs without `--window-id` and `--expect-window-id`, and one window has a dialog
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

#### Scenario: A warning about a known window
- **WHEN** a command warns that a window has a dialog, or that a window could not be inspected
- **THEN** the warning ends with the listing command for that window

##### Example: what it says to run

| Window | Ends with |
| ------ | --------- |
| id 42 | `safari-browser dialog list --window-id 42` |
| the front window, id unknown | `safari-browser dialog list` |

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
| an incomplete answer | none | "pressed; could not re-check the inspection scope. Inspect Safari manually; do not repeat the press." |

Without a dialog, and after an incomplete answer, standard error says that Safari does not expose every dialog.

#### Scenario: Nothing is found
- **WHEN** a complete scan finds no dialog
- **THEN** the answer names the scope when there is one, and says that Safari does not expose every dialog

##### Example: list and dismiss

| Command | Says |
| ------- | ---- |
| `dialog list` | "no blocking dialog found", and the note on standard error |
| `dialog list --window-id 42` | the scope and "no blocking dialog found", and the note on standard error |
| `dialog dismiss --button OK` | fails with "no blocking dialog found." and the note |
| `dialog dismiss --button OK --window-id 42` | fails with "no blocking dialog found in Safari window id 42." and the note |
