## MODIFIED Requirements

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
