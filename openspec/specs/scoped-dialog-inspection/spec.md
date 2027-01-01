# scoped-dialog-inspection Specification

## Purpose

Allow explicit native dialog inspection and dismissal within one Safari window, or the windows of one profile, by their stable ids, without traversing unrelated windows. Preserve complete evidence and named-button safeguards within that scope.

## Requirements

### Requirement: Stable scoped inspection
Dialog list and dismiss SHALL accept a positive `--window-id`, `--window` and `--profile`, and no option that names a tab. Before they ask Safari for anything they SHALL refuse a `--window-id` or `--window` that is not positive, the two together, and a `--profile` that is empty, blank or holds control characters. `--profile` alone SHALL select the windows of that profile, and with `--window N` the N-th of them. Without `--profile` the preferred profile counts, when there is one (capability `preferred-profile`, #554). The command SHALL look the windows up once and use their IDs from then on: each scan it makes, the one that the press is decided on included, SHALL be confined to these IDs. One look at all windows is the only exception: it comes after the windows of the scope could not be read, and only ids of windows are taken from it ("A dialog that is a window of its own"). When no window is found for the options the command SHALL fail, SHALL NOT answer that there is no dialog, SHALL NOT name any other window, page or profile, and SHALL NOT advise an option that it does not have. When it has to ask Safari for the windows (`--window` or `--profile`), it SHALL report a locked or unavailable session first. Paired dismissal expectations SHALL select the window they name, which has to be in the scope of the options; conflicting IDs SHALL fail. The scanner SHALL completely enumerate bounded unique positive window IDs before traversing only the selected windows, and SHALL be incomplete when one of them is not among those it enumerated. Missing, duplicate, unreadable or changed target identity SHALL remain incomplete. It SHALL NOT fall back to another window or a positional index.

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
- **THEN** each scan of the command that a dialog is printed from, or a press is decided on, is confined to window 42

##### Example: list with and without the option

- **GIVEN** those two windows
- **WHEN** `dialog list --window-id 42` runs, and then `dialog list`
- **THEN** the first prints the dialog and the second fails as incomplete

##### Example: the read before the press

- **GIVEN** those two windows
- **WHEN** `dialog dismiss --window-id 42 --button Continue` runs, or the same with `--expect-window-id 42 --expect-message "Source Body"` in place of `--window-id`
- **THEN** the read that the press is decided on is confined to window 42

#### Scenario: Options that name no window
- **WHEN** a command is given an option of the scope that cannot name a window
- **THEN** it fails before it asks Safari for anything, and says which option it is

##### Example: what is refused

| Options | The error says |
| ------- | -------------- |
| `--window 0`, `--window=-1` | `--window must be a positive number` |
| `--window-id 0` | `--window-id must be a positive` … |
| `--window 1 --window-id 42` | that the two exclude each other |
| `--profile ""`, `--profile " "`, a name with a control character (U+001B, U+007F or U+009B, for example) | `--profile needs the name of a profile` … |
| `--url a` | that there is no such option |

#### Scenario: A profile or a numbered window
- **WHEN** a command is given `--profile` or `--window`
- **THEN** it looks only at the windows that these select, and fails when they select none

##### Example: what each option looks at

- **GIVEN** window 99 (Home) in front, which cannot be read, then window 42 (Work) with a confirm that has "Cancel" and "Continue", and window 43 (Work)
- **WHEN** `dialog list` and `dialog dismiss --button Continue` run with `--profile Work`, `--window 2`, `--window 1 --profile Work` or `--window-id 42 --profile Work`
- **THEN** the first prints the dialog and suggests `dialog dismiss --window-id 42`, and the second presses "Continue"
- **AND** without an option, with `--window 1` or with `--profile Home`, both are incomplete and nothing is pressed

##### Example: nothing to look at

- **GIVEN** those windows
- **WHEN** a command is given `--profile Play`, `--window 9`, `--window 3 --profile Work` or `--window-id 99 --profile Work`
- **THEN** it fails and says that this window, or a window of this profile, is not there, and names neither Home, a page, `--url` nor `--tab-in-window`
- **AND** `--profile "Work "`, with a space, fails too, and the error has that name with its space
- **AND** when a third window of Work has no ID, or is not among the enumerated ones, `--profile Work` is incomplete, and so is `--window 3 --profile Work` when it has none; nothing is pressed

##### Example: none and several in a profile

- **GIVEN** no dialog in the windows of Work, or one in each of the two
- **WHEN** a command is given `--profile Work`
- **THEN** without a dialog `dialog list` prints the line `the windows of profile "Work"` and "no blocking dialog found", and `dialog dismiss` fails with "no blocking dialog found in the windows of profile "Work""
- **AND** with two, both fail with an error that counts two dialogs in these windows and gives their text

##### Example: a locked screen

- **GIVEN** a locked session, or one that is not at the console because another user is in front
- **WHEN** a command is given `--profile Play`, `--window 9`, `--window 9 --profile Work` or `--window-id 42`
- **THEN** it says that the session is locked, or not available, and nothing is pressed

##### Example: the expected window is outside

- **GIVEN** those windows
- **WHEN** `dialog dismiss --button Continue --expect-window-id 42 --expect-message "Source Body"` runs with `--profile Work`, and with `--profile Home` or `--window 1`
- **THEN** the first presses "Continue", also when window 43 has a dialog too, and the others press nothing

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

---
### Requirement: A dialog that is a window of its own

While a page asks whether to leave it (`beforeunload`), Safari shows the question as a window of its own, and the window of the page cannot be read (#600). When `dialog list` or `dialog dismiss` could not read the windows of its scope, it SHALL look at all windows once more, for this only, and SHALL name on standard error, before the error, each window that is a dialog itself, was read whole and has a button, except those of the scope. This SHALL hold for each read of the command: the first one, the one that the press is decided on, and the one after the press. It SHALL name them by their ids and SHALL NOT show their text: such a dialog can be about a page of another profile. It SHALL say that the window it belongs to is not known, and SHALL press nothing more. A window that was not read whole SHALL NOT be named: a page window can look like a dialog then.

The line SHALL give the command that reads the dialog, and SHALL say that it takes no `--profile`. Safari does not list this window among those of a profile, so when a preferred profile applies, the command SHALL be given without it: `SAFARI_BROWSER_PROFILE= safari-browser dialog list --window-id <id>`. The warning about a script that did not answer SHALL give the same command when the first window that it names is such a dialog. When `dialog list` runs with the preferred profile switched off in this way, each command that it suggests SHALL begin in the same way.

#### Scenario: The question stands in a window of its own

- **WHEN** window 99 cannot be read, and window 77 is a dialog with the text `Leave this page?` and the buttons `Stay` and `Leave`

##### Example: both commands point at it

- **GIVEN** the scope is window 99, or the windows 99 and 88 of a profile, and of 88 only a part can be read
- **WHEN** `dialog list` runs, or `dialog dismiss --window-id 99 --button Leave`
- **THEN** standard error names window 77 and the command that reads it, and neither window 88 nor the text of the question
- **AND** nothing is pressed, and the command fails because its scope could not be read

##### Example: a script that did not answer

- **GIVEN** a script in window 99 did not answer in time
- **WHEN** the preferred profile is `Work`, or there is none
- **THEN** the warning ends with `SAFARI_BROWSER_PROFILE= safari-browser dialog list --window-id 77` for the first, and with `safari-browser dialog list --window-id 77` for the second

##### Example: it is answered

- **GIVEN** `dialog dismiss --window-id 77 --button Leave` pressed the button
- **WHEN** all windows can be read afterwards and 77 is not among them, or not all of them can be read
- **THEN** it says that the window of the dialog is gone in the first case, and that it could not check again in the second
- **AND** in the first case, when another window has a dialog then, it names that window by its id

##### Example: it opens before the press

- **GIVEN** `dialog dismiss --window-id 42 --button Continue` found a confirm in window 42
- **WHEN** the read for the press cannot read window 42, and window 77 is such a dialog
- **THEN** nothing is pressed, and standard error names window 77

##### Example: the next command

- **GIVEN** `SAFARI_BROWSER_PROFILE= safari-browser dialog list --window-id 77` runs
- **WHEN** it prints the question
- **THEN** the command that it suggests begins with `SAFARI_BROWSER_PROFILE= safari-browser dialog dismiss --window-id 77`
