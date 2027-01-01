## MODIFIED Requirements

### Requirement: Several windows need a target

When Safari has two or more windows with tabs, a command that works on the page or the window in front and names no target SHALL do nothing and fail (#287). Which window is in front changes with every click of the person, also between two commands, and the windows can belong to different people. It holds for commands that only read as well, and also when all windows are of one profile. It is a change that breaks scripts which relied on the window in front.

A target is any of the target flags, `--profile` and `--window 1` among them, or a preferred profile (capability `preferred-profile`). With one window nothing changes for a command without a target but that it fails when Safari does not answer the question below. A window without a tab, such as that of Safari's settings, is not counted; when it is in front, `tabs`, `tab <n>` and `tab new` work on the one with tabs. What this specification and others say of a command without a target is about one window.

These commands are not refused, a closed list:

- `documents`, `dialog list` and `dialog dismiss`, which are about every window until one is named;
- `is dialog`, which names in its answer the window it is about, and asks Accessibility only: the question about the windows goes to Safari, which may not answer while a dialog is open;
- `open --new-window --allow-unscoped-window`, which says that any profile will do;
- `save-pdf` and `pdf-cache get`, which refuse a missing selection themselves;
- `wait <ms>` for a time alone, and the commands that ask Safari for no page: `bookmarks`, `cloud-tabs`, `config`, `daemon`, `downloads`, `history`, `mcp`, `pdf-cache list`, `script list`, `script save`, `script show`, `self-update`, `settings show`, `setup` and the help;
- `exec` and `script run`: each step is refused or not for itself, with the target flags that it gets from the run.

`open <url>` is refused also when a tab with this very address is open, because that tab can be another person's. `open --new-window` is refused because Safari picks the profile of the new window, which can be another person's too.

The ids of the windows SHALL be asked for once, before anything else is sent to Safari, with one short question, and the windows are read only when there are several, that of the settings among them. With one window it is asked no more, so one that opens after the question is not seen: whoever cannot accept that names the window. When there were several, the second reading SHALL NOT take the refusal back because a window closed in between, also when another opened in its place: the one that is left may not be the one that was in front. It takes it back only when all windows are still there, by their ids, and at most one has a tab; a window that has no id the second time counts as gone. When Safari does not answer either question, or not with the id of each window, the command SHALL fail with that error. The error of a refusal SHALL list each window, at most twelve, with `--window-id` and its id, whether it is in front, its profile as `documents` reads it (which is the beginning of a title in the rare case that a title with a separator changes in each of three readings) and how many tabs it has. A window without an id gets no flag, because its position is that of another window after the next click. It SHALL name only ways that the command takes: `--url` not for `tabs`, `tab <n>`, `tab new` and `open <url>`, but for `tab focus` and `open --replace-tab`; for `open <url>` `--new-tab` with the flag of a window, because the flag alone puts the page in the place of another; for `open --new-window` `--new-tab` in its place, `--profile` with `--allow-hid`, and `--allow-unscoped-window`. It SHALL NOT hold a title or an address: a program that is to stay in one profile would get those of the others.

#### Scenario: Several windows need a target

- **WHEN** a command names no target
- **THEN** it runs when Safari has one window with tabs, and does nothing and fails when it has several

##### Example: each command without a target

- **GIVEN** three windows
- **WHEN** one of the commands runs that work on the page or the window in front, such as `click "#a"`, `get url`, `screenshot a.png`, `tabs`, `tab new`, `open <url>`, or this with `--new-tab`, `--replace-tab` or `--new-window`
- **THEN** it fails, and Safari was asked only which windows there are

##### Example: a target, or one window

| Windows | Command | Runs |
|---|---|---|
| three | `click "#a"` | no |
| three | `click "#a"` with `--window 1`, `--window-id 5822`, `--url work.example/b1`, `--profile Work` or `--document 1` | yes, and the short question about the windows is not asked |
| three | `click "#a"` with the preferred profile `Work` | yes, in the first window of `Work` |
| one in front, and the one of the settings | `click "#a"` | yes |
| the one of the settings in front, and window 4711 with tabs | `tabs`, `tab 1`, `tab new` | yes, in window 4711 |
| two of `Home` | `get url` | no |
| three | `open <url> --new-window --allow-unscoped-window`, `documents` | yes |

##### Example: the list of windows in the error

- **WHEN** `get url` is refused with a window of `Home` in front, with three tabs, and one of `Work` with one tab
- **THEN** the error has the lines `--window-id 4711  (in front, profile "Home", 3 tabs)` and `--window-id 6933  (profile "Work", 1 tab)`
- **AND** no title and no address of a page

##### Example: what the error advises

| Command | Advised | Not advised |
|---|---|---|
| `tabs`, `tab 2` | the flag of a window, `--profile` | `--url` |
| `open <url>`, `open <url> --new-tab` | `--new-tab` with the flag of a window, `--profile` | the flag alone |
| `open <url> --new-window` | `--new-tab` in its place, `--allow-hid`, `--allow-unscoped-window` | |
| `get url`, `open <url> --replace-tab` | the flag of a window, `--url`, `--profile` | |

##### Example: Safari does not answer

- **WHEN** one of the two questions about the windows ends with a timeout
- **THEN** the command fails with that error and nothing else is sent

##### Example: the steps of a script

- **WHEN** a script without a target has the steps `click "#a"` with `onError: continue`, `click "#a" --window-id 4711`, a window of `Home`, and `documents`
- **THEN** the first has the error `windowNotNamed`, and the others run
- **AND** with `exec --profile Home` all three run
- **AND** step by step, where each step has a process of its own, the first has the code that every failure of such a process has, `appleScriptFailed`, with the text of the refusal

##### Example: the number of windows changes

- **WHEN** Safari names two windows, and one of them closes before `close` reads them, also when that of the settings opens then
- **THEN** `close` fails, says that Safari did not account for all windows, and closes nothing
- **AND** it fails as well when the answer is not a list of ids

##### Example: open under a preferred profile

- **GIVEN** the preferred profile `Work`, and `https://home.example/1` open in a window of `Home` only
- **WHEN** `open https://home.example/1` runs, also with `--foreground` or `--new-tab`
- **THEN** the page is opened in a new tab of a window of `Work`, and nothing is sent to the window of `Home`
- **AND** when no window belongs to the preferred profile the command fails and opens nothing
