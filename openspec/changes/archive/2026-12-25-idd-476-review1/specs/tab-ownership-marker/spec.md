## MODIFIED Requirements

### Requirement: The marker stays with one tab

The title SHALL be read and marked in one step in the page, so that what is written comes from the page it is written to, and a title that has the marker already is left as it is. In ephemeral mode the page SHALL keep, under a name that no other command has, the title it had and the marked one; no title SHALL be sent to be compared or written, because `osascript` takes composed characters apart. The marker SHALL be taken off the tab it was put on, which is the one whose page has that name: neither its place, nor its address, nor an equal title tells it. It is looked for at the place where it was marked, whatever address that shows, and then among the tabs of the same window that show the address it had when it was marked or one that the URL flag matches, because it can have moved. A tab that no URL flag named is the one that was the current tab of its window, or had the given number, when it was marked, also when another one is the current tab afterwards. The title SHALL be written only when it is exactly the marked one, in the same step as that check, and the name SHALL be taken away in that step too. A page that does not answer SHALL NOT be asked again. No other tab SHALL get a title or a marker. A tab that moved to another window, or that moved and shows an address that is neither of these, is not found: it keeps the marker, and the line says so. The same holds for `--window <n>` when the id of the window cannot be read, and for a target with `--profile` alone, when another tab is the current one afterwards. The operation itself resolves the target for itself, as it does without a marker.

#### Scenario: The tab leaves the pattern while it is marked

- **WHEN** `--mark-tab` or `--mark-tab-persist` is used with a URL flag, the tab leaves the pattern during the command, and another tab matches it
- **THEN** no title of another tab changes
- **AND** the outcome of the command is that of the operation

##### Example: no other tab gets the title

- **GIVEN** tabs with the titles `One` and `Two` that both match `a.example`, and `click a --url a.example --first-match --mark-tab`
- **WHEN** the first tab goes to another page after any of the steps
- **THEN** the second title is `Two`, and the command ends well

##### Example: the marker is taken off where it was put

| During the click | The titles afterwards |
| ---------------- | --------------------- |
| the address of the marked tab changes, its title does not | as before the command |
| a tab before it closes | as before the command |
| a tab before it closes, and another one that matches comes to its place | as before the command |
| a tab before it closes, and it shows another address that the pattern matches | as before the command |
| it goes to another page, and no other tab matches | that of the new page, and one line on stderr says that the title was not restored |

##### Example: it is told by what was left in it

- **GIVEN** a tab with the title `Dash`, and another tab of the window that matches as well and has the title `Dash` with a marker of its own
- **WHEN** the first is marked, and its address changes to one that does not match, but not its title
- **THEN** the first title is `Dash`, the second has its marker, and nothing is said
- **AND** a title that had a marker before the command has it afterwards, and no name is left in any page

##### Example: a title with accents

- **GIVEN** the titles `Café`, `データ` and `한글`, each character composed, and scripts that arrive with their characters taken apart
- **WHEN** `click a --url a.example --mark-tab` runs
- **THEN** each title is the same afterwards, code point by code point, and nothing is said

##### Example: a tab that is not named by its address

- **GIVEN** `click a --mark-tab` with `--window-id 7`, or without a target, and a link that opens in another tab
- **WHEN** the new tab is the current one after the click
- **THEN** the marker is taken off the first tab, and the new one is not asked

##### Example: a page that does not answer

- **GIVEN** a page that does not answer any more after the click
- **WHEN** the marker is to be taken off
- **THEN** it is asked once, no other tab is asked, and one line says that the title was not restored

### Requirement: Best-effort title-restore on race

If the target tab's title changes during the operation in a way that prevents safe unwrap (page navigation, JS rewriting `document.title`, Safari rebranding), cleanup SHALL detect the divergence by comparing the expected title with the current one, in the same step in the page that would restore it. A tab that is not found any more, or does not answer, counts as such a change. On detection, cleanup SHALL emit a single warning to stderr — `[mark-tab: title changed during operation; original not restored]` — and exit without further title mutation. Cleanup SHALL NOT attempt to force the original title back, retry, or enter a polling loop; it looks once in each of the places that Requirement: The marker stays with one tab names. The warning SHALL reach the caller also when a daemon runs the command, and cleanup SHALL NOT make a command fail whose operation went well.

#### Scenario: navigation mid-operation triggers warning

- **WHEN** `--mark-tab` is invoked against a tab
- **AND** during the operation Safari navigates to a different URL (changing `document.title` as a side effect)
- **THEN** cleanup SHALL emit exactly one stderr line containing `mark-tab: title changed during operation`
- **AND** SHALL NOT issue any further `set name of tab` calls
- **AND** the CLI exit code SHALL reflect the original operation's outcome (success or failure), not the cleanup's race

#### Scenario: idempotent unwrap when title still matches

- **WHEN** the title at cleanup time still contains the marker pair around the same original content
- **THEN** unwrap SHALL succeed
- **AND** SHALL NOT emit a warning
