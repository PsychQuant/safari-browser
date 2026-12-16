# human-emulation Specification

## Purpose

TBD - created by archiving change 'tab-targeting-v2'. Update Purpose after archive.

## Requirements

### Requirement: Principle declaration

safari-browser default behaviors SHALL emulate how a human uses Safari through its GUI. When a design decision must choose between an implementation-convenient behavior and a human-intuitive behavior, the default SHALL favor the human-intuitive behavior. Alternative behaviors MAY be exposed through explicit opt-in flags (e.g., `--replace-tab`, `--first-match`).

The `human-emulation` principle SHALL hold cross-cutting authority equivalent to the `non-interference` principle. When the two principles conflict for a given command, the command's specification SHALL resolve the conflict explicitly using the spatial gradient defined in this specification.

#### Scenario: Default command behavior follows human intuition

- **WHEN** a developer adds a new safari-browser subcommand that takes a URL or a tab reference
- **THEN** the default behavior SHALL match what a human would expect after performing the equivalent action through Safari's GUI
- **AND** any implementation-level deviation from that behavior SHALL be exposed through a named opt-in flag rather than altering the default

#### Scenario: Cross-principle conflict uses spatial gradient

- **WHEN** a command's design would force a conflict between human-emulation (e.g., focus an existing tab) and non-interference (e.g., avoid raising a window)
- **THEN** the command's specification SHALL apply the spatial gradient defined in requirement "Spatial interaction gradient" below rather than silently picking one principle


<!-- @trace
source: tab-targeting-v2
updated: 2026-04-18
code:
-->

---
### Requirement: Tab bar as ground truth

All target-resolution subcommands SHALL observe Safari's tab state through the same abstraction a human observes through the Safari window chrome: every tab in every window is individually addressable, and no tab is hidden from enumeration. The CLI SHALL NOT expose any abstraction where a background tab within a window is invisible to one subcommand while visible to another.

In practice, this means target resolution SHALL be implemented against the `tabs of windows` AppleScript collection (which enumerates every tab), not against the `documents` collection (which exposes only the front tab of each window).

#### Scenario: documents subcommand sees all tabs

- **WHEN** Safari has one window containing two tabs (`https://a.example/` at index 1, `https://b.example/` at index 2, with `b` being the current tab)
- **AND** user runs `safari-browser documents`
- **THEN** stdout SHALL contain two lines, one per tab, including the background tab `https://a.example/`
- **AND** the output SHALL NOT omit any tab that is reachable via the Safari GUI

#### Scenario: Cross-subcommand tab enumeration is consistent

- **WHEN** Safari has N tabs total across all windows
- **AND** user queries the same tab state via `safari-browser documents` and via a targeted subcommand's resolver error listing that is not scoped and enumerates tabs (the URL-miss listing of `documentNotFound`, for example)
- **THEN** both enumerations SHALL list the same N tabs, in the same order
- **AND** no tab SHALL be present in one listing and absent in the other
- **AND** a listing that names fewer tabs — scoped by its cause (a miss on one window's tab lists that window's tabs; a window-level listing names each window's current tab) or narrowed by `--profile` — SHALL list only tabs that `safari-browser documents` lists, with the same window and tab numbers
- **AND** the listings differ from `documents` in how a URL is shown (shortened in the error listing; see `document-targeting`) and in how an entry is labelled

---
### Requirement: Fail-closed on user-visible ambiguity

When a target selector resolves to more than one Safari tab in a way that a human would also find ambiguous (e.g., two tabs with URLs both containing the same substring), the command SHALL fail-closed with a `ambiguousWindowMatch` error that lists all matching tabs, rather than silently choosing one.

Silent first-match behavior MAY be exposed as an opt-in through a `--first-match` flag. When `--first-match` is used, the command SHALL still emit a stderr warning enumerating all matches and indicating which one was selected, so that debugging remains possible.

#### Scenario: Ambiguous URL substring fails closed

- **WHEN** Safari has two tabs whose URLs both contain the substring `plaud`
- **AND** user runs any targeted subcommand with `--url plaud`
- **THEN** the command SHALL exit with `ambiguousWindowMatch` listing both matching tabs with window and tab-in-window indices
- **AND** no AppleScript side effect SHALL be performed against either tab

#### Scenario: --first-match opt-in logs selection

- **WHEN** user runs `safari-browser js --url plaud --first-match "document.title"` and two tabs match `plaud`
- **THEN** the command SHALL select the first matching tab deterministically
- **AND** SHALL emit a stderr warning listing all matching tabs and indicating which was chosen


<!-- @trace
source: tab-targeting-v2
updated: 2026-04-18
code:
-->

---
### Requirement: Focus-existing for known URLs

When a command's purpose is to make a URL visible to the user (e.g., `open <url>`), and Safari already has a tab whose URL exactly matches the requested URL, the default behavior SHALL be to focus that existing tab rather than navigate the front tab or create a duplicate tab.

"Focus the existing tab" resolves to a specific action determined by the spatial interaction gradient defined below. The original "navigate front tab" behavior MAY be preserved through an explicit `--replace-tab` opt-in.

#### Scenario: Open URL that is already open

- **WHEN** Safari has a tab at `https://web.plaud.ai/` (not currently focused)
- **AND** user runs `safari-browser open https://web.plaud.ai/`
- **THEN** the system SHALL focus the existing tab rather than navigate the current tab or open a new duplicate tab
- **AND** focus resolution SHALL follow the spatial gradient (switch tab within window, or raise window in current Space, or open new tab in current Space if cross-Space)

#### Scenario: --replace-tab preserves legacy behavior

- **WHEN** user runs `safari-browser open --replace-tab https://web.plaud.ai/` with the same state as above
- **THEN** the system SHALL navigate the current tab of the front window to `https://web.plaud.ai/` regardless of whether an existing tab matches
- **AND** SHALL NOT raise or focus any other tab


<!-- @trace
source: tab-targeting-v2
updated: 2026-04-18
code:
-->

---
### Requirement: Spatial interaction gradient

When a command must reveal a target tab that is not currently focused, it SHALL choose the action based on the spatial relationship between the invocation context and the target tab. The gradient has four layers, applied in order:

1. **Target is front tab of front window** — no action; the tab is already visible.
2. **Target is a background tab within the same window** — switch tab within the window with one AppleScript that names the window by its id (`set current tab of window id <id> to tab <t> of window id <id>`), after that AppleScript has checked that the tab still shows the requested URL. This action is classified as passively interfering and transitively authorized under the command's existing semantics (no new opt-in flag required).
3. **Target is in a different window within the same macOS Space** — with one AppleScript that names the window by its id: check that the tab still shows the requested URL, make it the window's current tab when it is not, raise the window to the front and activate Safari. This action is classified as passively interfering; an `stderr` warning SHALL be emitted after the window was raised, and SHALL NOT be emitted when the reveal fails.
4. **Target is in a window on a different macOS Space** — do NOT perform cross-Space raise. Instead, fall back to opening a new tab in the current Space's front window (or the inferred user-active window).

Layers 2 and 3 follow "Window-level commands act on the window they resolved" of document-targeting. When the tab no longer shows the requested URL the command SHALL fail with a target-changed error and change nothing; when the window is no longer open it SHALL fail with a document-not-found error. When the window is open but has no tab at that position any more, it SHALL fail with a document-not-found error too. In none of these cases SHALL it open a new tab. When the enumeration read no id for the window, the same one AppleScript, with the same checks, names the window by its position; a window id of zero or less counts as no id.

Space membership SHALL be detected via CGWindow API (`kCGWindowWorkspace` or equivalent). If the required permissions are not granted, the system SHALL fallback to the same-Space behavior (layer 3) rather than introduce unauthorized interference, and SHALL emit a stderr note indicating Space detection was unavailable.

#### Scenario: Same-window background tab switches without warning

- **WHEN** Safari's front window has two tabs and the target is the background tab
- **AND** the command's semantics permit tab switching (e.g., `open --focus-existing`)
- **THEN** the system SHALL switch the current tab of that window to the target tab
- **AND** SHALL NOT emit any stderr interference warning

#### Scenario: Cross-window same-Space raise emits warning

- **WHEN** the target tab is in window 2 and window 1 is currently frontmost, and both windows are in the same Space
- **THEN** the system SHALL activate window 2 (raising it to front)
- **AND** SHALL switch window 2's current tab to the target tab if needed
- **AND** SHALL emit a stderr warning indicating the window was raised

#### Scenario: Cross-Space target falls back to new tab

- **WHEN** the target tab exists in window 3 which is on a different macOS Space from the caller's current Space
- **AND** Space detection succeeds via CGWindow API
- **THEN** the system SHALL NOT raise window 3 or switch Space
- **AND** SHALL open a new tab in the current Space's front window navigated to the requested URL
- **AND** SHALL emit a stderr note indicating the existing tab was left on another Space

#### Scenario: Space detection unavailable falls back to same-Space behavior

- **WHEN** CGWindow API denies access (screen recording permission not granted)
- **AND** a focus-existing operation needs cross-Space classification
- **THEN** the system SHALL treat the target as same-Space (performing layer 3 raise) rather than guess
- **AND** SHALL emit a stderr note indicating Space detection was unavailable

#### Scenario: The matching tab moved before it was revealed

- **WHEN** user runs `safari-browser open https://work.example/a2`, the enumeration finds that URL in tab 2 of window id 5822, and tab 2 of that window shows another URL when the AppleScript runs
- **THEN** the command fails with a target-changed error
- **AND** no tab is made current, no window is raised and no new tab is opened

##### Example: focus-existing by window id

Safari's windows, front to back: window 1 has id 4711 and tabs `https://home.example/1`, `https://home.example/2`, `https://home.example/3`; window 2 has id 5822 and tabs `https://work.example/a1`, `https://work.example/a2`; window 3 has id 6933 and the tab `https://work.example/b1`. Tab 1 is the current tab of each window. Window 1 is the front window.

| Command | Layer | AppleScript sent after the enumeration |
| --- | --- | --- |
| `open https://home.example/1` | 1 | none |
| `open https://home.example/3` | 2 | one: the URL check on `tab 3 of window id 4711`, then that tab is made current; no `set index`, no `activate` |
| `open https://work.example/a2`, same Space | 3 | one: the URL check on `tab 2 of window id 5822`, that tab is made current, `set index of window id 5822 to 1`, `activate`; one warning on stderr |
| `open https://work.example/b1`, same Space | 3 | one: the URL check on `tab 1 of window id 6933`, `set index of window id 6933 to 1`, `activate`; no tab is made current |
| `open https://work.example/b1`, window 3 on another Space | 4 | a new tab in the front window; window id 6933 is not named |
| `open https://work.example/a2`, same Space, when tab 2 of window id 5822 shows another URL by the time the AppleScript runs | 3 | one, which fails its URL check: a target-changed error; no tab is made current, no window is raised, no new tab is opened, and no warning is written |

<!-- @trace
source: tab-targeting-v2
updated: 2026-04-18
code:
-->

---
### Requirement: Daemon mode behavioural parity with stateless mode

All target-resolution behaviour defined in this capability — including spatial gradient layer selection, fail-closed handling of `ambiguousWindowMatch`, cross-Space detection, and tab-bar ground truth — SHALL produce identical outcomes in daemon mode and stateless mode given identical Safari state at request time. Daemon mode MUST NOT use cached window lists, tab lists, or URL mappings to shortcut the layer decision.

One case is not covered by that sentence. Within a single `exec.runScript` request, after the exec-level URL target has been resolved, a later step reuses the resolved window-and-tab position after a check, made immediately before that step, that the position still shows a URL the matcher accepts (Requirement: Shared target resolution in `script-exec`). That reuse is held by the request's own dispatcher and ends with the request: it is not a cache that outlives a request, and every resolution (the first of the run, and every one after a failed check) applies the rules above in full, including `ambiguousWindowMatch`. Because the check looks at the position and not at the tab, a second tab that starts to match during the run does not raise `ambiguousWindowMatch` for a step that reuses the position; the stateless path, which resolves in every step, reports it.

#### Scenario: Ambiguous --url fails closed in both modes

- **GIVEN** two Safari windows whose URLs both match `--url plaud`
- **WHEN** the user runs `safari-browser click @e5 --url plaud` once without `--daemon` and once with `--daemon`
- **THEN** both invocations produce the same `ambiguousWindowMatch` error listing the same set of matches

#### Scenario: Cross-Space resolution matches between modes

- **GIVEN** a Safari window on a different macOS Space whose URL matches `--url plaud`
- **WHEN** the user runs `safari-browser snapshot --url plaud` once without `--daemon` and once with `--daemon`
- **THEN** both invocations apply the same Layer 4 behaviour (do not raise across Spaces; open a new tab in the current Space) or both apply the same Layer 3 behaviour if AX permission permits, consistently with the stateless path

#### Scenario: Tab reordered between requests is observed

- **GIVEN** daemon mode is enabled and a request has just completed
- **WHEN** the user manually drags a tab in Safari before the next request
- **THEN** the next daemon-routed request observes the new tab order — identical to what the stateless path would observe

#### Scenario: A resolution reused within one exec request does not outlive it

- **GIVEN** a daemon `exec.runScript` request that resolved `--url plaud` at its first step and reused the position for its second
- **WHEN** a second request with the same script starts
- **THEN** the second request resolves `--url plaud` afresh at its first step and applies `ambiguousWindowMatch` to that resolution
