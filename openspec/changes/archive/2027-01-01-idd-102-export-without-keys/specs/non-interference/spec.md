## MODIFIED Requirements

### Requirement: Native file confirmation authorization

Initial Open/Save confirmation SHALL be a named exception within an authorized native file operation for the caller-specified path. The command SHALL emit its warning before GUI interaction. For `upload` the initial confirmation SHALL locate one enabled button named Open, Upload, 打開, 開啟 or 上傳 in the file dialog, record its title, and check that Safari is frontmost, the dialog remains present, and no nested sheet is present. For `pdf` it SHALL press the button with the identifier `OKButton` of the panel over the window that is exported, and Safari need not be in front for that (pdf-export). Missing, ambiguous, disabled, or, for `upload`, unsupported-language buttons SHALL fail without confirmation. Lookup and press errors SHALL propagate without a key and without another press.

The file-dialog runner SHALL relay captured stderr after the subprocess finishes, including success, failure, and timeout. The trace SHALL escape terminal controls, be bounded to 4096 rendered scalars, and mark truncation. This is a record of attempted actions, not proof of their success or an announcement delivered before the button press; the separate warning remains the pre-interaction announcement.

PDF final-destination replacement SHALL require explicit `--overwrite` in addition to `--allow-hid`. PDF SHALL use a unique private staging path and publish only a verified independent snapshot. Existing unauthorized destinations SHALL fail before GUI interaction, and late unauthorized destinations SHALL fail through atomic no-replace. Authorized publication SHALL replace the specified directory entry rather than following a leaf symlink. Any additional native confirmation SHALL be refused. The native initial Save exception covers the file that the requested export makes, not arbitrary dialogs.

This exception SHALL apply only to the file dialog opened by the requested operation. It SHALL NOT authorize confirmation of arbitrary JavaScript dialogs or other dialogs found on screen.

#### Scenario: Initial native file selection

- **WHEN** the caller authorizes native upload or PDF export for a specified path
- **THEN** its initial confirmation is permitted
- **AND** for `upload` the title of the button is recorded, and the captured trace is relayed safely after the subprocess finishes

#### Scenario: Lookup failure before initial confirmation

- **WHEN** initial button lookup fails before click dispatch
- **THEN** the command fails without a confirmation

#### Scenario: Initial press has an uncertain result

- **WHEN** it is not known what came of the press of the initial button
- **THEN** the command fails or waits for the file, and presses no second time

#### Scenario: Separate overwrite permission

- **WHEN** PDF has only `--allow-hid` and the effective destination exists initially or appears later
- **THEN** the destination is preserved and export fails before GUI or at atomic publication, respectively

#### Scenario: Additional staging confirmation

- **WHEN** an unexpected native confirmation appears while exporting to the unique staging path
- **THEN** the command does not answer it

### Requirement: Interference warning on stderr

When a command brings Safari to the front for a file dialog or a panel, it MUST emit a warning to stderr before the interfering operation begins. The warning MUST indicate:

1. What will happen (Safari comes to the front; for `upload` also that the clipboard is used)
2. What the person should not do until it has ended: type, for `pdf`, or use Safari and copy anything, for `upload`

The warning MUST NOT be emitted to stdout (to avoid polluting command output).

#### Scenario: Warning before the export comes to the front

- **WHEN** a user runs `safari-browser pdf out.pdf --allow-hid`
- **THEN** before Safari moves, stderr says that it comes to the front for a moment, and not to type until it has gone back

#### Scenario: Warning before file dialog clipboard use

- **WHEN** a user runs `safari-browser upload "input" /path/to/file --native`
- **THEN** stderr says that Safari comes to the front for its file dialog and that the clipboard holds the file until it is chosen, before either happens

##### Example: the order

- **GIVEN** text in the clipboard
- **WHEN** the warning is written
- **THEN** the clipboard still holds that text, and the worker starts after it; when System Events does not answer, or the file is not there, no warning is written

##### Example: each flag

- **GIVEN** `--allow-hid`, `--native`, and neither
- **WHEN** a file is uploaded
- **THEN** the first two warn and then open one file dialog, and the last one does neither

#### Scenario: No warning for non-interfering commands

- **WHEN** a user runs `safari-browser click "button"` (non-interfering, JS-based)
- **THEN** no interference warning is emitted to stderr

### Requirement: Conformance classification for new commands

Every new safari-browser command or flag MUST be classified into one of three interference levels before implementation:

| Level | Definition | Opt-in required |
|---|---|---|
| **Non-interfering** | Uses only JS, AppleScript property access, or silent utilities | No |
| **Passively interfering** | Produces visible side effects (e.g., a mark in the title of a tab) but does not control input devices. It changes which app, window or tab is in front only when a flag that the person gave asks for that, such as `--foreground`, or `--native` for the switch to its tab. `tab <N>`, `tab focus` and `close` are the exceptions: they change the tab that their window shows without a flag, as "What the person is looking at stays" says | For a change of what is in front, yes. For the rest no, but MUST document the side effect |
| **Actively interfering** | Controls mouse, keyboard, or displays system dialogs | Yes — MUST require opt-in flag |

#### Scenario: New command classified before merge

- **WHEN** a developer proposes a new command that uses System Events `keystroke`
- **THEN** the command is classified as "actively interfering" and MUST include an opt-in flag in its design

##### Example: the places that press keys

- **GIVEN** the source, in which no place presses a key
- **WHEN** a place presses a key, or `upload` or `pdf` runs without its flag
- **THEN** the check of the source fails for the first until the place is listed with its flag, `upload` opens no dialog, and `pdf` fails and names `--allow-hid`
