## ADDED Requirements

### Requirement: What the person is looking at stays

Unless a flag in the table of "Explicit opt-in for interfering operations" asks for it, a command SHALL NOT activate Safari, SHALL NOT raise a window, and SHALL NOT put another tab in place of the current one of Safari's front window. This comes before `human-emulation` where the two disagree (#494).

Three commands change what the front window shows because that is all they are for, and this is a closed list: `tab <N>` for that window, `tab focus` with a target in that window, and `close` for its current tab. They still SHALL NOT activate Safari or raise a window. `open --replace-tab`, `open` with a flag that names the current tab of that window, and every command that acts on that tab without a target change its page, not which tab is shown.

A new tab SHALL be made behind the current one. `open` SHALL find a tab that shows the page already: in a window that is not the front one it SHALL be made the current tab there, and the window SHALL stay where it is; in the front window nothing SHALL be switched. For a new window Safari gives no way to make it behind the others; the window that was in front SHALL be put back in front after it. Which window a person sees besides the front one, on another display for example, is not known, and does not count.

`open` and `tab new` SHALL print the flags that name the tab, `--window-id <id> --tab-in-window <n>`, as the one line of stdout, and nothing else there; what happened is said on stderr. `open` prints nothing on stdout when a flag named the tab that it navigated.

A command that names no tab acts on the current tab of the front window, or of the first window of the profile when only `--profile` is given. After `open` or `tab new` put a page behind it, that is the page of the person. So those two commands SHALL leave a note of the tab in a file of the user, with the window id, the position and the time, and nothing about the page. While such a note is less than 30 minutes old and its tab is there:

- a command that changes a page SHALL fail before it sends anything to the page, when it names no tab and the current tab it would act on is none of the noted ones. The error SHALL name the flags of the last noted tab and say that `--window 1` means the tab in front;
- a command that only reads SHALL go on, and say on stderr which tab it reads and the flags of the noted one.

`--profile` alone names no tab. A noted tab in a window of another profile SHALL NOT stop a command with `--profile`. `--foreground`, and `tab <N>` without a target, SHALL drop the notes: they chose what the front window shows. Without a note Safari SHALL NOT be asked anything. The 30 minutes are a choice: a run that opens a page and goes on with it is over by then, or names its tab. A person who moves tabs in between can make a note point at another tab; then a command is stopped once too often, or goes on as it did before this requirement.

The commands that change a page are a closed list: `back`, `forward`, `reload`, `close`, `click`, `dblclick`, `check`, `uncheck`, `drag`, `hover`, `focus`, `mouse`, `press`, `fill`, `type`, `select`, `find`, `scroll`, `scrollintoview`, `highlight`, `set`, `js`, `upload`, `cookies set`, `cookies clear`, `storage` with `set`, `remove` or `clear`, `console` and `errors` with `--start` or `--clear`, and `tab unmark`. The others that take a target only read. `js` is in the list because its code may do anything. For `exec` the rule holds for each step.

#### Scenario: A page is opened behind what the person is looking at

- **WHEN** `open` or `tab new` runs without `--foreground`
- **THEN** no script activates Safari, raises a window or changes the current tab of the front window

##### Example: every way to open one

- **GIVEN** window 101 in front with its first tab shown, and window 202 behind it
- **WHEN** `open` runs with a new address alone, with `--new-tab`, with `--profile`, with `--window-id 202`, or with `--url`, and `tab new` with and without `--window-id 202`
- **THEN** no script contains `activate`, `set index` or `set current tab`
- **AND** where a tab was made, stdout is one line such as `--window-id 101 --tab-in-window 3`

##### Example: a new window

- **GIVEN** window 101 in front
- **WHEN** `open <url> --new-window` runs
- **THEN** the script reads the id of the front window, makes the new one, and puts the first one back in front

##### Example: open in another window

- **GIVEN** the second tab of window 202 shows the page, and window 101 is in front
- **WHEN** `open <page>` runs
- **THEN** that tab becomes the current one of window 202, and window 202 is not raised

#### Scenario: Only what a flag asks for can bring Safari forward

- **WHEN** a script of this program can activate Safari, raise a window or change a current tab
- **THEN** its place in the source is on a list that a test compares with the source

##### Example: the places in the source

- **GIVEN** the four files that have such scripts and how many each has
- **WHEN** another one is written anywhere in `Sources`
- **THEN** the test fails until it is added to the list with its reason

##### Example: an agent reads it in the help

- **GIVEN** `open`, `tab`, `tab focus` and `upload`
- **WHEN** their help is printed
- **THEN** the text of `--foreground`, or `--native` for `upload`, says that an agent should ask the person first

#### Scenario: A command that names no tab after a page was opened behind

- **WHEN** a command names no tab, and a page was opened in the background less than 30 minutes ago
- **THEN** one that changes the page fails and names the flags of that tab, and one that reads says which tab it reads

##### Example: one that changes the page

- **GIVEN** `open <url>` made tab 3 of window 101, whose first tab is shown
- **WHEN** `click`, `fill`, `js`, `reload`, `close` or `upload` runs without a target, or with `--profile` alone
- **THEN** it fails with `--window-id 101 --tab-in-window 3` and `--window 1` in its error, and no JavaScript is run

##### Example: one that names it

- **GIVEN** the same tab
- **WHEN** `reload` runs with `--window-id 101 --tab-in-window 2`, with `--window 1`, or with `--url`
- **THEN** it runs

##### Example: one that reads

- **GIVEN** the same tab
- **WHEN** `get url` runs without a target
- **THEN** it prints the address of the first tab, and stderr names the flags of the third

##### Example: when it does not count

- **GIVEN** no note, a note of half an hour ago, a noted tab that is the current one, one that is closed, one of another profile than `--profile`, or a later `--foreground` or `tab 2`
- **WHEN** `reload` runs without another target
- **THEN** it runs

##### Example: the steps of exec

- **GIVEN** the steps `click`, `js`, `press`, `storage local set`, `storage local get`, `get url`, `get text` and `documents`
- **WHEN** they run in the daemon
- **THEN** the first four count as changes, and the others as reads

## MODIFIED Requirements

### Requirement: Default non-interference

All safari-browser commands SHALL execute without interfering with the user's concurrent use of the computer. By default, commands MUST NOT:

1. Control the mouse cursor or simulate mouse events via System Events
2. Control the keyboard or simulate keystrokes via System Events
3. Display system dialogs, file choosers, or modal windows
4. Produce audible sounds (e.g., screenshot shutter)
5. Bring Safari or one of its windows to the front, or show another tab in the front window (requirement "What the person is looking at stays")

Commands that fulfill their purpose entirely through AppleScript `do JavaScript`, AppleScript `set URL`, or silent system utilities (e.g., `screencapture -x`) SHALL be classified as non-interfering.

#### Scenario: JS-based command does not interfere

- **WHEN** a user runs `safari-browser click "button.submit"` while typing in another application
- **THEN** the click is executed via JavaScript in Safari without moving the mouse cursor, stealing keyboard focus, or producing any sound, and the user's typing in the other application is uninterrupted

#### Scenario: Screenshot is silent

- **WHEN** a user runs `safari-browser screenshot /tmp/test.png`
- **THEN** the screenshot is captured using `screencapture -x` (silent mode) without producing the macOS shutter sound

#### Scenario: Channel monitor does not activate by default

- **WHEN** the safari-browser channel server starts without `SB_CHANNEL_MONITOR=1`
- **THEN** no periodic screenshots are taken and no VLM inference runs

### Requirement: Explicit opt-in for interfering operations

Commands that require Human Interface Device (HID) control, system dialogs, or other interfering behavior MUST require an explicit opt-in flag. The CLI MUST NOT perform interfering operations unless the user has passed the corresponding flag.

The following opt-in flags are defined:

| Flag | Permits |
|---|---|
| `--allow-hid` | Keyboard/mouse control via System Events; for `open --new-window --profile`, a press of Safari's menu that opens a window and brings it to the front |
| `--native` | Native file dialog interaction via System Events, with Safari in front |
| `--foreground` | Shows the page: its tab becomes the current one, its window is raised, and Safari comes to the front (`open`, `tab`) |
| `--mark-tab` / `--mark-tab-persist` | Wraps target tab title with the zero-width ownership marker — passively interfering when opted in. See `tab-ownership-marker` capability. |

A permission that was given in System Settings is not such a flag: it is given once and for the whole program, and says nothing about this call. Until #494 `upload` took the file dialog whenever Accessibility was granted.

Whoever gives one of these flags may be a program, and not the person at the screen. The help of `--foreground`, `--native` and `tab focus --foreground` SHALL say that an agent should ask the person first.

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
- **THEN** the command opens the native macOS file dialog and uses System Events keystroke to navigate to the file path

#### Scenario: PDF export requires --allow-hid

- **WHEN** a user runs `safari-browser pdf /tmp/page.pdf` without `--allow-hid`
- **THEN** the command exits with an error indicating that `--allow-hid` is required

### Requirement: Native file confirmation authorization

Initial Open/Save confirmation SHALL be a named exception within an authorized native file operation for the caller-specified path. The command SHALL emit its existing keyboard-control warning before GUI interaction. The initial confirmation SHALL locate one enabled button named Open, Upload, Save, 打開, 開啟, 上傳, or 儲存 among the file sheet’s direct buttons and split-group buttons, and record its title. It SHALL check that Safari is frontmost, the file sheet remains present, and no nested sheet is present. Missing, ambiguous, disabled, or unsupported-language buttons SHALL fail without confirmation. Lookup and dispatched-click errors SHALL propagate without a Return fallback or retry.

The file-dialog runner SHALL relay captured stderr after the subprocess finishes, including success, failure, and timeout. The trace SHALL escape terminal controls, be bounded to 4096 rendered scalars, and mark truncation. This is a record of attempted actions, not proof of their success or an announcement delivered before the button press; the separate keyboard-control warning remains the pre-interaction announcement.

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

1. What type of interference will occur (e.g., "keyboard control", "file dialog")
2. That the user's input devices will be temporarily unavailable

The warning MUST NOT be emitted to stdout (to avoid polluting command output).

#### Scenario: HID warning before keyboard control

- **WHEN** a user runs `safari-browser upload "input" /path/to/file --allow-hid`
- **THEN** before activating System Events, the command emits a warning to stderr: a message indicating HID keyboard control is active

#### Scenario: No warning for non-interfering commands

- **WHEN** a user runs `safari-browser click "button"` (non-interfering, JS-based)
- **THEN** no interference warning is emitted to stderr

### Requirement: Spatial interference gradient for focus-existing

When a command that was given `--foreground` (such as `open <url> --foreground`) needs to reveal an existing Safari tab that is not currently focused, the system SHALL classify the interference level based on the spatial relationship between the target tab and the currently frontmost Safari context. The classification SHALL map to concrete behavior according to the following gradient. This gradient is for a command that was given `--foreground`. Without the flag the requirement "What the person is looking at stays" of `non-interference` applies instead (#494).

| Spatial layer | Condition | Behavior | Interference classification |
|---------------|-----------|----------|----------------------------|
| 1. Already focused | Target is the current tab of the front window | No AppleScript action | Non-interfering |
| 2. Same window | Target is a background tab within the front window | `set current tab of window N to tab T` | Passively interfering, transitively authorized by the invoking command's semantics (no new opt-in flag required) |
| 3. Same Space | Target is in a different window sharing the caller's current macOS Space | Activate that window and, if needed, switch its current tab | Passively interfering; stderr warning SHALL be emitted |
| 4. Cross-Space | Target is in a window on a different macOS Space | Do NOT raise across Space; fall back to opening a new tab in the current Space | Non-interfering (the cross-Space target is left undisturbed) |

Space membership SHALL be detected via the CGWindow API (`kCGWindowWorkspace` or equivalent). If Space detection fails due to missing permissions, the system SHALL default to the same-Space behavior (layer 3, raise window) rather than introduce unauthorized cross-Space interference, and SHALL emit a stderr note that Space detection was unavailable.

Layer 4 has two exceptions. A match in the window in which the new tab would be made (the front window; with `--profile`, the front window of that profile) is not left alone: when it is in another Space, its tab SHALL be made the current one there, because a new tab would only be a second one next to it, the window and Safari SHALL NOT be raised, and stderr SHALL say so. This comes before layers 1 and 2: they are for a front window that is not known to be in another Space. A tab that is the current one there already needs no script, and stderr says the same. With `--profile` the new tab of layer 4 is made in the front window of that profile, wherever it is (#360).

This gradient SHALL apply uniformly to every command that performs focus-existing, not only `open`.

#### Scenario: Layer 1 — target already focused is a no-op

- **WHEN** user runs `safari-browser open https://example.com/ --foreground` and the front window, which is not in another Space, has its current tab at `https://example.com/`
- **THEN** the system SHALL NOT issue any AppleScript navigation or window-activation command
- **AND** stdout/stderr SHALL contain no interference warnings

#### Scenario: Layer 2 — same-window tab switch is passive and silent

- **WHEN** user runs `safari-browser open https://b.example/ --foreground` and the front window, which is not in another Space, has two tabs (`a.example` current, `b.example` background)
- **THEN** the system SHALL switch the front window's current tab to the `b.example` tab
- **AND** SHALL NOT emit a stderr interference warning
- **AND** the user's typing in other applications SHALL NOT be disrupted

#### Scenario: Layer 3 — cross-window raise emits stderr warning

- **WHEN** `--foreground` is given, the target tab exists in window 2 and window 1 is currently frontmost, both in the same Space
- **THEN** the system SHALL activate window 2 (bringing it to front)
- **AND** SHALL switch window 2's current tab to the target tab if the target is not already current within window 2
- **AND** stderr SHALL contain a warning mentioning that a background window was raised

#### Scenario: Layer 4 — cross-Space target triggers new-tab fallback

- **WHEN** `--foreground` is given and the target tab exists in window 3 which is on macOS Space B
- **AND** the caller's current context is on Space A
- **AND** CGWindow API successfully reports the window is on Space B
- **THEN** the system SHALL NOT raise window 3 or switch Space
- **AND** SHALL open a new tab in the front window of Space A navigated to the target URL
- **AND** stderr SHALL contain a note indicating an existing tab exists on another Space and was left undisturbed

#### Scenario: Space detection failure falls back to layer 3

- **WHEN** the CGWindow API call to determine a window's Space membership fails (e.g., screen recording permission denied)
- **AND** a focus-existing operation needs to classify a cross-window target
- **THEN** the system SHALL proceed as if the target is in the same Space (layer 3: raise window)
- **AND** stderr SHALL contain a note indicating Space detection was unavailable and suggesting the screen recording permission

#### Scenario: Gradient applies to any focus-existing invocation

- **WHEN** a future command beyond `open` invokes focus-existing semantics with `--foreground` (e.g., a hypothetical `focus` subcommand)
- **THEN** its interference classification SHALL follow the same spatial gradient defined here
- **AND** SHALL NOT redefine the gradient behavior locally
