## MODIFIED Requirements

### Requirement: Explicit opt-in for interfering operations

Commands that require Human Interface Device (HID) control, system dialogs, or other interfering behavior MUST require an explicit opt-in flag. The CLI MUST NOT perform interfering operations unless the user has passed the corresponding flag.

The following opt-in flags are defined:

| Flag | Permits |
|---|---|
| `--allow-hid` | Keyboard/mouse control via System Events; for `open --new-window --profile`, a press of Safari's menu that opens a window and brings it to the front |
| `--native` | Native file dialog interaction via System Events, with Safari in front and the file in the clipboard until it is chosen. `--allow-hid` of `upload` means the same |
| `--foreground` | Shows the page: its tab becomes the current one, its window is raised, and Safari comes to the front (`open`, `tab`) |
| `--mark-tab` / `--mark-tab-persist` | Wraps target tab title with the zero-width ownership marker — passively interfering when opted in. See `tab-ownership-marker` capability. |

A permission that was given in System Settings is not such a flag: it is given once and for the whole program, and says nothing about this call. Until #494 `upload` took the file dialog whenever Accessibility was granted.

Whoever gives one of these flags may be a program, and not the person at the screen. The help of `--foreground`, `--native` and `--allow-hid` SHALL say that an agent should ask the person first.

Future commands that introduce new categories of interference MUST define a new opt-in flag or reuse an existing one if the interference category matches.

#### Exception: initial confirmation of the caller's native file operation

A native `upload` or an authorized `pdf` operation SHALL be permitted to confirm the initial Open/Save sheet for the caller-specified path. Choosing that path and requesting the operation authorizes its initial confirmation; leaving the command's own chooser open would prevent that operation from finishing and can block later Safari commands (#67). This exception is limited by `Native file confirmation authorization` below. It does not authorize a PDF overwrite, or permit confirmation of unrelated dialogs.

#### Scenario: Upload without flags, file within the JS cap

- **WHEN** a user runs `safari-browser upload "input[type=file]" /path/to/file.pdf` without flags, with or without the Accessibility grant, and the file is at or under the 10 MB JS cap
- **THEN** the file is injected via JavaScript DataTransfer API without opening a file dialog or controlling the keyboard

#### Scenario: Upload without flags, file over the JS cap

- **WHEN** the same command runs on a file larger than 10 MB
- **THEN** the command fails rather than falling back to interference — the size cap is enforced, no dialog is opened and no keystroke is sent, and the error points at `--native` and states that it needs the Accessibility grant

#### Scenario: Upload with --native uses file dialog

- **WHEN** a user runs `safari-browser upload "input[type=file]" /path/to/file.pdf --native`
- **THEN** the command opens the native macOS file dialog and chooses the file by its URL from the clipboard, without pressing a key

#### Scenario: PDF export requires --allow-hid

- **WHEN** a user runs `safari-browser pdf /tmp/page.pdf` without `--allow-hid`
- **THEN** the command exits with an error indicating that `--allow-hid` is required

### Requirement: Native file confirmation authorization

Initial Open/Save confirmation SHALL be a named exception within an authorized native file operation for the caller-specified path. The command SHALL emit its warning before GUI interaction. The initial confirmation SHALL locate one enabled button named Open, Upload, Save, 打開, 開啟, 上傳, or 儲存 (for `upload` not Save and 儲存) among the file sheet’s direct buttons and split-group buttons, and record its title. It SHALL check that Safari is frontmost, the file sheet remains present, and no nested sheet is present. Missing, ambiguous, disabled, or unsupported-language buttons SHALL fail without confirmation. Lookup and dispatched-click errors SHALL propagate without a Return fallback or retry.

The file-dialog runner SHALL relay captured stderr after the subprocess finishes, including success, failure, and timeout. The trace SHALL escape terminal controls, be bounded to 4096 rendered scalars, and mark truncation. This is a record of attempted actions, not proof of their success or an announcement delivered before the button press; the separate warning remains the pre-interaction announcement.

PDF final-destination replacement SHALL require explicit `--overwrite` in addition to `--allow-hid`. PDF SHALL use a unique private staging path and publish only a verified independent snapshot. Existing unauthorized destinations SHALL fail before GUI interaction, and late unauthorized destinations SHALL fail through atomic no-replace. Authorized publication SHALL replace the specified directory entry rather than following a leaf symlink. Any additional native staging confirmation SHALL be refused without a Replace or Return fallback. The native initial Save exception covers the staging step of the requested export, not arbitrary dialogs.

This exception SHALL apply only to the file dialog opened by the requested operation. It SHALL NOT authorize confirmation of arbitrary JavaScript dialogs or other dialogs found on screen.

#### Scenario: Initial native file selection

- **WHEN** the caller authorizes native upload or PDF export for a specified path
- **THEN** its initial confirmation is permitted and records the named button title
- **AND** the captured trace is relayed safely after the subprocess finishes

#### Scenario: Lookup failure before initial confirmation

- **WHEN** initial button lookup fails before click dispatch
- **AND** fresh checks confirm Safari is frontmost and the file sheet exists without a nested sheet
- **THEN** the command fails without dispatching a confirmation or Return

#### Scenario: Initial press has an uncertain result

- **WHEN** a dispatched initial button click reports an error
- **THEN** the error is propagated without sending Return

#### Scenario: Separate overwrite permission

- **WHEN** PDF has only `--allow-hid` and the effective destination exists initially or appears later
- **THEN** the destination is preserved and export fails before GUI or at atomic publication, respectively

#### Scenario: Additional staging confirmation

- **WHEN** an unexpected native confirmation appears while exporting to the unique staging path
- **THEN** the command refuses it without Replace, default-button or Return dispatch

### Requirement: Interference warning on stderr

When a command activates an interfering operation with the keyboard or a file dialog, it MUST emit a warning to stderr before the interfering operation begins. The warning MUST indicate:

1. What type of interference will occur (e.g., "keyboard control", "file dialog", "clipboard")
2. What the person should not do until it has ended: type, for a command that presses keys (`pdf`), or use Safari and copy anything, for `upload`

The warning MUST NOT be emitted to stdout (to avoid polluting command output).

#### Scenario: HID warning before keyboard control

- **WHEN** a user runs `safari-browser pdf out.pdf --allow-hid`
- **THEN** before activating System Events, the command emits a warning to stderr: a message indicating HID keyboard control is active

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

- **GIVEN** the source, in which only the script that types a path into the file dialog of `pdf` presses keys, at three places
- **WHEN** another place presses a key, or `upload` or `pdf` runs without its flag
- **THEN** the check of the source fails for the first until the place is listed with its flag, `upload` opens no dialog, and `pdf` fails and names `--allow-hid`

### Requirement: Tab auto-switch classified as transitively authorized interference

When a window-only primitive (`upload --native`, `upload --allow-hid`, `pdf`) resolves a target via `--url`, `--tab`, or `--document` and the target document resides in a non-current tab of its owning window, the system SHALL treat the subsequent tab switch (`set current tab of window id <id> to tab <t> of window id <id>`, or the same statement with the window's position when no window id is available) as a passively interfering side effect transitively authorized by the `--native` or `--allow-hid` opt-in flag. The system SHALL NOT require a separate opt-in flag for tab switching.

Before the interference warning on stderr there SHALL be a note that the target tab will be briefly switched if it is not currently active. The note is written when the resolution found the tab in the background; a tab that stops being current between the resolution and the AppleScript that checks it is brought forward without the note.

#### Scenario: Tab switch accompanies native upload to background tab

- **WHEN** user runs `safari-browser upload --native "input" "/tmp/f.mp3" --url plaud` and the plaud document is in a background tab of its owning window
- **THEN** the system SHALL say on stderr that the target tab will be brought to the front of its window, and then emit its interference warning
- **AND** SHALL switch the tab before the file dialog opens

#### Scenario: No tab switch warning when target is already current

- **WHEN** user runs `safari-browser upload --native "input" "/tmp/f.mp3" --url plaud` and the plaud document is already the current tab of its owning window
- **THEN** the system SHALL emit its interference warning without that note
- **AND** SHALL NOT make any tab current

##### Example: tab switch notice and script

Safari's windows, front to back: window 1 has id 4711 and tabs `https://home.example/1`, `https://home.example/2`, `https://home.example/3`; window 2 has id 5822 and tabs `https://work.example/a1`, `https://work.example/a2`; window 3 has id 6933 and the tab `https://work.example/b1`. Tab 1 is the current tab of each window.

| Command | Notice on stderr before the interference warning | Tab switch |
| --- | --- | --- |
| `upload --native "input" f.txt --url work.example/a2` | says the target tab will be brought to the front of its window | tab 2 of window id 5822 is made current |
| `upload --native "input" f.txt --url work.example/a1` | none | no tab is made current |
| `pdf --allow-hid --url work.example/a2 out.pdf` | says the target tab will be brought to the front of its window | inside the export script |
