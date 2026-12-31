## ADDED Requirements

### Requirement: A tab that shows a PDF

A tab that shows a PDF has no web area for Accessibility. Safari puts the document into a group with role `AXGroup` and subrole `AXPDFPluginSubrole` (measured on macOS 27.4, #345), and its text is deeper than the scan goes. The scan SHALL treat that group like a web area: it SHALL NOT look into it, SHALL NOT take anything in it for a dialog, and SHALL NOT be incomplete because of it. A group without exactly that role and subrole is native UI and SHALL be walked.

#### Scenario: A tab that shows a PDF

- **WHEN** the current tab of a window shows a PDF, and nothing else keeps the window from being read
- **THEN** the window is read whole

##### Example: the document is not looked into

- **GIVEN** a window as Safari has it, with that group at level 5 and text of the document at level 9
- **WHEN** it is scanned
- **THEN** the answer is complete and has no dialog, also when a page of the document reports a dialog subrole
- **AND** a sheet over the window is found, with its button
- **AND** the same window without that subrole is incomplete
