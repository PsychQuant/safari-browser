# background-tab-diagnostics Specification

## Purpose

TBD - created by archiving change 'background-tab-diagnostics'. Update Purpose after archive.

## Requirements

### Requirement: Background target hint after failure
After a typed process timeout or an empty get-text result on a fixed tab target, the system SHALL retain the existing visible-dialog check and MAY emit a background-target hint only after a fresh bounded query confirms the resolved target is not its window's current tab. The hint SHALL NOT assert that a pending dialog exists. The original timeout error SHALL remain unchanged when no visible blocking dialog is confirmed, and an empty text that the page answered SHALL remain a success. A page that gives no answer is an error (`page-info`, "An empty value is told from no answer").

After a timeout the hint SHALL also say that a script of the command ran out of time and that its target was a background tab when checked, that Safari may have suspended the tab or be slow to run its scripts, and what to try before following a Console.app hint: focusing the target, and, if the command failed, the command again if it is safe to repeat, since it may have taken effect. It SHALL NOT assert which reason applies. A command can go on after the script that ran out of time, when that was a step it does not need: the hint SHALL NOT say then that the command ran out of time or failed. After an empty get-text result it SHALL NOT speak of a timeout.

#### Scenario: Background timeout
- **WHEN** window ID 71 tab 2 times out, no visible dialog is confirmed, and a fresh query reports current tab 1 of 3 with a matching target URL
- **THEN** stderr says that a script of the command ran out of time and that its target was a background tab when checked, and advises rechecking the target, focusing with the same target flags, trying a failed command again if that is safe, and inspecting dialog list; the original timeout is still returned

##### Example: a script on tab 2 of 3
- **GIVEN** a script on tab 2 of window id 71 that times out after 30 seconds, while tab 1 is the current tab, and a dialog check that finds none
- **WHEN** the command fails
- **THEN** one warning line is written, and the error reads `Process timed out after 30 seconds: …` followed by its Console.app hint, as before

#### Scenario: A clean-up step times out
- **WHEN** a command has its result, and one of the steps that put the page back as it was times out in a background tab: the removal of a result slot (`js`), or the title that `--mark-tab` changed
- **THEN** the command succeeds with its result, and the hint does not say that the command ran out of time or failed

##### Example: the slot of a large result
- **GIVEN** `js --large "1+1"` on tab 2 of window id 71, while tab 1 is the current tab, and a removal of its result slot that times out
- **WHEN** the command ends
- **THEN** it prints `2` and exits 0, and stderr is the one warning, which says that a script of the command ran out of time

#### Scenario: Unknown or stale observation
- **WHEN** the query fails, lacks complete fields, reports invalid tab indices, or the target URL no longer matches its original matcher
- **THEN** no background assertion is emitted and the original result is preserved

#### Scenario: Empty background text
- **WHEN** get text returns an empty string and fresh background state is confirmed without a visible blocking dialog
- **THEN** the background hint is emitted and the result remains a successful empty string

##### Example: get text reads nothing
- **GIVEN** `get text` on tab 2 of window id 71 returning an empty string, while tab 1 is the current tab
- **WHEN** the command ends
- **THEN** the result is the empty string, and the one warning line does not say that anything ran out of time

---
### Requirement: Read-only bounded observation
The observation SHALL use stable window and fixed tab coordinates, avoid JavaScript/AX/HID/mutation, and have a bounded subprocess timeout. Normal successful non-empty results and targets without a stable fixed-tab anchor SHALL NOT start this observation. A confirmed visible blocking dialog SHALL take precedence. No focus, dismissal or action retry SHALL occur automatically.

#### Scenario: Current target and normal success
- **WHEN** a command succeeds with non-empty data, or refers only to a window's current tab without a fixed tab anchor
- **THEN** no background diagnostic query is added

---
### Requirement: Honest live verification
The live test SHALL create and clean up only its own identified fixture and verify the real background pending-dialog behavior. A locked session SHALL report an unperformed check rather than a pass.

#### Scenario: Locked desktop
- **WHEN** the GUI test detects a locked session
- **THEN** it exits with the documented unavailable code without interacting with Safari
