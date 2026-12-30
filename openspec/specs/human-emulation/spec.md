# human-emulation Specification

## Purpose

TBD - created by archiving change 'tab-targeting-v2'. Update Purpose after archive.

## Requirements

### Requirement: Principle declaration

safari-browser default behaviors SHALL emulate how a human uses Safari through its GUI. When a design decision must choose between an implementation-convenient behavior and a human-intuitive behavior, the default SHALL favor the human-intuitive behavior. Alternative behaviors MAY be exposed through explicit opt-in flags (e.g., `--replace-tab`, `--first-match`, `--foreground`).

The `non-interference` principle comes first: when the two conflict, a command SHALL leave what the person is looking at alone, and what a person would have done in Safari's windows SHALL need a flag such as `--foreground` (#494). With that flag the spatial gradient defined in this specification says how.

#### Scenario: Default command behavior follows human intuition

- **WHEN** a developer adds a new safari-browser subcommand that takes a URL or a tab reference
- **THEN** the default behavior SHALL match what a human would expect after performing the equivalent action through Safari's GUI
- **AND** any implementation-level deviation from that behavior SHALL be exposed through a named opt-in flag rather than altering the default

#### Scenario: Cross-principle conflict leaves the front window alone

- **WHEN** a command's design would force a conflict between human-emulation (e.g., focus an existing tab) and non-interference (e.g., avoid raising a window)
- **THEN** the command's specification SHALL follow non-interference by default, and the spatial gradient of the requirement "Spatial interaction gradient" when `--foreground` is given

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

When a target selector resolves to more than one Safari tab in a way that a human would also find ambiguous (e.g., two tabs with URLs both containing the same substring), the command SHALL fail-closed with a `ambiguousWindowMatch` error that lists all matching tabs, rather than silently choosing one. A command that names no target while several windows are open is ambiguous in the same way, and is refused (document-targeting, "Several windows need a target", #287).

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

When a command opens a URL (e.g., `open <url>`), and Safari already has a tab whose URL exactly matches the requested URL, the default behavior SHALL be to use that existing tab rather than navigate the front tab or create a duplicate tab. With `--profile` and no targeting flag, only the tabs of that profile count (#360).

Without `--foreground`, "use" means what the requirement "What the person is looking at stays" of `non-interference` says: the tab becomes the current one of a window that is not in front, and in the front window nothing is switched. With `--foreground` the tab is focused, by the action that the spatial interaction gradient defined below determines. The original "navigate front tab" behavior MAY be preserved through an explicit `--replace-tab` opt-in.

#### Scenario: Open URL that is already open

- **WHEN** Safari has a tab at `https://web.plaud.ai/` (not currently focused)
- **AND** user runs `safari-browser open https://web.plaud.ai/ --foreground`
- **THEN** the system SHALL focus the existing tab rather than navigate the current tab or open a new duplicate tab
- **AND** focus resolution SHALL follow the spatial gradient (switch tab within window, or raise window in current Space, or, for a tab in another Space, what its layer 4 and the exception to it say)

#### Scenario: --replace-tab preserves legacy behavior

- **WHEN** user runs `safari-browser open --replace-tab https://web.plaud.ai/` with the same state as above
- **THEN** the system SHALL navigate the current tab of the front window to `https://web.plaud.ai/` regardless of whether an existing tab matches
- **AND** SHALL NOT raise or focus any other tab

---
### Requirement: Spatial interaction gradient

When a command that was given `--foreground` must reveal a target tab that is not currently focused, it SHALL choose the action based on the spatial relationship between the invocation context and the target tab. The gradient has four layers, applied in order. This gradient is for a command that was given `--foreground`. Without the flag the requirement "What the person is looking at stays" of `non-interference` applies instead (#494).

1. **Target is front tab of front window** — bring Safari to the front; another app can cover it.
2. **Target is a background tab within the same window** — switch tab within the window and bring Safari to the front. `--foreground` asks for this.
3. **Target is in a different window within the same macOS Space** — make the tab the window's current tab when it is not, raise the window to the front and activate Safari. This action is classified as passively interfering; an `stderr` warning SHALL be emitted after the window was raised, and SHALL NOT be emitted when the reveal fails.
4. **Target is in a window on a different macOS Space** — do NOT perform cross-Space raise. Instead, fall back to opening a new tab in Safari's front window, or, with `--profile`, in the front window of the profile. That window is in the current Space, or its Space is not known, which a note says; when it is known to be in another Space, the exception below applies.

Layers 1 to 3 are one AppleScript each, which names the window by its id and checks that the tab still shows the requested URL before it changes anything. So does the switch without a raise: `open` without `--foreground`, and the exception of layer 4. They follow "Window-level commands act on the window they resolved" of document-targeting. When the tab no longer shows the requested URL the command SHALL fail with a target-changed error and change nothing; when the window is no longer open it SHALL fail with a document-not-found error. When the window is open but has no tab at that position any more, it SHALL fail with a document-not-found error too. In none of these cases SHALL it open a new tab. When the enumeration read no id for the window, the same one AppleScript, with the same checks, names the window by its position; a window id of zero or less counts as no id.

Layer 4 has one exception: the window in which the new tab would be made (the front window; with `--profile`, the front window of that profile, #360) is in another Space as well. A new tab would not be in this Space either, and only be a second one. So none SHALL be made: the tab that was found, that of this window before one of another, SHALL be made the current one of its window, the window and Safari SHALL NOT be raised, and stderr SHALL say in which window the page is and that it is in another Space. This comes before layers 1 and 2: they are for a front window that is not known to be in another Space. A tab that is the current one there already needs no script, and stderr says the same. When it is not known in which Space that window is, the new tab SHALL be made there, and stderr SHALL say that it could not tell.

Space membership SHALL be read from the window server: the Spaces of a window (`CGSCopySpacesForWindows`; one that is on all desktops has several) and the Space that each display shows (`CGSCopyManagedDisplaySpaces`). A window SHALL count as being in this Space when a display shows one of its Spaces. When the window server names no Space of the window, or not the one of every display, the system SHALL take the window for one in this Space (layer 3), and SHALL say on stderr that it could not tell when it raises it. Neither question needs a permission; the id of the window is read from the listing of Safari, or, when that gave none, with Accessibility, by the position of the window. A window that has an id SHALL NOT be asked for by its position, because another window can be there (#473).

#### Scenario: Same-window background tab switches without warning

- **WHEN** Safari's front window, which is not in another Space, has two tabs and the target is the background tab
- **AND** the command's semantics permit tab switching (e.g., `open --foreground`)
- **THEN** the system SHALL switch the current tab of that window to the target tab and bring Safari to the front
- **AND** SHALL NOT emit any stderr interference warning

#### Scenario: Cross-window same-Space raise emits warning

- **WHEN** `--foreground` is given, the target tab is in window 2 and window 1 is currently frontmost, and both windows are in the same Space
- **THEN** the system SHALL activate window 2 (raising it to front)
- **AND** SHALL switch window 2's current tab to the target tab if needed
- **AND** SHALL emit a stderr warning indicating the window was raised

#### Scenario: Cross-Space target falls back to new tab

- **WHEN** `--foreground` is given and the target tab exists in window 3 which is on a different macOS Space from the caller's current Space, and the front window is in the current Space
- **AND** the window server says in which Space the window is
- **THEN** the system SHALL NOT raise window 3 or switch Space
- **AND** SHALL open a new tab in the current Space's front window navigated to the requested URL
- **AND** SHALL emit a stderr note indicating the existing tab was left on another Space

#### Scenario: Space detection unavailable falls back to same-Space behavior

- **WHEN** the window server does not say in which Space the window is, or which Spaces the displays show
- **AND** a focus-existing operation with `--foreground` needs cross-Space classification
- **THEN** the system SHALL treat the target as same-Space (performing layer 3 raise) rather than guess
- **AND** SHALL emit a stderr note indicating Space detection was unavailable

##### Example: not known

| Shown | Spaces of the window | stderr |
| ----- | -------------------- | ------ |
| 7 | not known | the warning about the raised window, and that its Space could not be told |
| not known | 7 | the same |
| any | not known, and it is the front window | nothing about its Space, as no window is raised over another |

#### Scenario: The Space of a window is read

- **WHEN** `--foreground` is given and the page is open in a window that is not the front one
- **THEN** whether that window is in this Space SHALL be what the window server says

##### Example: a window on the screen

- **WHEN** the Spaces of the windows that are on the screen are asked for
- **THEN** the window server names one, on the macOS versions that this program supports; for a window that does not exist it names none

##### Example: two displays

| What the displays show | Counts as shown |
| ---------------------- | --------------- |
| Space 1 | 1 |
| Space 1, and Space 5 on the second | 1 and 5 |
| Space 1, and nothing known of the second | not known |

##### Example: which windows count as being here

| Shown | Spaces of the window | `open <url> --foreground` |
| ----- | -------------------- | ------------------------- |
| 7 and 8 | 8 | raises it |
| 7 | 1, 7 and 9 | raises it |
| 7 and 8 | 9, and the front window is in 7 | leaves it and makes a new tab in front |
| 7 and 8 | 9, and so is the front window | makes the tab the current one of its window, raises nothing and makes no tab |
| 7 and 8 | 9, and the Space of the front window is not known | leaves it, makes a new tab in front, and says that the Space of the front window could not be told |

##### Example: which window is asked for

| Id in the listing | What the window server says of that id | Spaces |
| ----------------- | ------------------------------------- | ------ |
| 42 | 7 | 7 |
| 42 | none | not known; its position is not asked |
| none | | those of the window at its position |

#### Scenario: The matching tab moved before it was revealed

- **WHEN** user runs `safari-browser open https://work.example/a2 --foreground`, the enumeration finds that URL in tab 2 of window id 5822, and tab 2 of that window shows another URL when the AppleScript runs
- **THEN** the command fails with a target-changed error
- **AND** no tab is made current, no window is raised and no new tab is opened

##### Example: focus-existing by window id

Safari's windows, front to back: window 1 has id 4711 and tabs `https://home.example/1`, `https://home.example/2`, `https://home.example/3`; window 2 has id 5822 and tabs `https://work.example/a1`, `https://work.example/a2`; window 3 has id 6933 and the tab `https://work.example/b1`. Tab 1 is the current tab of each window. Window 1 is the front window. Each command has `--foreground`.

| Command | Layer | AppleScript sent after the enumeration |
| --- | --- | --- |
| `open https://home.example/1` | 1 | one: the URL check on `tab 1 of window id 4711`, then `activate`; no tab is made current |
| `open https://home.example/3` | 2 | one: the URL check on `tab 3 of window id 4711`, then that tab is made current, `activate`; no warning |
| `open https://work.example/a2`, same Space | 3 | one: the URL check on `tab 2 of window id 5822`, that tab is made current, `set index of window id 5822 to 1`, `activate`; one warning on stderr |
| `open https://work.example/b1`, same Space | 3 | one: the URL check on `tab 1 of window id 6933`, `set index of window id 6933 to 1`, `activate`; no tab is made current |
| `open https://work.example/b1`, window 3 on another Space | 4 | a new tab in the front window; window id 6933 is not named |
| `open https://work.example/a2`, same Space, when tab 2 of window id 5822 shows another URL by the time the AppleScript runs | 3 | one, which fails its URL check: a target-changed error; no tab is made current, no window is raised, no new tab is opened, and no warning is written |

---
### Requirement: Daemon mode behavioural parity with stateless mode

All target-resolution behaviour defined in this capability — including spatial gradient layer selection, fail-closed handling of `ambiguousWindowMatch`, cross-Space detection, and tab-bar ground truth — SHALL produce identical outcomes in daemon mode and stateless mode given identical Safari state at request time. Daemon mode MUST NOT use cached window lists, tab lists, or URL mappings to shortcut the layer decision.

One case is not covered by that sentence. Within a single `exec.runScript` request, after the exec-level URL target has been resolved, a later step reuses the resolved window-and-tab position after a check, made immediately before that step, that the position still shows the address it showed when it was resolved (Requirement: Shared target resolution in `script-exec`). That reuse is held by the request's own dispatcher and ends with the request: it is not a cache that outlives a request, and every resolution (the first of the run, and every one after a failed check) applies the rules above in full, including `ambiguousWindowMatch`. Because the check looks at the position and not at the tab, a second tab that starts to match during the run does not raise `ambiguousWindowMatch` for a step that reuses the position; the stateless path, which resolves in every step, reports it.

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

#### Scenario: Daemon exec re-checks a reused position

- **WHEN** the position that an `exec.runScript` request resolved shows another address before a later step, also one the matcher accepts
- **THEN** that step SHALL resolve the target again by the rules above

##### Example: the position shows another matching address

- **GIVEN** a request that resolved `--url target.example` to a tab that shows `https://target.example/a`
- **WHEN** another tab, with `https://target.example/b`, is in that position before the second step
- **THEN** the second step fails with `ambiguousWindowMatch`, because both tabs match
