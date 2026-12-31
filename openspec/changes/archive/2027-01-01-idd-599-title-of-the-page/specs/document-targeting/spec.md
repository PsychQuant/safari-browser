## MODIFIED Requirements

### Requirement: Read-only query bypasses window-level modal blocks

The system SHALL route read-only document queries (getting URL, text, source, executing JavaScript) through document-scoped AppleScript references (`document N`), not window-scoped references (`current tab of front window`). The title is the one exception (#599): for a window, Safari names the document as it names the window, with the profile in front of the title, so the title SHALL be asked of the tab: of the current one for a target that names a window only. `get title` SHALL answer the title without the profile for every target. This bypass SHALL remain effective even when Safari's front window has an active modal file dialog sheet that blocks window-scoped AppleScript dispatch.

#### Scenario: Get URL succeeds while front window shows modal sheet

- **WHEN** Safari's front window currently displays a modal file dialog sheet
- **AND** user runs `safari-browser get url`
- **THEN** the command SHALL return the URL within the default process timeout (30 s)
- **AND** the command SHALL NOT hang waiting for the sheet to be dismissed

#### Scenario: Read-only query respects target override during modal block

- **WHEN** Safari has two documents and the front window has a modal sheet open
- **AND** user runs `safari-browser get --document 2 url`
- **THEN** the command returns document 2's URL without waiting for the modal

#### Scenario: The title is the page's own

- **WHEN** a page titled `hello` is the current tab of window 101, which belongs to the profile `Work`
- **THEN** `get title` SHALL answer `hello` for each of these

##### Example: each target

| Target | Asked |
|--------|-------|
| `--window-id 101` | the name of the current tab of window 101 |
| `--window 1`, `--profile Work`, no target | the name of the current tab of that window |
| `--window-id 101 --tab-in-window 1`, `--url` | the name of that tab |

#### Scenario: Get title succeeds while a file panel or a question is open

- **WHEN** a window shows a file panel, or a page shows an `alert`
- **THEN** `get title --window-id` SHALL answer the title without waiting for it to be closed
