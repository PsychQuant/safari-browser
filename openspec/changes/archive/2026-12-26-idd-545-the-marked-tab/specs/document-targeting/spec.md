## MODIFIED Requirements

### Requirement: No tab in front

When a command without a targeting flag and without `--profile` asks Safari for the page in front and Safari answers that it could not find it (the error numbers -1719 and -1728, and -10006 for `open --replace-tab`, which sets the page), the system SHALL ask how many windows there are and how many tabs the front window has. `pdf` and the file dialog of `upload` SHALL ask this before they announce or do anything. The file dialog of `upload` without a targeting flag and without `--profile` is for the page in front, at the look before it as well as for the click. Once a command knows that nothing is there, it SHALL NOT ask again. `click --mark-tab` knows the window and the tab before it marks the title, so this requirement holds for it only when the id of the window in front cannot be read (tab-ownership-marker, "Ephemeral marker default"): once the click has found that nothing is there, the title is not put back and nothing is asked again. When the click ended in another way, the look for the title can ask. The look for a tab that an earlier command opened in the background comes before the command and can ask for itself. `exec --mark-tab` in the daemon is several commands in this sense: each step, and the title that is put back at the end, can ask once. When there is no window, the error SHALL say so and name `safari-browser open <url>`. When the front window has no tab, the error SHALL say so and name the ways on: opening a page, or naming a tab. When a tab is there, or Safari does not answer that question within 2 seconds, the error SHALL be the one Safari gave. The time is not limited for a step that runs inside the daemon's `exec` request, where no script has a limit of its own. The command SHALL NOT run in another window, and SHALL NOT read or list the tabs of another window. Commands that treat this state in their own way are not part of this requirement, only these: `open` makes a new document when there is no window, `tabs` lists none, `close` says that there is nothing to close, and `tab <N>` says that there is no such tab. With `--profile` the window is one of that profile, about which the front window says nothing: the error SHALL NOT be this one, but the one that the command gave before, the one of Safari or that the target was not found.

#### Scenario: No tab in front

- **WHEN** a command that reads or acts on the page in front runs without a targeting flag, and the front window has no tab or Safari has no window
- **THEN** the command fails and the error says which of the two it is and what to do
- **AND** nothing runs in another window

##### Example: what the error says

- **GIVEN** `js`, `get url`, `click a`, `reload` or `snapshot` without a targeting flag, and Safari answers -1728

| Safari then says | The error |
| ---------------- | --------- |
| there is no window | names `safari-browser open <url>` |
| the front window has no tab | names `safari-browser open <url>`, `safari-browser documents --json`, `--url` and `--window-id` with `--tab-in-window` |
| the front window has 2 tabs | the one with -1728 |
| nothing in time | the one with -1728 |

##### Example: the two that drive a dialog

- **GIVEN** Safari without a window, or a front window without a tab
- **WHEN** user runs `pdf --allow-hid out.pdf` or `upload --native "input" file` without a targeting flag
- **THEN** the error says which of the two it is, and nothing else was asked of Safari

##### Example: the file dialog without an answer

- **GIVEN** `upload --native "input" file` without a targeting flag, no answer to how many tabs there are, and -1728 for the page in front
- **WHEN** the command fails
- **THEN** the error is the one with -1728, and the tabs of other windows were not listed

##### Example: a target that is named

- **GIVEN** a front window without a tab, and no tab whose address holds `nowhere`
- **WHEN** user runs `pdf --allow-hid out.pdf` or `upload --native "input" file` with `--url nowhere`, with or without `--profile Work`, or with `--profile Play`, which no window is of
- **THEN** the front window is not asked about, and the error says that the target was not found

##### Example: which page the file dialog is for

- **GIVEN** a front window with a page, and no window 99
- **WHEN** user runs `upload --native "input" file --window 99`
- **THEN** the error says that the target was not found, before anything is said about the keyboard or clicked
- **AND** without a targeting flag and without `--profile` both the look before the dialog and the click are for the page in front, and otherwise they are for the window that was found
- **AND** when that page goes away before the click, and Safari does not answer how many tabs there are, the error is the one Safari gave without a target, and no window is listed; with `--window 1` it says that the target was not found

##### Example: a window that has an id

- **GIVEN** a front window whose id is 71 and which has no tab
- **WHEN** user runs `get url`
- **THEN** its page is asked for by that id, the question about its tabs has a limit of 2 seconds, and the error says that the front window has no tab

##### Example: a marked tab that goes away

- **GIVEN** `click a --mark-tab`, the id of the front window cannot be read, and the tab in front goes away after its title was marked
- **WHEN** the click finds no page
- **THEN** the error says that the front window has no tab, and it was asked once what is in front
