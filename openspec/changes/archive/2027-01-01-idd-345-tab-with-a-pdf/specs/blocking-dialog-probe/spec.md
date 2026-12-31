## MODIFIED Requirements

### Requirement: Bounded complete probing
The entry probe SHALL bound each caller wait below 100 ms and SHALL share a total 200 ms probe budget across one logical command and SHALL keep at most one AX worker in flight. A busy worker SHALL cause immediate unprobed without queuing. WebArea descendants SHALL be excluded from native UI inspection, and so SHALL be the group in which Safari shows a PDF (role `AXGroup` with subrole `AXPDFPluginSubrole`, macOS 27.4, #345); a page ARIA dialog MUST NOT be treated as a native blocker. The probe SHALL look at the window and the eight levels below it, as the global scanner does; a node of the eighth level that has children is a truncated branch. It SHALL look at the window and the five levels below it before anything further down, and what is further down takes none of the 128 nodes that one look may read from them. The text and the buttons of a dialog SHALL come from the dialog and the five levels below it. Deadline, failed native-UI reads, and unexamined truncated native-UI branches SHALL produce unprobed, never clear. Window chrome left out under Requirement: Window chrome exclusion is not a truncated branch. Late results MUST NOT modify a timed-out request's gate cache.

#### Scenario: Provider blocks
- **WHEN** window ID, role, children, text, or button reading stops responding
- **THEN** the caller returns unprobed within the waiting budget and a second request does not start another worker.

#### Scenario: Command exhausts its budget
- **WHEN** probes in one CLI command consume its 200 ms total budget
- **THEN** further uncached checks return unprobed without starting another probe, while a new daemon exec step receives its own 200 ms budget.

#### Scenario: Deep native dialog
- **WHEN** an AXDialog exists at depth 3 and all preceding reads succeed
- **THEN** the probe returns present.

##### Example: a side bar before the page

- **GIVEN** a window whose side bar comes before the page in the tree, with 35, 60 or 100 rows at level 5 and three nodes below each, and with 20 rows whose nodes below take 20 ms each to answer
- **WHEN** a sheet is open at the fifth level, in the tab or at the window
- **THEN** the probe returns present each time, also for a sheet at the fifth level when the side bar comes behind the page
- **AND** without a sheet it returns clear for 20 rows that answer at once, and unprobed for 35 rows, which are more than 128 nodes
- **AND** it returns unprobed also when the nodes that are left are all below the fifth level

#### Scenario: A window without a dialog

- **WHEN** a Safari window with a page and no dialog is probed, every read is answered in time, and what is looked at has at most 128 nodes and nothing below the eighth level
- **THEN** the probe returns clear, and nothing is printed

##### Example: the levels of a plain window

- **GIVEN** a window as Safari 27.4 has it: split group, tab group, two groups, scroll area, and in it at level 6 the page and a scroll bar
- **WHEN** the window is probed
- **THEN** the answer is clear, also when the page has an ARIA dialog; with a sheet at any level down to the eighth, outside of the page, it is present; and with something below the eighth level it is unprobed

##### Example: a tab that shows a PDF

- **GIVEN** a window in which that group stands at level 5, with the document in it down to level 9
- **WHEN** the window is probed
- **THEN** the answer is clear, also when an element of the document reports a dialog subrole; and with the same levels in a group without that subrole it is unprobed

##### Example: the text of a dialog

- **GIVEN** a sheet with a text at its fifth level and another text below that
- **WHEN** the window is probed
- **THEN** the message is the first text alone

##### Example: as many elements as are looked at

- **GIVEN** a window with 127, 128 or 129 nodes and no dialog
- **WHEN** the window is probed
- **THEN** the answer is clear for 127 and 128 nodes, and unprobed for 129
