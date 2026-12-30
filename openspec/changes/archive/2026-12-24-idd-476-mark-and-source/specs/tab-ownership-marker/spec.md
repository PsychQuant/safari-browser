## ADDED Requirements

### Requirement: The marker stays with one tab

The title SHALL be read and marked in one step in the page, so that what is written comes from the page it is written to, and a title that has the marker already is left as it is. The marker SHALL be taken off the tab it was put on: the tab is looked for by its address first, within the window and the profile it was found in, because it can have moved, and then at the place where it was marked, whatever address that place shows, because a page can change its address and keep its title. In both places the title SHALL be written only when it is exactly the marked one, in the same step as that check. No other tab SHALL get a title or a marker. The operation itself resolves the target for itself, as it does without a marker.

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
| it goes to another page, and no other tab matches | that of the new page, and one line on stderr says that the title was not restored |

## MODIFIED Requirements

### Requirement: Best-effort title-restore on race

If the target tab's title changes during the operation in a way that prevents safe unwrap (page navigation, JS rewriting `document.title`, Safari rebranding), cleanup SHALL detect the divergence by comparing the expected title with the current one, in the same step in the page that would restore it. A tab that is not found any more, or does not answer, counts as such a change. On detection, cleanup SHALL emit a single warning to stderr — `[mark-tab: title changed during operation; original not restored]` — and exit without further title mutation. Cleanup SHALL NOT attempt to force the original title back, retry, or enter a polling loop; it looks in at most the two places that Requirement: The marker stays with one tab names. The warning SHALL reach the caller also when a daemon runs the command, and cleanup SHALL NOT make a command fail whose operation went well.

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
