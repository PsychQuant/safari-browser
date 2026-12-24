## MODIFIED Requirements

### Requirement: No tab in front

When a command without a targeting flag and without `--profile` asks Safari for the page in front and Safari answers that it could not find it (the error numbers -1719 and -1728, and -10006 for `open --replace-tab`, which sets the page), the system SHALL ask how many windows there are and how many tabs the front window has. `pdf` and the file dialog of `upload` SHALL ask this before they announce or do anything. Once it is known that nothing is there, it SHALL NOT be asked again. When there is no window, the error SHALL say so and name `safari-browser open <url>`. When the front window has no tab, the error SHALL say so and name the ways on: opening a page, or naming a tab. When a tab is there, or Safari does not answer that question within 2 seconds, the error SHALL be the one Safari gave. The time is not limited for a step that runs inside the daemon's `exec` request, where no script has a limit of its own. The command SHALL NOT run in another window, and SHALL NOT read or list the tabs of another window. Commands that treat this state in their own way are not part of this requirement, only these: `open` makes a new document when there is no window, `tabs` lists none, `close` says that there is nothing to close, and `tab <N>` says that there is no such tab. With `--profile` the window is one of that profile, about which the front window says nothing: the error is the one Safari gave.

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
