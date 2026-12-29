## MODIFIED Requirements

### Requirement: The document list is read again when it changed during the read

`documents`, the `documents` step of `exec`, and `open --new-window --profile P --allow-hid` before it presses the menu item (it has to know every window that is there), SHALL read the window enumeration again when a read of it fails in one of two ways, and only these two: Safari answers AppleScript error -1719 or -1728 (it could not get a tab or a window, as when a tab closes between the count of its window's tabs and the read of them), or the decoder refuses the list because one window was read at two positions (the window-enumeration requirement "The enumeration decoder fails closed"). The system SHALL make at most 3 reads for one listing. A list SHALL be printed only from a read that succeeded: a row that could not be read SHALL NOT be left out of a printed list.

When the last read fails with -1719 or -1728, the command SHALL fail with an error that says on how many of the reads Safari gave that answer (on each of them, or on some of them with one window read twice on the rest), that a tab or window closing during a read does this, and that the same error every time can mean a tab or window that Safari cannot read, and that ends with Safari's last error. When the last read is refused because one window was read at two positions, the command SHALL fail with the decoder's error for that read. Any other failure (a timeout, a list that fails any other check of the decoder) SHALL NOT be read again and SHALL fail the command as it is, on the read it happens on.

This requirement applies to these three callers only. After the press, `open --new-window --profile P --allow-hid` lists the windows as the page-visibility requirement "A new window in a profile is told by its id" says. A command that resolves a target (`tab`, any other `open`, the targeting flags) reads the enumeration once and fails on either of the two failures above. A tab that opens in a window after the last count of that window's tabs is not an error and is not read again: the list then lacks one tab of that window, its last one when the tab opened before the window's tabs were read, and the new one when it opened after.

#### Scenario: a tab closes during the read

- **WHEN** the first read of the enumeration fails with AppleScript error -1719 and the second succeeds
- **AND** user runs `safari-browser documents --json`
- **THEN** stdout is the list of the second read, and the command exits with status 0
- **AND** the enumeration was read twice

#### Scenario: every read finds a tab or window gone

- **WHEN** three reads of the enumeration fail with AppleScript error -1719
- **AND** user runs `safari-browser documents --json`
- **THEN** the command fails and prints no list
- **AND** the error starts `Safari answered that a tab or window was not there on each of 3 reads of its tabs` and ends with Safari's last error
- **AND** the enumeration was read three times, not four

#### Scenario: a new window is asked for while a tab closes

- **WHEN** the first read of the enumeration fails with AppleScript error -1719 and the second succeeds
- **AND** user runs `safari-browser open https://example.org/ --new-window --profile Work --allow-hid`
- **THEN** the menu item is pressed once, after the second read
- **AND** when three reads fail in this way, nothing is pressed and the command fails with the error of the scenario above

#### Scenario: the reads fail in two ways

- **WHEN** the first read has one window at two positions and the second and third fail with AppleScript error -1719 or -1728
- **THEN** the error says `on 2 of 3 reads of its tabs, the last read included, and one window was read twice on the rest`
- **AND** it does not say `on each of`

#### Scenario: the last read has one window at two positions

- **WHEN** the first two reads each fail in one of the two ways above, in either order, and the third read has one window at two positions
- **THEN** the command fails with the decoder's error, which says the windows changed while they were read and to run the command again

#### Scenario: a timeout is not read again

- **WHEN** the first read of the enumeration fails with AppleScript error -1712
- **THEN** the command fails with that error after one read

#### Scenario: a command that resolves a target reads once

- **WHEN** a read of the enumeration made to resolve a target fails with AppleScript error -1719
- **THEN** the command fails with Safari's error after one read
