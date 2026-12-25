## MODIFIED Requirements

### Requirement: Ephemeral marker default

When `--mark-tab` is opted in (without `--mark-tab-persist`), the system SHALL apply the marker to the target tab's title before the operation begins and SHALL remove the marker after the operation completes (success, failure, or partial failure). This holds too when the error says that no tab is in front any more: another window can have come to the front, so the marked tab is looked for in the window where it was marked, by the id of that window, and the tabs of no other window are read for it. Only when that id could not be read was the marked tab simply the one in front; then Safari is not asked again (document-targeting, "No tab in front"), and the line of Requirement: Best-effort title-restore on race is written. The two flags SHALL be mutually exclusive: `--mark-tab` selects ephemeral mode (the default opt-in), `--mark-tab-persist` selects persist mode. In persist mode, the marker SHALL remain on the title after the invocation exits and SHALL be removed only by an explicit `safari-browser tab unmark` invocation or by Safari closing the tab.

#### Scenario: ephemeral mode wraps then restores

- **WHEN** `--mark-tab` is invoked (ephemeral implicit)
- **AND** the operation succeeds
- **THEN** the title SHALL be byte-identical before and after the invocation

#### Scenario: ephemeral cleanup runs even on operation failure

- **WHEN** `--mark-tab` is invoked
- **AND** the operation throws (e.g., `elementNotFound`)
- **THEN** the marker SHALL still be removed before the CLI exits, when the marked tab shows the page that was marked and is found as Requirement: The marker stays with one tab says, which is not so when it was moved to another window
- **AND** otherwise one line SHALL say that the title was not restored, and no other title is touched
- **AND** the original error SHALL still be surfaced to the caller

##### Example: the marked tab is gone

- **GIVEN** `click a --mark-tab` without a target, and a front window whose tab goes away after it was marked
- **WHEN** the click finds no tab in front
- **THEN** the error says that the front window has no tab, one line says that the title was not restored, and the tabs of other windows are not read
- **AND** the same holds when that window was closed and no other is there; the error then says that Safari has no window

##### Example: another window comes to the front

- **GIVEN** `click a --mark-tab` without a target, and a window without a tab that comes to the front after the title was marked
- **WHEN** the click finds no tab in front
- **THEN** the error says that the front window has no tab, and the marked tab has its title back

##### Example: the window has no id

- **GIVEN** `click a --mark-tab` without a target, the id of the front window cannot be read, and the tab goes away after it was marked
- **WHEN** the click finds no tab in front
- **THEN** no script is sent after that is known, and one line says that the title was not restored

#### Scenario: persist mode survives invocation boundary

- **WHEN** `safari-browser click button --url plaud --mark-tab persist` runs and exits 0
- **THEN** the tab title SHALL still contain the marker after exit
- **AND** a subsequent `safari-browser tab is-marked --url plaud` SHALL exit 0

#### Scenario: tab unmark removes a stuck marker

- **WHEN** a previous `--mark-tab-persist` invocation crashed before its restore step ran
- **AND** the user runs `safari-browser tab unmark --url plaud`
- **THEN** the marker SHALL be removed from the title
- **AND** the command SHALL exit 0
