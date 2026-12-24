# scoped-dialog-inspection Specification

## Purpose

Allow explicit native dialog inspection and dismissal within one stable Safari window without traversing unrelated windows. Preserve complete evidence and named-button safeguards within that scope.

## Requirements

### Requirement: Stable scoped inspection
Dialog list and dismiss SHALL accept a positive `--window-id`. Paired dismissal expectations SHALL select the same scope; conflicting IDs SHALL fail validation. The scanner SHALL completely enumerate bounded unique positive window IDs before traversing only the selected window. Missing, duplicate, unreadable or changed target identity SHALL remain incomplete. It SHALL NOT fall back to another window or a positional index.

#### Scenario: Unrelated window traversal fails
- **WHEN** window 42 has a complete native confirm and window 99 has unreadable descendants or an unrelated AXDialog
- **THEN** inspection scoped to 42 returns its dialog without reading window 99 descendants
- **AND** an unscoped incomplete or ambiguous scan still refuses dismissal

##### Example: the other window cannot be read

- **GIVEN** window 42 with a confirm that has "Cancel" and "Continue", and window 99 whose tree cannot be read
- **WHEN** the scan is confined to window 42
- **THEN** it is complete and has that one confirm, and a scan of all windows is incomplete

#### Scenario: Target identity cannot be established
- **WHEN** enumeration is truncated, an ID cannot be read, IDs are duplicated, or target 42 disappears or changes identity
- **THEN** no decision or press is authorized

##### Example: identities that are refused

| Windows | `--window-id` | Result |
| ------- | ------------- | ------ |
| 42 and 99 | 777 | incomplete |
| 42 and 42 | 42 | incomplete |
| 42 and one without an id | 42 | incomplete |
| 42, and 99 when it is asked again | 42 | incomplete |

#### Scenario: The command confines the scan
- **WHEN** window 42 has a complete native confirm, window 99 cannot be read, and a command is given window 42
- **THEN** each scan that the command makes is confined to window 42

##### Example: list with and without the option

- **GIVEN** those two windows
- **WHEN** `dialog list --window-id 42` runs, and then `dialog list`
- **THEN** the first prints the dialog and the second fails as incomplete

##### Example: the read before the press

- **GIVEN** those two windows
- **WHEN** `dialog dismiss --window-id 42 --button Continue` runs, or the same with `--expect-window-id 42 --expect-message "Source Body"` in place of `--window-id`
- **THEN** the read that the press is decided on is confined to window 42

---
### Requirement: Complete target evidence
Scoped inspection SHALL preserve native-dialog classification, WebArea exclusion, traversal limits, multiple-candidate refusal, and complete message/button details. Exhausted time or node budgets SHALL NOT authorize pressing an already discovered candidate.

#### Scenario: Target remains incomplete
- **WHEN** window 42 has one known dialog but another branch cannot be read
- **THEN** dismiss refuses without invoking a decision or AXPress

#### Scenario: Multiple dialogs in the target
- **WHEN** two native candidates exist in window 42, including nested candidates
- **THEN** scoped dismissal refuses as ambiguous

##### Example: a sheet next to a dialog

- **GIVEN** window 42 with a confirm that says "Source Body", and a sheet without text
- **WHEN** the scan is confined to window 42
- **THEN** it reports both, and nothing is pressed

---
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
