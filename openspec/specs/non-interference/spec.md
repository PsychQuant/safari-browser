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
5. Steal window focus or bring Safari to the foreground (unless the command's purpose requires Safari to be visible, such as `open --new-window`)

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
| `--native` | Native file dialog interaction via System Events |
| `--mark-tab` / `--mark-tab-persist` | Wraps target tab title with the zero-width ownership marker — passively interfering when opted in. See `tab-ownership-marker` capability. |

Future commands that introduce new categories of interference MUST define a new opt-in flag or reuse an existing one if the interference category matches.

#### Exception: `upload`'s native path under an Accessibility grant

This is a **single named exception**, not a general rule. It applies to `upload` and to no other command. Any other command that wants to substitute a system grant for a flag MUST amend this spec first — "`upload` already does it" is not an argument that carries.

**What is exempted.** When the macOS Accessibility grant is present, `upload` MAY take its native path with no flag. That path is a composite, and the exemption covers the whole of it: opening the file chooser, and driving it with System Events keystrokes. Both are interference under the `MUST NOT` above; the exemption names them together because they are not separable in this path — the chooser is what the keystrokes navigate.

**Conditions.** The exemption holds only while all of these hold:

1. `upload` emits the `Interference warning on stderr` required below, on the native path, before the interference begins.
2. A caller without the grant still gets a non-interfering path for the ordinary case — JS DataTransfer, which handles files up to its 10 MB cap.
3. Explicit `--native` / `--allow-hid` continue to work regardless of the grant. The exemption adds a way to authorize; it does not remove the existing one.

**Where condition 2 stops.** Above 10 MB the JS path cannot do the job, so a caller without the grant does not get a slower upload — they get a failed one. For files over the cap the command is genuinely unavailable without either the grant or an explicit flag. That is a real hole in the "degrades rather than breaks" story, and it is written down rather than smoothed over.

**What this trades away, stated plainly.** A TCC grant is given once, to the whole CLI, in System Settings. A flag is given per invocation. Treating the first as consent for the second is not an identity — a user who granted Accessibility so that `screenshot` could resolve windows did not thereby ask `upload` to take their keyboard. The exemption buys a materially better default and pays for it with that gap. Condition 1 is what keeps the gap visible: the user is told, every time, at the moment it happens.

`pdf` does **not** use this exemption — it hard-fails without `--allow-hid`, even with Accessibility granted.

> **Provenance.** This documents behavior that shipped in `7e6062a` (change `clipboard-path-input`, #14) without a corresponding spec delta. That change listed `non-interference` in its Impact but characterized the effect as "鍵盤控制時間大幅縮短" — shorter keyboard control — rather than as a change to *what triggers* the interference. The conflict with the `MUST NOT` above went unrecorded until #104. It is written down here as a deliberate, narrow exemption with its cost, rather than left as drift or generalized into a rule nobody decided on.

#### Exception: initial confirmation of the caller's native file operation

A native `upload` or an authorized `pdf` operation SHALL be permitted to confirm the initial Open/Save sheet for the caller-specified path. Choosing that path and requesting the operation authorizes its initial confirmation; leaving the command's own chooser open would prevent that operation from finishing and can block later Safari commands (#67). This exception is limited by `Native file confirmation authorization` below. It does not change the preceding upload system-grant exception, authorize a PDF overwrite, or permit confirmation of unrelated dialogs.

#### Scenario: Upload without flags, no Accessibility, file within the JS cap

- **WHEN** a user runs `safari-browser upload "input[type=file]" /path/to/file.pdf` without flags, the Accessibility grant is absent, **and** the file is at or under the 10 MB JS cap
- **THEN** the file is injected via JavaScript DataTransfer API without opening a file dialog or controlling the keyboard, and the command notes on stderr that granting Accessibility would enable the faster native path

#### Scenario: Upload without flags, no Accessibility, file over the JS cap

- **WHEN** the same command runs on a file larger than 10 MB
- **THEN** the command fails rather than falling back to interference — the size cap is enforced, no dialog is opened and no keystroke is sent, and the error points at `--native` and states that it needs the Accessibility grant

#### Scenario: Upload without flags but with Accessibility uses the native dialog

- **WHEN** a user runs `safari-browser upload "input[type=file]" /path/to/file.pdf` without flags **and** the Accessibility grant is present
- **THEN** the command takes the native file-dialog path under the `upload` exemption above, and emits the keyboard-control warning to stderr before any keystroke

#### Scenario: Upload with --native uses file dialog

- **WHEN** a user runs `safari-browser upload "input[type=file]" /path/to/file.pdf --native`
- **THEN** the command opens the native macOS file dialog and uses System Events keystroke to navigate to the file path

#### Scenario: PDF export requires --allow-hid

- **WHEN** a user runs `safari-browser pdf /tmp/page.pdf` without `--allow-hid`
- **THEN** the command exits with an error indicating that `--allow-hid` is required

---
### Requirement: Native file confirmation authorization

Initial Open/Save confirmation SHALL be a named exception within an authorized native file operation for the caller-specified path. The command SHALL emit its existing keyboard-control warning before GUI interaction. The initial confirmation SHALL locate one enabled button named Open, Upload, Save, 打開, 開啟, 上傳, or 儲存 among the file sheet’s direct buttons and split-group buttons, and record its title. It SHALL check that Safari is frontmost, the file sheet remains present, and no nested sheet is present. Missing, ambiguous, disabled, or unsupported-language buttons SHALL fail without confirmation. Lookup and dispatched-click errors SHALL propagate without a Return fallback or retry.

The file-dialog runner SHALL relay captured stderr after the subprocess finishes, including success, failure, and timeout. The trace SHALL escape terminal controls, be bounded to 4096 rendered scalars, and mark truncation. This is a record of attempted actions, not proof of their success or an announcement delivered before the button press; the separate keyboard-control warning remains the pre-interaction announcement.

PDF final-destination replacement SHALL require explicit `--overwrite` in addition to `--allow-hid`. PDF SHALL use a unique private staging path and publish only a verified independent snapshot. Existing unauthorized destinations SHALL fail before GUI interaction, and late unauthorized destinations SHALL fail through atomic no-replace. Authorized publication SHALL replace the specified directory entry rather than following a leaf symlink. Any additional native staging confirmation SHALL be refused without a Replace or Return fallback. The native initial Save exception covers the staging step of the requested export, not arbitrary dialogs.

This exception SHALL apply only to the file dialog opened by the requested operation. It SHALL NOT authorize confirmation of arbitrary JavaScript dialogs or other dialogs found on screen. The existing upload system-grant exception SHALL remain unchanged.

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

When a command activates an interfering operation — whether authorized by an opt-in flag or by the system-grant exception above — it MUST emit a warning to stderr before the interfering operation begins. The warning MUST indicate:

1. What type of interference will occur (e.g., "keyboard control", "file dialog")
2. That the user's input devices will be temporarily unavailable

The warning MUST NOT be emitted to stdout (to avoid polluting command output).

#### Scenario: HID warning before keyboard control

- **WHEN** a user runs `safari-browser upload "input" /path/to/file --allow-hid` and JS injection fails
- **THEN** before activating System Events, the command emits a warning to stderr: a message indicating HID keyboard control is active

#### Scenario: HID warning on the grant-authorized path too

- **WHEN** a user runs `safari-browser upload "input" /path/to/file` with no flag, and the Accessibility grant makes the command take the native path
- **THEN** the warning is emitted just as it would be under `--allow-hid` — the exception relaxes which authorization is required, never whether the user is told

#### Scenario: No warning for non-interfering commands

- **WHEN** a user runs `safari-browser click "button"` (non-interfering, JS-based)
- **THEN** no interference warning is emitted to stderr

---
### Requirement: Conformance classification for new commands

Every new safari-browser command or flag MUST be classified into one of three interference levels before implementation:

| Level | Definition | Opt-in required |
|---|---|---|
| **Non-interfering** | Uses only JS, AppleScript property access, or silent utilities | No |
| **Passively interfering** | Produces visible side effects (e.g., window focus change) but does not control input devices | No, but MUST document the side effect |
| **Actively interfering** | Controls mouse, keyboard, or displays system dialogs | Yes — MUST require opt-in flag |

#### Scenario: New command classified before merge

- **WHEN** a developer proposes a new command that uses System Events `keystroke`
- **THEN** the command is classified as "actively interfering" and MUST include an opt-in flag in its design

---
### Requirement: Tab auto-switch classified as transitively authorized interference

When a window-only primitive (`upload --native`, `upload --allow-hid`, `pdf`) resolves a target via `--url`, `--tab`, or `--document` and the target document resides in a non-current tab of its owning window, the system SHALL treat the subsequent `set current tab of window N to tab T` AppleScript operation as a passively interfering side effect transitively authorized by the `--native` or `--allow-hid` opt-in flag. The system SHALL NOT require a separate opt-in flag for tab switching.

The stderr interference warning emitted before keystroke dispatch SHALL include a note that the target tab will be briefly switched if it is not currently active.

#### Scenario: Tab switch accompanies native upload to background tab

- **WHEN** user runs `safari-browser upload --native "input" "/tmp/f.mp3" --url plaud` and the plaud document is in a background tab of its owning window
- **THEN** the system SHALL emit a stderr warning indicating that keyboard control is active AND that the target tab will be brought to the front of its window
- **AND** SHALL perform the tab switch as part of the keystroke dispatch sequence

#### Scenario: No tab switch warning when target is already current

- **WHEN** user runs `safari-browser upload --native "input" "/tmp/f.mp3" --url plaud` and the plaud document is already the current tab of its owning window
- **THEN** the system SHALL emit the standard keystroke interference warning without a tab-switch addendum
- **AND** SHALL NOT issue a `set current tab` AppleScript command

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

When a command (such as `open <url>` in its default focus-existing mode) needs to reveal an existing Safari tab that is not currently focused, the system SHALL classify the interference level based on the spatial relationship between the target tab and the currently frontmost Safari context. The classification SHALL map to concrete behavior according to the following gradient:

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

- **WHEN** user runs `safari-browser open https://example.com/` and the front window, which is not in another Space, has its current tab at `https://example.com/`
- **THEN** the system SHALL NOT issue any AppleScript navigation or window-activation command
- **AND** stdout/stderr SHALL contain no interference warnings

#### Scenario: Layer 2 — same-window tab switch is passive and silent

- **WHEN** user runs `safari-browser open https://b.example/` and the front window, which is not in another Space, has two tabs (`a.example` current, `b.example` background)
- **THEN** the system SHALL switch the front window's current tab to the `b.example` tab
- **AND** SHALL NOT emit a stderr interference warning
- **AND** the user's typing in other applications SHALL NOT be disrupted

#### Scenario: Layer 3 — cross-window raise emits stderr warning

- **WHEN** the target tab exists in window 2 and window 1 is currently frontmost, both in the same Space
- **THEN** the system SHALL activate window 2 (bringing it to front)
- **AND** SHALL switch window 2's current tab to the target tab if the target is not already current within window 2
- **AND** stderr SHALL contain a warning mentioning that a background window was raised

#### Scenario: Layer 4 — cross-Space target triggers new-tab fallback

- **WHEN** the target tab exists in window 3 which is on macOS Space B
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

- **WHEN** a future command beyond `open` invokes focus-existing semantics (e.g., a hypothetical `focus` subcommand)
- **THEN** its interference classification SHALL follow the same spatial gradient defined here
- **AND** SHALL NOT redefine the gradient behavior locally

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

- **WHEN** daemon mode is enabled and a command targets the tab that is already the front tab of the front window
- **THEN** the daemon performs the same noop as the stateless path — no `activate window` AppleScript is issued

<!-- @trace
source: persistent-daemon
updated: 2026-04-25
code:
-->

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
