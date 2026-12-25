## MODIFIED Requirements

### Requirement: Bounded complete probing
The entry probe SHALL bound each caller wait below 100 ms and SHALL share a total 200 ms probe budget across one logical command and SHALL keep at most one AX worker in flight. A busy worker SHALL cause immediate unprobed without queuing. WebArea descendants SHALL be excluded from native UI inspection; a page ARIA dialog MUST NOT be treated as a native blocker. The probe SHALL look at the window and the eight levels below it, as the global scanner does; a node of the eighth level that has children is a truncated branch. It SHALL look at the window and the five levels below it before anything further down, and what is further down takes none of the 128 nodes that one look may read from them. The text and the buttons of a dialog SHALL come from the dialog and the five levels below it. Deadline, failed native-UI reads, and unexamined truncated native-UI branches SHALL produce unprobed, never clear. Window chrome left out under Requirement: Window chrome exclusion is not a truncated branch. Late results MUST NOT modify a timed-out request's gate cache.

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

##### Example: the text of a dialog

- **GIVEN** a sheet with a text at its fifth level and another text below that
- **WHEN** the window is probed
- **THEN** the message is the first text alone

---
### Requirement: Window chrome exclusion
This requirement covers the entry probe only. The global scanner (`dialog list`, `dialog dismiss`, `is dialog`, and the dialog state in `documents`, `tabs` and exec `documents` steps) keeps its own copy of the same dialog test and walks the whole window including the toolbar, tab bar and tabs. It recognises a dialog subrole on a window root only when the window is not a browser window, which it tells by a toolbar or a tab bar directly under the window (`global-dialog-inspection`, #333). The scanner therefore still sees everything the entry probe leaves out, except that neither takes a browser window itself, or the toolbar directly under a listed window, for a dialog. When it could not tell in time whether a window root with a dialog subrole is a browser window, that root stays a candidate, a toolbar or tab bar directly under it is not walked, and the answer is incomplete.

The entry probe SHALL NOT enter window chrome, neither while looking for a dialog nor while reading a found dialog's text and buttons. Window chrome is a closed list of three, matched exactly: role `AXToolbar`, whatever its subrole; role `AXOpaqueProviderGroup` with subrole `AXOpaqueProviderList` (the tab bar); role `AXRadioButton` with subrole `AXTabButton` (a tab). The chrome test SHALL come before the dialog test, so a toolbar is never the matched dialog whatever subrole it reports; a tab bar or tab that reported a dialog subrole instead of its own would not match the list and would be tested as a dialog. The toolbar is decided on its role alone, so a subrole read that fails on it does not make the walk incomplete. While reading a found dialog's text and buttons, a tab bar or tab whose subrole cannot be read is left out. A skipped chrome subtree is an exclusion, not truncation: it SHALL NOT make a walk incomplete, and it MUST NOT turn an otherwise incomplete walk into clear. Dialogs in the tab content and sheets that are children of the window SHALL still be found.

The entry probe SHALL NOT treat its target window itself as the blocking dialog, whatever role or subrole the window reports; only nodes below it can be. The target is a browser window, and on Safari 27.2 a JavaScript dialog appears below it (in the tab content), never as the window itself. #326 recorded an unrelated web page window reporting subrole `AXDialog`; reading such a window as a dialog collects chrome text and buttons.

The list was measured on Safari 27.2 (2026-11-01, #328). The cause of the reported false positive is not known: the node was not reproduced, and the tree at the moment of the report (two of the four buttons appear only while the pointer is over the address field) was never measured. This requirement covers two shapes that would produce a dialog made of chrome: a dialog-like node inside the toolbar, tab bar or a tab, and the target window itself reporting a dialog subrole. Neither is confirmed; reading a whole multi-tab window as a dialog would collect every tab's title, not the single title reported. Known limits: (1) a dialog-like node below the window that contains both the tab bar and the toolbar is not covered — the probe still reports it as present with empty text and JavaScript commands still refuse; the debug line names its path, so a recurrence of that shape can be identified; (2) a blocking sheet that a future Safari attached under the toolbar would go unreported by the entry gate (`dialog list` still sees it); (3) prompts Safari anchors in the address field (site permissions, downloads — see #240) are not inspected by the entry probe if they sit under the toolbar; they do not suspend JavaScript (not measured); (4) a genuine sheet's own tab view or toolbar is left out of the warning's text.

#### Scenario: Dialog-like node in the chrome
- **WHEN** a node with a dialog role or subrole is inside the toolbar, the tab bar or a tab button, and nothing else in the window is a dialog
- **THEN** the entry probe returns clear.

#### Scenario: Container spanning the chrome (known limit)
- **WHEN** a node below the window with subrole `AXDialog` contains the tab bar and the toolbar
- **THEN** the entry probe returns present with no readable message and no buttons, and the debug line prints its path.

#### Scenario: Target window reporting a dialog subrole
- **WHEN** the target window itself reports subrole `AXDialog`, its toolbar holds titled buttons, and nothing below the window is a dialog
- **THEN** the entry probe returns clear, not present with the toolbar's buttons.

#### Scenario: Content dialog after chrome
- **WHEN** the tab bar and the toolbar precede the content path, each holding a dialog-like node, and the content holds a dialog at depth 3
- **THEN** the probe returns present with the content dialog's own message and buttons.

#### Scenario: Window with many tabs
- **WHEN** the tab bar holds more tab buttons than the node budget and the rest of the window is read completely
- **THEN** the probe returns clear rather than unprobed.
