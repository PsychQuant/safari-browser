# non-interference Specification

## Purpose

Cross-cutting design principle ensuring all safari-browser commands default to non-interference — users can do other things on their computer simultaneously without disruption. HID control, system dialogs, and other interfering operations require explicit opt-in.

## Requirements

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

---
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

---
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

---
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

---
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

---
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

---
### Requirement: Screenshot Accessibility path remains non-interfering for background windows

When the screenshot command resolves a target via `--url`, `--tab`, or `--document` to a non-frontmost window and Accessibility permission is granted, the system SHALL classify the capture as non-interfering: it SHALL NOT raise the target window, SHALL NOT switch the active Space, SHALL NOT produce a shutter sound, and SHALL NOT emit an interference warning to stderr.

#### Scenario: Background-window screenshot is fully non-interfering

- **WHEN** the user is typing in a non-Safari application
- **AND** user runs `safari-browser screenshot --url plaud /tmp/plaud.png` while the plaud window is a Safari background window
- **AND** Accessibility permission is granted
- **THEN** the screenshot SHALL be captured silently, by the number of the window (`screencapture -x -l`)
- **AND** the user's typing in the other application SHALL be uninterrupted
- **AND** no window SHALL be raised, focused, or moved between Spaces
- **AND** no stderr warning SHALL be emitted

##### Example: no sound

- **GIVEN** a window that was found and has the window number 4242
- **WHEN** it is captured
- **THEN** the first argument of `screencapture` is `-x`, which makes no sound

---
### Requirement: Spatial interference gradient for focus-existing

When a command that was given `--foreground` (such as `open <url> --foreground`) needs to reveal an existing Safari tab that is not currently focused, the system SHALL classify the interference level based on the spatial relationship between the target tab and the currently frontmost Safari context. The classification SHALL map to concrete behavior according to the following gradient. This gradient is for a command that was given `--foreground`. Without the flag the requirement "What the person is looking at stays" of `non-interference` applies instead (#494).

| Spatial layer | Condition | Behavior | Interference classification |
|---------------|-----------|----------|----------------------------|
| 1. Already focused | Target is the current tab of the front window | One AppleScript: check that the tab still shows the requested URL, then bring Safari to the front; another app can cover it | Asked for by `--foreground` |
| 2. Same window | Target is a background tab within the front window | One AppleScript: the same check, then `set current tab of window id <id>`, then bring Safari to the front | Asked for by `--foreground` |
| 3. Same Space | Target is in a different window sharing the caller's current macOS Space | One AppleScript that names the window by its id: the same check, switch its current tab if needed, raise the window and activate Safari | Passively interfering; stderr warning SHALL be emitted |
| 4. Cross-Space | Target is in a window on a different macOS Space | Do NOT raise across Space; fall back to opening a new tab in the front window (of the profile, with `--profile`), as `human-emulation` says | Non-interfering (the cross-Space target is left undisturbed) |

Which Space a window is in, and what follows when that is not known, SHALL be as the requirement "Spatial interaction gradient" of `human-emulation` says (#473).

Layer 4 has one exception: the window in which the new tab would be made (the front window; with `--profile`, the front window of that profile, #360) is in another Space as well. A new tab would not be in this Space either, and only be a second one. So none SHALL be made: the tab that was found, that of this window before one of another, SHALL be made the current one of its window, the window and Safari SHALL NOT be raised, and stderr SHALL say in which window the page is and that it is in another Space. This comes before layers 1 and 2: they are for a front window that is not known to be in another Space. A tab that is the current one there already needs no script, and stderr says the same. When it is not known in which Space that window is, the new tab SHALL be made there, and stderr SHALL say that it could not tell.

This gradient SHALL apply uniformly to every command that performs focus-existing, not only `open`.

#### Scenario: Layer 1 — target already focused brings Safari forward

- **WHEN** user runs `safari-browser open https://example.com/ --foreground` and the front window, which is not in another Space, has its current tab at `https://example.com/`
- **THEN** the system SHALL NOT navigate or make a tab, and SHALL bring Safari to the front
- **AND** stderr SHALL contain no interference warning

#### Scenario: Layer 2 — same-window tab switch is silent

- **WHEN** user runs `safari-browser open https://b.example/ --foreground` and the front window, which is not in another Space, has two tabs (`a.example` current, `b.example` background)
- **THEN** the system SHALL switch the front window's current tab to the `b.example` tab and bring Safari to the front
- **AND** SHALL NOT emit a stderr interference warning

#### Scenario: Layer 3 — cross-window raise emits stderr warning

- **WHEN** `--foreground` is given, the target tab exists in window 2 and window 1 is currently frontmost, both in the same Space
- **THEN** the system SHALL activate window 2 (bringing it to front)
- **AND** SHALL switch window 2's current tab to the target tab if the target is not already current within window 2
- **AND** stderr SHALL contain a warning mentioning that a background window was raised

#### Scenario: Layer 4 — cross-Space target triggers new-tab fallback

- **WHEN** `--foreground` is given and the target tab exists in window 3 which is on macOS Space B
- **AND** the caller's current context and the front window are on Space A
- **AND** the window server reports that the window is on Space B
- **THEN** the system SHALL NOT raise window 3 or switch Space
- **AND** SHALL open a new tab in the front window of Space A navigated to the target URL
- **AND** stderr SHALL contain a note indicating an existing tab exists on another Space and was left undisturbed

#### Scenario: Space detection failure falls back to layer 3

- **WHEN** the window server does not say in which Space the window is
- **AND** a focus-existing operation needs to classify a cross-window target
- **THEN** the system SHALL proceed as if the target is in the same Space (layer 3: raise window)
- **AND** stderr SHALL contain a note indicating Space detection was unavailable. No permission would change that, so it names none

#### Scenario: Gradient applies to any focus-existing invocation

- **WHEN** a future command beyond `open` invokes focus-existing semantics with `--foreground` (e.g., a hypothetical `focus` subcommand)
- **THEN** its interference classification SHALL follow the same spatial gradient defined here
- **AND** SHALL NOT redefine the gradient behavior locally

##### Example: gradient actions by window id

Safari's windows, front to back: window 1 has id 4711 and tabs `https://home.example/1`, `https://home.example/2`, `https://home.example/3`; window 2 has id 5822 and tabs `https://work.example/a1`, `https://work.example/a2`; window 3 has id 6933 and the tab `https://work.example/b1`. Tab 1 is the current tab of each window. Window 1 is the front window.

With `--foreground`:

| Target tab | Layer | Tab made current | Window raised | Warning on stderr |
| --- | --- | --- | --- | --- |
| tab 1 of window id 4711 | 1 | no | window id 4711, which is in front already | no |
| tab 3 of window id 4711 | 2 | tab 3 of window id 4711 | window id 4711, which is in front already | no |
| tab 2 of window id 5822, same Space | 3 | tab 2 of window id 5822 | window id 5822 | yes |
| tab 1 of window id 6933, another Space | 4 | no | no | a note; a new tab opens in the front window |
| tab 2 of window id 5822, which shows another URL when the AppleScript runs | 3 | no | no | the command fails with a target-changed error |

---
### Requirement: Daemon process is passively interfering and user-terminable

When the user opts into daemon mode, the resulting long-running `safari-browser` daemon process SHALL be classified as "passively interfering" — the daemon MUST NOT control HID input, MUST NOT open system dialogs, MUST NOT emit sounds, and MUST NOT steal window focus. The user MUST be able to terminate the daemon at any time through at least two mechanisms: (a) running `safari-browser daemon stop`, and (b) waiting out the idle timeout defined in the `persistent-daemon` capability.

#### Scenario: Daemon does not steal focus on startup

- **WHEN** the user runs `safari-browser daemon start` from a Terminal while working in another application
- **THEN** no window or dialog comes to the foreground and the user's current application retains focus

#### Scenario: Explicit stop terminates daemon immediately

- **WHEN** the user runs `safari-browser daemon stop` while a daemon is running
- **THEN** the daemon process exits within 5 seconds, removes its socket and pid files, and further CLI invocations without `--daemon` behave identically to pre-daemon state

#### Scenario: Idle timeout terminates daemon without user action

- **WHEN** no request reaches the daemon for the configured idle timeout duration
- **THEN** the daemon exits on its own, restoring the non-interference default state automatically


<!-- @trace
source: persistent-daemon
updated: 2026-04-25
code:
-->

---
### Requirement: Daemon mode does not lower the default non-interference guarantees

Enabling daemon mode MUST NOT cause any individual command to perform a more interfering action than the same command would perform in stateless mode. Specifically, daemon mode MUST NOT: cache stale window state that causes the daemon to raise a window the user has since backgrounded, skip the spatial-gradient layering defined in the `human-emulation` capability, or perform any pre-emptive tab activation in the absence of an explicit command.

#### Scenario: Daemon respects Layer 1 noop

- **WHEN** daemon mode is enabled and a command without `--foreground` targets the tab that is already the front tab of the front window
- **THEN** the daemon performs the same noop as the stateless path — no `activate window` AppleScript is issued

##### Example: steps on the tab in front

- **GIVEN** the first tab of window 101 is the current one of the front window
- **WHEN** `get url`, `js`, `click` and `documents` run as steps in the daemon, without a target, with `--window 1`, with `--window-id 101`, and with `--url`
- **THEN** no script contains `activate`, `set index` or `set current tab`

---
### Requirement: Cached-PDF commands are non-interfering and send no request

`pdf-cache list` and `pdf-cache get` SHALL be classified as **Non-interfering**. They read files from disk read-only and write only the destination file the caller named. They do not control input devices, display system dialogs, produce sound, steal window focus, or require Safari to be running. `get` with a tab-targeting flag performs one passive read of the target tab's URL through the existing target resolution.

They SHALL NOT send any network request from the user's machine to a publisher or any other host. This is the reason the command exists: a page-level or script-level request to a publisher can be judged automated traffic, and reading the copy Safari already holds cannot.

The commands read a long-term record of what the user viewed (every PDF Safari has cached, across sites). Their data sensitivity SHALL be recorded alongside the interference class, `list` SHALL apply a default result limit, and `get` SHALL act only on an explicit selection.

#### Scenario: retrieval during unrelated activity

- **WHEN** `safari-browser pdf-cache get out.pdf --key 0123abcd` runs while the user is typing in another application
- **THEN** the command completes without moving the cursor, changing window focus, showing a dialog, or producing sound

#### Scenario: no request leaves the machine

- **WHEN** any `pdf-cache` command runs
- **THEN** no network connection is opened by the command

---
### Requirement: Local data query commands are non-interfering

The `history`, `bookmarks`, `cloud-tabs`, and `downloads` commands SHALL be classified as **Non-interfering** under the conformance classification for new commands.

These commands read Safari sources through read-only access, then query in-memory SQLite snapshots or decode plist bytes in memory. SQLite may participate in normal read locks and WAL index maintenance, but source data content is not written. They do not control input devices, do not display system dialogs, do not produce sound, do not steal window focus, and do not require Safari to be running. They are therefore non-interfering under the existing definition, and SHALL NOT require an opt-in flag.

Requiring Full Disk Access does not change this classification. Interference level describes what a command does to the user's concurrent activity; it does not describe what permission the command needs.

#### Scenario: Local data query runs during unrelated user activity

- **WHEN** a user runs `safari-browser history --search example` while typing in another application
- **THEN** the command queries its in-memory history snapshot and prints results without moving the cursor, changing window focus, producing sound, or interrupting the user's typing

#### Scenario: Local data query does not launch Safari

- **WHEN** a user runs `safari-browser downloads` while Safari is not running
- **THEN** the command completes without launching Safari and without bringing any window to the foreground

---
### Requirement: Data sensitivity is recorded separately from interference level

The system SHALL record, for each command that reads local Safari data, that its output exposes a broader scope of user data than commands which operate on the live browser.

Commands that operate on the live browser expose only what the user currently has open. The `history` and `downloads` commands expose a long-term record of user behavior across time. This distinction is orthogonal to interference level: a command can be fully non-interfering and still expose sensitive data.

New commands that read persisted user data SHALL state their data sensitivity alongside their interference classification, so that default output limits and documentation can be set deliberately rather than by analogy to live-browser commands.

#### Scenario: New persisted-data command declares sensitivity

- **WHEN** a developer proposes a new command that reads a persisted Safari data file
- **THEN** the proposal states both the interference level and whether the command exposes a long-term behavioral record, and sets a default output limit accordingly

#### Scenario: Behavioral-record commands carry a default limit

- **WHEN** a command exposes a long-term behavioral record
- **THEN** it applies a default result limit so that an unqualified invocation does not dump the entire record

---
### Requirement: The non-interfering definition covers read-only local file access

The conformance classification for new commands SHALL treat reading a file from disk,
without writing to it and without any HID, dialog, sound, or focus effect, as
**Non-interfering**.

The existing definition enumerates "JS, AppleScript property access, or silent utilities",
which names the mechanisms that existed before any command read the filesystem. A command
that reads a file is non-interfering for the same reason those are: it does nothing the
user can perceive while they work. Leaving the definition unamended would classify these
four commands by assertion while giving the next filesystem-reading command no rule to
apply.

Requiring a permission does not affect the classification. Interference level describes
what a command does to the user's concurrent activity, not what it needs permission to do.

#### Scenario: A new file-reading command is classified from the definition

- **WHEN** a developer proposes a command that reads a file under `~/Library/` and neither
  writes to it nor touches input devices, dialogs, sound, or window focus
- **THEN** the classification table yields **Non-interfering** directly, with no opt-in flag,
  and the developer states the command's data sensitivity separately

---
### Requirement: Self-update is non-interfering and contacts only GitHub

The `self-update` command, with or without `--check`, SHALL be classified as **Non-interfering** under the conformance classification for new commands. It SHALL NOT drive Safari, control input devices, display system dialogs, produce sound, or change window focus. Its network requests SHALL go only to `api.github.com` for the release lookup and to the release asset URLs under `github.com/PsychQuant/safari-browser/releases/download/` (including GitHub's own redirect to its asset storage), and SHALL carry no user data beyond HTTP request metadata. Writing the CLI's own binary does not change this classification; it is recorded here so the network and self-write behaviour are explicit rather than implied.

#### Scenario: Self-update during unrelated user activity

- **WHEN** a user runs `safari-browser self-update` while typing in another application
- **THEN** the command SHALL complete without moving the cursor, changing window focus, producing sound, or launching Safari

<!-- @trace
source: add-self-update-command
updated: 2026-10-31
code:
  - openspec
  - .spectra.yaml
-->

---
### Requirement: save-pdf is non-interfering and sends no request of its own

`save-pdf` SHALL be classified as **Non-interfering**. It evaluates JavaScript in the targeted tab and writes only the destination file the caller named. It SHALL NOT control input devices, display system dialogs, produce sound, switch tabs, or change window focus, and SHALL work on a background tab. It SHALL NOT need Accessibility permission or Full Disk Access, and SHALL NOT open Safari's own folders unless the caller names a destination in one.

The in-page read SHALL NOT itself send a request for the document: `only-if-cached` fails instead of reaching the network. Without `--allow-service-worker`, save-pdf SHALL NOT read a tab a service worker controls: it fails before the fetch, so neither the site nor its service worker sees a read. That check runs in the tab's own JavaScript: a script of the same origin that redefines `navigator.serviceWorker` can make a controlled tab look uncontrolled: the read is then sent without the flag, and when WebKit does not hold the document it still reaches the service worker that actually controls the tab. A request the browser makes on its own to check whether a service worker's script has changed is not a read of the document, and the scenarios below that say the server log gains no entry do not count it. With the flag the read is sent the same way and checked afterwards, as the save-pdf specification states; when WebKit no longer holds the document (it was dropped, or the page changed its address), the read reaches the service worker like any fetch of the page, and the service worker can answer it from the network. Besides that case, there is one more exception, which the page cannot prevent because it cannot read the policy beforehand: when the document's Content-Security-Policy blocks the fetch and names a report endpoint, the browser itself posts a violation report containing the address. The command is recorded as JavaScript-evaluating, which `pdf-cache` is not.

#### Scenario: saving from a background tab

- **WHEN** `safari-browser save-pdf out.pdf --url "example.org/a.pdf"` targets a tab that is not the current tab of its window
- **THEN** the file is written and the window's current tab and the frontmost application are unchanged

#### Scenario: no Full Disk Access

- **WHEN** the process cannot read Safari's cache folder and the destination is elsewhere
- **THEN** the file is written, and that folder was not opened

#### Scenario: no request during the read

- **WHEN** `save-pdf` runs against a local server that logs requests, the document has no policy naming a report endpoint, and either no service worker controls the tab, or one does and `--allow-service-worker` is not given, or the flag is given and WebKit holds the document
- **THEN** the log gains no entry during the read

#### Scenario: a page a service worker controls, without the flag

- **WHEN** a service worker controls the targeted PDF tab and `--allow-service-worker` is not given
- **THEN** the command fails before the read, and during it the server log gains no entry and the service worker records no fetch event, whether or not WebKit holds the document

##### Example: a controlled PDF tab refused with no request

- **GIVEN** a local server that logs requests, and a service worker that answers every fetch from the network and reports each fetch event to that server, controlling a tab that displays a PDF served with `Cache-Control: no-store`, once as loaded and once after `history.replaceState` changed its address to a URL that was never loaded
- **WHEN** `save-pdf` reads the tab without `--allow-service-worker` in each state
- **THEN** each read fails with the service-worker error and the server log gains no entry during it

#### Scenario: a page a service worker controls, with the flag

- **WHEN** a service worker controls the targeted PDF tab, `--allow-service-worker` is given, and the service worker does not handle the read
- **THEN** the file is written and, during the read, the server log gains no entry and the service worker records no fetch event

##### Example: a controlled PDF tab read with no request

- **GIVEN** a local server that logs requests, and a service worker that answers every fetch from the network and reports each fetch event to that server, controlling a tab that displays a PDF served with `Cache-Control: no-store`
- **WHEN** `save-pdf` reads the tab with `--allow-service-worker`
- **THEN** the file is written and the server log gains no entry during the read

#### Scenario: a page a service worker controls whose document is not held

- **WHEN** a service worker controls the targeted tab, WebKit does not hold the document at the tab's address, and `--allow-service-worker` is given
- **THEN** the read reaches the service worker, and the server can receive a request from it

##### Example: a controlled PDF tab whose document is not held

- **GIVEN** a local server that logs requests, and a service worker that answers every fetch from the network, controlling a PDF tab whose address was changed with `history.replaceState` to a URL that was never loaded
- **WHEN** `save-pdf` reads the tab with `--allow-service-worker`
- **THEN** the server log gains a request for that URL during the read, the read fails with the HTTP 404 error, and no file is written

---
### Requirement: What the person is looking at stays

Unless a flag in the table of "Explicit opt-in for interfering operations" asks for it, a command SHALL NOT activate Safari, SHALL NOT raise a window, and SHALL NOT put another tab in place of the current one of Safari's front window. This comes before `human-emulation` where the two disagree (#494).

Three commands change what the front window shows because that is all they are for, and this is a closed list: `tab <N>` for that window, `tab focus` with a target in that window, and `close` for its current tab. They still SHALL NOT activate Safari or raise a window. `open --replace-tab`, `open` with a flag that names the current tab of that window, and every command that acts on that tab without a target change its page, not which tab is shown.

A new tab SHALL be made behind the current one. `open` SHALL find a tab that shows the page already: in a window that is not the front one it SHALL be made the current tab there, and the window SHALL stay where it is; in the front window nothing SHALL be switched. For a new window Safari gives no way to make it behind the others; the window that was in front SHALL be put back in front after it. When Safari gives that window no id, it cannot be named and is not put back, and stderr SHALL say that the new window is in front of it. It SHALL NOT be put back either when it was closed meanwhile, or when it is minimized, because Safari would bring it back to the screen (#509). In these cases, and when Safari had no window before, the new page is the one in front in Safari: stderr SHALL say that, and SHALL NOT call it a page in the background nor advise `--foreground` (#542). Which window a person sees besides the front one, on another display for example, is not known, and does not count.

`open` and `tab new` SHALL print the flags that name the tab, `--window-id <id> --tab-in-window <n>`, as the one line of stdout, and nothing else there, also with `--foreground` and for a window opened through Safari's menu; what happened is said on stderr. The place SHALL be asked of the tab that was made, not of the current tab, which is the person's. `open` prints nothing on stdout when a flag named the tab that it navigated, nor with `--replace-tab`, which names the current one. When Safari gives a new window no id, or when more than one window is new because another one was opened at the same time, `open --new-window` prints nothing there and SHALL say on stderr that it is not known which tab it is and that later commands are not stopped because of it. A page that was noted before stays noted, unless `--foreground` was given. A new tab in a window that has no id SHALL fail before it is made: nothing could name it.

A text of the CLI that advises one of these SHALL say that an agent should ask the person first. This is a closed list: `--foreground`, `--native` of `upload`, `--allow-hid` of `upload`, `pdf` and `open`, `tab focus`, and `tab <N>`. It is about help, errors, warnings and notes; a text that only says that such a flag was not given, or which flags exclude each other, advises nothing.

A command that names no tab acts on the current tab of the front window, or of the first window of the profile when only `--profile` is given. After `open` or `tab new` put a page behind it, that is the page of the person. So those two commands SHALL leave a note of the tab in a file of the user, with the window id, the position and the time, and nothing about the page; a later one in the same window replaces it. An `open` that navigated a tab that a flag named leaves none: whoever ran it has named the tab and can name it again. Notes that two commands write at the same moment SHALL both be kept, and when a note cannot be written `open` and `tab new` SHALL say so on stderr, because later commands are then not stopped. While such a note is less than 30 minutes old:

- a command that changes a page SHALL fail before it sends anything to the page, when it names no tab, unless Safari says that the current tab it would act on is the one that was opened last. No answer from Safari is not such a statement. When Safari says that it has no window, or that the front one (with `--profile`, the first one of the profile) has no tab, the command SHALL go on, without the line for a command that reads: there is no page of anyone, `open --replace-tab` makes a window, and the others say what is missing. The error SHALL name the flags of that tab, or say that it was closed, and say that `--window 1` means the tab in front. A step of `exec` that is stopped in the daemon SHALL have this text as its message, and the code `tabNotNamed`;
- a command that only reads SHALL go on, and say on stderr which tab it reads and the flags of the noted one.

`--profile` alone names no tab. With it, only a tab that was opened in a window of that profile counts. `--foreground`, and `tab <N>` without a target and without `--profile`, chose what the front window shows, and so did `open --new-window --profile <name> --allow-hid`, whose window Safari puts in front. After one of them the note of that window SHALL be dropped, and the notes of the other windows SHALL count for a command with `--profile` only: in those windows nothing was chosen. When the id of the front window is not known, no note is dropped, and all of them count with `--profile` only. A page that `--foreground` found in the front window of another Space is not in front, and is noted. After `close`, the note of that window SHALL name the place that its tab has now, or say that the tab was closed. Whether the noted tab is still there is not asked: a person who closed it has the tab in front to themselves all the same. Without a note Safari SHALL NOT be asked anything. The 30 minutes are a choice: a run that opens a page and goes on with it is over by then, or names its tab. A person who moves tabs in between can make a note point at another tab; then a command is stopped once too often, or goes on when the tab that the person moved to that place is shown.

The commands that change a page are a closed list: `back`, `forward`, `reload`, `close`, `click`, `dblclick`, `check`, `uncheck`, `drag`, `hover`, `focus`, `mouse`, `press`, `fill`, `type`, `select`, `find`, `scroll`, `scrollintoview`, `highlight`, `set`, `js`, `wait --js`, `open --replace-tab`, `screenshot --full`, `upload`, `cookies set`, `cookies clear`, `storage` with `set`, `remove` or `clear`, `console` and `errors` with `--start` or `--clear`, and `tab unmark`. The others that take a target only read. `js` and `wait --js` are in the list because their code may do anything, and `screenshot --full` because it scrolls the page and changes the size of its window for a moment. `dialog dismiss` takes no target of this kind and SHALL NOT be stopped: it presses the button that the caller names, in a dialog that keeps the page from being used. For `exec` the rule holds for each step, and with `--mark-tab` for the whole run before the marker is written, because the marker changes the title.

#### Scenario: A page is opened behind what the person is looking at

- **WHEN** `open` or `tab new` runs without `--foreground`
- **THEN** no script activates Safari, raises a window or changes the current tab of the front window

##### Example: every way to open one

- **GIVEN** window 101 in front with its first tab shown, and window 202 behind it
- **WHEN** `open` runs with a new address alone, with `--new-tab`, with `--profile`, with `--window-id 202`, or with `--url`, and `tab new` with and without `--window-id 202`
- **THEN** no script contains `activate`, `set index` or `set current tab`
- **AND** where a tab was made, stdout is one line such as `--window-id 101 --tab-in-window 3`

##### Example: the place that is printed

- **GIVEN** the script of a new tab in window 202, in the front window, or in window 2
- **WHEN** it has made the tab
- **THEN** it reads the index of that tab, not of the current one, and returns it with the id of the window

##### Example: a new window

- **GIVEN** window 101 in front
- **WHEN** `open <url> --new-window` runs
- **THEN** the script reads the id of the front window, makes the new one, and puts the first one back in front
- **AND** it answers with the window that was not there before, wherever Safari lists it

##### Example: the window in front has no id

- **GIVEN** a Safari that answers `missing value` for the id of the window in front
- **WHEN** `open <url> --new-window` makes window 300
- **THEN** stdout is `--window-id 300 --tab-in-window 1`, and stderr says that the new window is in front of the other one

##### Example: the window in front is gone or minimized

- **GIVEN** window 101 in front
- **WHEN** `open <url> --new-window` makes window 300, and window 101 was closed meanwhile or is minimized
- **THEN** the command succeeds with `--window-id 300 --tab-in-window 1`, stderr says that the page is the one in front in Safari, and window 101 is not brought back

##### Example: two windows are new

- **GIVEN** window 101 in front
- **WHEN** `open <url> --new-window` makes a window while the person opens another one
- **THEN** stdout is empty, and stderr says that it is not known which tab it is

##### Example: the new page is the one in front

- **GIVEN** a Safari without a window, or one that answers `missing value` for the id of the window in front
- **WHEN** `open <url>`, `tab new` or `open <url> --new-window` makes window 300 in the first, or `open <url> --new-window` in the second
- **THEN** stdout is `--window-id 300 --tab-in-window 1`, and stderr says that the page is the one in front in Safari, without `in the background` and without `--foreground`
- **AND** the tab is noted, because the person can go to another page before the next command

##### Example: a window without an id

- **GIVEN** a Safari that answers `missing value` for the id of a window
- **WHEN** `open <url> --new-window` makes that window, or `open <url>` or `tab new` would make a tab in it
- **THEN** the first ends without an error, prints nothing on stdout, and says on stderr that later commands are not stopped because of this page; the others fail and no tab is made

##### Example: open in another window

- **GIVEN** the second tab of window 202 shows the page, and window 101 is in front
- **WHEN** `open <page>` runs
- **THEN** that tab becomes the current one of window 202, and window 202 is not raised

#### Scenario: Only what a flag asks for can bring Safari forward

- **WHEN** a script of this program can activate Safari, raise a window or change a current tab
- **THEN** its place in the source is on a list that a test compares with the source

##### Example: the places in the source

- **GIVEN** the files that have such scripts, or hand on whether something is shown, and how many each has
- **WHEN** another one is written anywhere in `Sources`
- **THEN** the test fails until it is added to the list with its reason

##### Example: an agent reads it in the help

- **GIVEN** `open`, `tab`, `tab focus`, `upload` and `pdf`
- **WHEN** their help is printed
- **THEN** the entry of each of `--foreground`, `--native` and `--allow-hid` says that an agent should ask the person first

##### Example: a hint names the flag

- **GIVEN** a new address, a page in another tab of the front window, and one in a window behind it
- **WHEN** `open` runs for each without `--foreground`
- **THEN** stderr names `--foreground` and says that an agent should ask the person first

##### Example: other hints

- **GIVEN** `open --new-window --profile Work` without `--allow-hid`, `pdf` without it, a file of 11 MB for `upload`, a script that ran out of time in a background tab, one that read no text there, a screenshot of a background tab, and one whose crop failed
- **WHEN** the error or the warning is printed
- **THEN** it names the flag or the command that it advises, and says that an agent should ask the person first

#### Scenario: A command that names no tab after a page was opened behind

- **WHEN** a command names no tab, and a page was opened in the background less than 30 minutes ago
- **THEN** one that changes the page fails and names the flags of that tab, and one that reads says which tab it reads

##### Example: one that changes the page

- **GIVEN** `open <url>` made tab 3 of window 101, whose first tab is shown
- **WHEN** a command of the closed list runs without a target, or with `--profile` alone, `open <other> --replace-tab` and `wait --js` included
- **THEN** it fails with `--window-id 101 --tab-in-window 3` and `--window 1` in its error, and no JavaScript is run
- **AND** `screenshot --full` fails so too, and `screenshot` alone does not

##### Example: one that names it

- **GIVEN** the same tab
- **WHEN** `reload` runs with `--window-id 101 --tab-in-window 2`, with `--window 1`, or with `--url`
- **THEN** it runs

##### Example: one that reads

- **GIVEN** the same tab
- **WHEN** `get url` runs without a target
- **THEN** it prints the address of the first tab, and stderr names the flags of the third

##### Example: when it does not count

- **GIVEN** no note, a note of half an hour ago, a noted tab that is the current one, one of another profile than `--profile`, or a later `--foreground` of `open`, `tab focus` or `tab 2`, or `tab 2` without it, also when the page was opened in another window
- **WHEN** `reload` runs without another target
- **THEN** it runs

##### Example: no window is open any more

- **GIVEN** `open <url>` put a page behind the one in front, and then every window was closed
- **WHEN** `reload`, `get url` and `open <url> --replace-tab` run without a target
- **THEN** the first two say that Safari has no window, and the third makes one
- **AND** with `--profile Work`, when the first window of that profile has no tab, `reload` is not stopped because of the page

##### Example: what does not let it go on

- **GIVEN** `open <url>` made or found tab 3 of window 101, whose first tab is shown

| Before `reload` without a target | It fails and names |
| -------------------------------- | ------------------ |
| Safari does not say which tab is in front | tab 3 |
| the page in front was itself used by an earlier `open` | tab 3 |
| `tab 1 --profile Work`, for another window | tab 3 |
| `open` found the page in tab 1 of window 202, and tab 1 of window 101 is shown | tab 1 of window 202 |
| `open --foreground --profile` found the page in tab 2 of window 101, which is in another Space | tab 2 of window 101 |
| the page was opened in window 202 of the profile Work, then `tab 2`, or `open --foreground` in window 101; `reload --profile Work` | tab 2 of window 202 |
| `close` of tab 2, whichever tab is shown after it | tab 2, its place now |
| `close` of tab 3, whichever tab is shown after it | no tab: it was closed |

##### Example: a window through the menu

- **GIVEN** the note of tab 3 of window 101
- **WHEN** `open <url> --new-window --profile Work --allow-hid` opens window 300 through Safari's menu
- **THEN** stdout is `--window-id 300 --tab-in-window 1`, and the note of window 101 counts with `--profile` only

##### Example: two that open at once

- **GIVEN** 40 commands that each open a page in a window of its own
- **WHEN** they write their notes at the same moment
- **THEN** all 40 notes are there

##### Example: the note cannot be written

- **GIVEN** a folder in which the note cannot be written
- **WHEN** `open <url>` runs
- **THEN** it ends without an error, prints the flags, and says on stderr that later commands are not stopped

##### Example: the steps of exec

- **GIVEN** the steps `click`, `js`, `press`, `storage local set get b`, `storage local remove get`, `storage local get set`, `get url`, `get text` and `documents`, without a target
- **WHEN** they run in the daemon after that `open`
- **THEN** the first five fail with the flags of the tab in their message and no JavaScript is run, the next three run and say which tab they read, and `documents` runs
- **AND** with `--mark-tab-persist` the run fails before a title is changed
