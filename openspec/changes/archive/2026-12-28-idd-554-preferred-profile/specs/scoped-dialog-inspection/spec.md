## MODIFIED Requirements

### Requirement: Stable scoped inspection
Dialog list and dismiss SHALL accept a positive `--window-id`, `--window` and `--profile`, and no option that names a tab. Before they ask Safari for anything they SHALL refuse a `--window-id` or `--window` that is not positive, the two together, and a `--profile` that is empty, blank or holds control characters. `--profile` alone SHALL select the windows of that profile, and with `--window N` the N-th of them. Without `--profile` the preferred profile counts, when there is one (capability `preferred-profile`, #554). The command SHALL look the windows up once and use their IDs from then on: each scan it makes, the one that the press is decided on included, SHALL be confined to these IDs. When no window is found for the options the command SHALL fail, SHALL NOT answer that there is no dialog, SHALL NOT name any other window, page or profile, and SHALL NOT advise an option that it does not have. When it has to ask Safari for the windows (`--window` or `--profile`), it SHALL report a locked or unavailable session first. Paired dismissal expectations SHALL select the window they name, which has to be in the scope of the options; conflicting IDs SHALL fail. The scanner SHALL completely enumerate bounded unique positive window IDs before traversing only the selected windows, and SHALL be incomplete when one of them is not among those it enumerated. Missing, duplicate, unreadable or changed target identity SHALL remain incomplete. It SHALL NOT fall back to another window or a positional index.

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
