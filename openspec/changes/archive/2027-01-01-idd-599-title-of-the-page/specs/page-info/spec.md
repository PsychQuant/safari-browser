## MODIFIED Requirements

### Requirement: Get page title

The system SHALL print the target document's title to stdout using Safari's native `name` property of the tab, because the document of a window is named like the window, with the profile in front of the title (#599, `document-targeting`). The default target SHALL be the current tab of the front window. Global targeting flags SHALL redirect the query. A file panel or a question of the page SHALL NOT keep it from answering.

#### Scenario: Get title with default target

- **WHEN** user runs `safari-browser get title`
- **THEN** stdout contains the title of the current tab of the front window, without the name of a profile

#### Scenario: Get title by window index

- **WHEN** user runs `safari-browser get --window 2 title`
- **THEN** stdout contains the title of the current tab of window 2, without the name of a profile
